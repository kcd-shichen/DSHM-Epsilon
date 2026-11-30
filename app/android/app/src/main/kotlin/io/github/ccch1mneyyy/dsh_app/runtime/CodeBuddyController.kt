package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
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

    private val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "codebuddy-engine").apply { isDaemon = true } }
    private val logs = ArrayDeque<String>()
    private val lock = Any()

    @Volatile private var phase = "stopped"
    @Volatile private var port = DEFAULT_PORT
    @Volatile private var version: String? = null
    @Volatile private var error: String? = null
    @Volatile private var process: CodeBuddyProcess? = null

    private val rootfs = File(File(app.filesDir, "runtime"), "rootfs")

    /** The image carries the CLI; a missing file means this build has no runtime yet. */
    fun installed(): Boolean {
        val bin = File(rootfs, "usr/local/bin/codebuddy")
        return try {
            Files.exists(bin.toPath(), LinkOption.NOFOLLOW_LINKS) || bin.exists()
        } catch (_: Exception) {
            bin.exists()
        }
    }

    fun status(): Map<String, Any?> = mapOf(
        "phase" to phase,
        "port" to port,
        "version" to version,
        "installedVersion" to installedVersion(),
        "error" to error,
        "installed" to installed(),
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
        worker.execute {
            try {
                // Already serving (a previous run, or a shell the user started): adopt it.
                val existing = probe(wanted)
                if (existing != null) {
                    port = wanted
                    version = existing
                    phase = "running"
                    log("[app] adopted the server already on 127.0.0.1:$wanted")
                    done(status(), null)
                    return@execute
                }
                if (process != null) stopBlocking()
                val chosen = freePort(wanted)
                if (chosen != wanted) log("[app] port $wanted is taken; using $chosen")
                port = chosen
                val manifest = RuntimeManifest.load(app)
                val launched = CodeBuddyProcess(app, manifest, rootfs, chosen, this)
                process = launched
                launched.start()
                val deadline = System.currentTimeMillis() + READY_TIMEOUT_MS
                while (System.currentTimeMillis() < deadline) {
                    val reported = probe(chosen)
                    if (reported != null) {
                        version = reported
                        phase = "running"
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
                done(null, "no_answer")
            } catch (e: Throwable) {
                stopBlocking()
                phase = "error"
                error = e.message ?: e.javaClass.simpleName
                log("[app] start failed: ${error}")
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
        worker.execute {
            val at = port
            // The server's own pid is the handle: `/api/v1/health` reports it, and
            // it survives the app forgetting a Process. The pid file is the fallback.
            val pid = probePid(at) ?: pidFromFile()
            if (pid == null) log("[app] no pid to stop; asking PRoot to exit instead")
            if (pid != null) signal(pid, OsConstants.SIGTERM)
            if (!awaitClosed(at, 6_000)) {
                if (pid != null) {
                    log("[app] still answering after SIGTERM; killing pid $pid")
                    signal(pid, OsConstants.SIGKILL)
                }
                if (!awaitClosed(at, 3_000)) {
                    phase = "error"
                    error = "still_running"
                    log("[app] the server still answers on 127.0.0.1:$at after stop")
                    done(status())
                    return@execute
                }
            }
            // The child is gone; PRoot follows on its own. Only insist if it lingers.
            val running = process
            if (running != null && !running.awaitExit(3_000)) running.force()
            process = null
            CodeBuddyProcess.clearPidFile(rootfs)
            phase = "stopped"
            error = null
            version = null
            done(status())
        }
    }

    /** Best-effort cleanup after a failed start; the UI's 停止 goes through [stop]. */
    private fun stopBlocking() {
        try {
            val pid = probePid(port) ?: pidFromFile()
            if (pid != null) signal(pid, OsConstants.SIGKILL)
            val running = process
            if (running != null && !running.awaitExit(2_000)) running.force()
        } catch (_: Throwable) {
        }
        process = null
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

    private fun awaitClosed(at: Int, millis: Long): Boolean {
        val deadline = System.currentTimeMillis() + millis
        while (System.currentTimeMillis() < deadline) {
            if (probe(at) == null) return true
            Thread.sleep(250)
        }
        return probe(at) == null
    }

    /** `/api/v1/health` carries the server's pid; only it can name the process to stop. */
    private fun probePid(at: Int): Int? = try {
        val body = getJson(at, "/api/v1/health") ?: return null
        JSONObject(body).optJSONObject("data")?.optInt("pid", -1)?.takeIf { it > 0 }
    } catch (_: Throwable) {
        null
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
    }
}
