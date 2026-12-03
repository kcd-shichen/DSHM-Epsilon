package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.URL
import java.nio.file.Files
import java.nio.file.LinkOption
import java.util.concurrent.Executors

/**
 * Lifecycle of the CodeBuddy engine: whether it is installed, starting it,
 * stopping it, and what version answered. One instance per app process, the
 * same shape as [RuntimeController] but with none of DSH's install/upgrade
 * machinery — the binary arrives with the runtime image, not with npm.
 *
 * A server that already answers on the chosen port is adopted rather than
 * started twice: the port belongs to the phone, not to this app.
 */
class CodeBuddyController private constructor(private val app: Context) : CodeBuddyProcess.Listener {
    companion object {
        private const val DEFAULT_PORT = 4599
        private const val READY_TIMEOUT_MS = 40_000L
        private const val MAX_LOG_LINES = 400
        private const val MIN_PORT = 4599
        private const val MAX_PORT = 4699
        private const val INFO_HEADER = "x-codebuddy-request"

        @Volatile private var instance: CodeBuddyController? = null

        fun get(context: Context): CodeBuddyController =
            instance ?: synchronized(this) {
                instance ?: CodeBuddyController(context.applicationContext).also { instance = it }
            }
    }

    /** One listener of this engine's status: the same shape `RuntimeController` publishes with. */
    fun interface EventSink {
        fun emit(event: Map<String, Any?>)
    }

    private val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "codebuddy-engine").apply { isDaemon = true } }
    private val main = Handler(Looper.getMainLooper())
    private val sinks = LinkedHashSet<EventSink>()
    private val logs = ArrayDeque<String>()
    private val lock = Any()

    @Volatile private var phase = "stopped"
    @Volatile private var port = DEFAULT_PORT
    @Volatile private var version: String? = null
    @Volatile private var error: String? = null
    @Volatile private var process: CodeBuddyProcess? = null

    /** The last launch attempt, kept after its process exits — the same retention DSH has. */
    @Volatile private var lastLaunch: LaunchDiagnostics? = null

    private val rootfs = File(File(app.filesDir, "runtime"), "rootfs")

    /** The same lines the log card shows, on disk: a stop that goes wrong must be
     *  readable after the app is gone. */
    private val logFile = File(app.filesDir, "codebuddy.log")

    /** The image carries the CLI; a missing file means this build has no runtime yet. */
    fun installed(): Boolean {
        val bin = File(rootfs, "usr/local/bin/codebuddy")
        return try {
            Files.exists(bin.toPath(), LinkOption.NOFOLLOW_LINKS) || bin.exists()
        } catch (_: Exception) {
            bin.exists()
        }
    }

    fun addSink(sink: EventSink) = synchronized(sinks) { sinks += sink }

    fun removeSink(sink: EventSink) = synchronized(sinks) { sinks -= sink }

    /**
     * Pushes one status map to whoever listens. Without this the page only learns what
     * *it* did: a stop from the notification (or a recovery) left it showing a run that
     * had already ended — the same hole `RuntimeController` closes with its own stream
     * (He 2026-12-01).
     */
    private fun publishStatus() {
        val event = mapOf("type" to "status", "status" to status())
        val targets = synchronized(sinks) { sinks.toList() }
        if (targets.isEmpty()) return
        main.post { targets.forEach { it.emit(event) } }
    }

    fun status(): Map<String, Any?> = mapOf(
        "phase" to phase,
        "port" to port,
        "version" to version,
        "installedVersion" to installedVersion(),
        "error" to error,
        "installed" to installed(),
        // How this engine was launched, from the same observation DSH reports:
        // null while nothing of ours runs, which the page reads as「未运行」.
        "currentExecutionMode" to process?.executionMode,
        "launchSelectedMode" to lastLaunch?.selectedMode,
        "launchFailureReason" to lastLaunch?.failureReason,
    )

    /**
     * The version of the CLI sitting in the image — the same kind of fact DSH's
     * row shows (`dshVersion` from the manifest): true whether or not anything
     * runs. `/api/v1/info` can only answer while the server is up, so it is not
     * the source for this line.
     */
    fun installedVersion(): String? = try {
        val manifest = File(rootfs, "usr/local/lib/node_modules/@tencent-ai/codebuddy-code/package.json")
        if (!manifest.isFile) null
        else JSONObject(manifest.readText()).optString("version").ifEmpty { null }
    } catch (_: Throwable) {
        null
    }

    fun recentLogs(lines: Int): List<String> = synchronized(lock) {
        val n = lines.coerceIn(0, MAX_LOG_LINES)
        if (n == 0) emptyList() else logs.toList().takeLast(n)
    }

    /** Starts (or adopts) the server. [done] carries the status map, or null plus a message. */
    fun start(requestedPort: Int, done: (Map<String, Any?>?, String?) -> Unit) {
        if (!installed()) {
            done(null, "runtime_missing")
            return
        }
        if (phase == "starting") {
            done(null, "already_starting")
            return
        }
        val wanted = requestedPort.takeIf { it in MIN_PORT..MAX_PORT } ?: DEFAULT_PORT
        synchronized(this) { phase = "starting"; error = null }
        publishStatus()
        // The carrier goes up before the process does: a server that only lives while the
        // launcher is on screen is not an engine (He 2026-12-01). `ensureRunning` is a no-op
        // when the service is already up, including when this call comes from its own
        // recovery path.
        CodeBuddyService.ensureRunning(app)
        CodeBuddyService.update(app, "starting")
        worker.execute {
            try {
                // Already serving (a previous run, or a shell the user started): adopt it.
                val existing = probe(wanted)
                if (existing != null) {
                    port = wanted
                    version = existing
                    phase = "running"
                    carried()
                    log("[app] adopted the server already on 127.0.0.1:$wanted")
                    done(status(), null)
                    return@execute
                }
                if (process != null) stopBlocking()
                val chosen = freePort(wanted)
                if (chosen != wanted) log("[app] port $wanted is taken; using $chosen")
                port = chosen
                val manifest = RuntimeManifest.load(app)
                // The launch method belongs to the runtime, not to one engine: the same
                // stored choice that starts `dsh web` decides how this is started.
                val launched = CodeBuddyProcess(
                    app,
                    manifest,
                    rootfs,
                    chosen,
                    RuntimeController.get(app).launchPreference(),
                    this,
                )
                process = launched
                lastLaunch = launched.launchDiagnostics
                // The same mounts `dsh web` gets: one rule, read from the same toggle.
                launched.start(PhoneStorage.launchBinds(app, EnginePreferences.phoneStorage(app)))
                val deadline = System.currentTimeMillis() + READY_TIMEOUT_MS
                while (System.currentTimeMillis() < deadline) {
                    val reported = probe(chosen)
                    if (reported != null) {
                        version = reported
                        phase = "running"
                        carried()
                        done(status(), null)
                        return@execute
                    }
                    if (process == null) break // exited while starting
                    Thread.sleep(250)
                }
                // Nothing answered in time: leave nothing behind.
                stopBlocking()
                phase = "error"
                error = "no_answer"
                uncarried()
                done(null, "no_answer")
            } catch (e: Throwable) {
                stopBlocking()
                phase = "error"
                error = e.message ?: e.javaClass.simpleName
                log("[app] start failed: ${error}")
                uncarried()
                done(null, error)
            }
        }
    }

    fun stop(done: (Map<String, Any?>?) -> Unit) {
        if (phase == "stopping") {
            done(status())
            return
        }
        phase = "stopping"
        CodeBuddyService.update(app, "stopping")
        publishStatus()
        worker.execute {
            // The same shape as RuntimeController.stop(): find the guest process,
            // ask it to exit, wait for PRoot, then insist. No HTTP probe — a page
            // that still renders is not evidence: its service worker can serve a
            // cached shell with the server long gone (He 2026-12-01).
            // Ours to end: the waiter must not report this exit as a failure.
            process?.expectExit()
            val pids = ownedServerPids().toMutableSet()
            // The launcher's own pid is a second handle on the same process: `/proc`
            // visibility differs across OEMs, and this one is written by the guest.
            pidFromFile()?.let { pids.add(it) }
            pids.forEach { signal(it, OsConstants.SIGTERM) }
            if (pids.isNotEmpty()) log("[app] asked ${pids.size} server process(es) to stop")
            val running = process
            if (running != null && !running.awaitExit(5_000)) {
                log("[app] PRoot did not exit; killing the server processes")
                ownedServerPids().forEach { signal(it, OsConstants.SIGKILL) }
                running.force()
            }
            val left = ownedServerPids()
            if (left.isNotEmpty()) {
                phase = "error"
                error = "not_stopped"
                log("[app] ${left.size} server process(es) survived the stop: $left")
                publishStatus()
                done(status())
                return@execute
            }
            process = null
            CodeBuddyProcess.clearPidFile(rootfs)
            phase = "stopped"
            error = null
            version = null
            uncarried()
            done(status())
        }
    }

    /**
     * A run that is up is carried by the foreground service, and its port is written down
     * for the case where the system kills this process and recreates the service
     * (`onStartCommand(intent = null)`). A hint, not an authorization: nothing calls this
     * engine running until `/api/v1/info` answers.
     */
    private fun carried() {
        CodeBuddyWanted.remember(app, port)
        CodeBuddyService.update(app, "running")
        publishStatus()
    }

    /** The run ended, or never began: no notification, no recovery hint. */
    private fun uncarried() {
        CodeBuddyWanted.clear(app)
        CodeBuddyService.dismiss(app)
        publishStatus()
    }

    /** Best-effort cleanup after a failed start; the UI's 停止 goes through [stop]. */
    private fun stopBlocking() {
        try {
            ownedServerPids().forEach { signal(it, OsConstants.SIGKILL) }
            val running = process
            if (running != null && !running.awaitExit(2_000)) running.force()
        } catch (_: Throwable) {
        }
        process = null
    }

    /**
     * Every process of ours whose command line is a `codebuddy --serve`.
     *
     * `/proc` is the handle that survives both a lost Process object and a pid file
     * the launcher may never have written; `DshProcess.killStrays()` finds its own
     * leftovers the same way. Ownership is checked, so a same-named process from
     * another app is never touched.
     */
    private fun ownedServerPids(): List<Int> {
        val mine = android.os.Process.myUid()
        val self = android.os.Process.myPid()
        val entries = File("/proc").listFiles() ?: return emptyList()
        return entries.mapNotNull { dir ->
            val pid = dir.name.toIntOrNull() ?: return@mapNotNull null
            if (pid == self) return@mapNotNull null
            val cmdline = try {
                File(dir, "cmdline").readText()
            } catch (_: Throwable) {
                return@mapNotNull null
            }
            if (!cmdline.contains("codebuddy") || !cmdline.contains("--serve")) return@mapNotNull null
            val uid = try {
                File(dir, "status").readLines().firstOrNull { it.startsWith("Uid:") }
                    ?.split('\t', ' ')?.filter { it.isNotBlank() }?.getOrNull(1)?.toIntOrNull()
            } catch (_: Throwable) {
                null
            }
            if (uid != null && uid != mine) return@mapNotNull null
            pid
        }
    }

    private fun pidFromFile(): Int? =
        File(rootfs, "tmp/codebuddy.pid").takeIf { it.isFile }?.readText()?.trim()?.toIntOrNull()

    private fun signal(pid: Int, signal: Int) {
        try {
            Os.kill(pid, signal)
        } catch (_: ErrnoException) {
            // Already gone.
        }
    }

    /**
     * `/api/v1/info` answers only with the request header; the body carries the
     * version of the *running* server (not the installed one — see
     * [installedVersion]).
     */
    private fun probe(at: Int): String? = try {
        getJson(at, "/api/v1/info")?.let { body ->
            JSONObject(body).optJSONObject("data")?.optString("version")?.ifEmpty { null }
        }
    } catch (_: Throwable) {
        null
    }

    private fun getJson(at: Int, path: String): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL("http://127.0.0.1:$at$path").openConnection() as HttpURLConnection).apply {
                connectTimeout = 700
                readTimeout = 1200
                setRequestProperty(INFO_HEADER, "1")
            }
            if (connection.responseCode != 200) null
            else connection.inputStream.bufferedReader().use { it.readText() }
        } catch (_: Throwable) {
            null
        } finally {
            connection?.disconnect()
        }
    }

    /** The first port from [from] upward that can be bound; the guest shares this loopback. */
    private fun freePort(from: Int): Int {
        for (candidate in from..MAX_PORT) {
            try {
                ServerSocket().use { socket ->
                    socket.reuseAddress = false
                    socket.bind(InetSocketAddress("127.0.0.1", candidate))
                }
                return candidate
            } catch (_: Exception) {
                continue
            }
        }
        return from
    }

    private fun log(line: String) {
        if (line.isBlank()) return
        synchronized(lock) {
            logs.addLast(line)
            while (logs.size > MAX_LOG_LINES) logs.removeFirst()
            try {
                if (logFile.length() > 256 * 1024) logFile.delete()
                logFile.appendText(line + "\n")
            } catch (_: Throwable) {
            }
        }
    }

    override fun onLog(line: String) = log(line)

    override fun onExit(code: Int, expected: Boolean) {
        log("[app] codebuddy exited (code $code${if (expected) ", stopped" else ""})")
        if (phase == "running" && !expected) {
            phase = "error"
            error = "exited"
            version = null
        }
        // Whatever the reason, the process is gone: a carrier without an engine is a
        // notification that lies, and a recovery hint that would restart nothing.
        uncarried()
    }
}
