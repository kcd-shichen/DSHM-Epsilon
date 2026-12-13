package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import kotlin.concurrent.thread

/**
 * `codebuddy --serve` in the same guest as `dsh web`.
 *
 * The engine's launch template (`assets/runtime/manifest.json`) is a proot
 * command line whose tail is `/bin/sh -c "… exec /usr/local/bin/dsh web …"`.
 * Everything before that tail — proot, its binds, and the `env -i` block — is
 * exactly what any guest process needs, so this class keeps the prefix and
 * swaps only the script. That way both engines see the same rootfs, mounts and
 * environment, and a runtime upgrade moves them together.
 *
 * How that command is executed — PRoot, or tawcroot when 本机引擎 › 诊断 › 开发者选项 选它 —
 * is not this class's decision: [GuestProcess] answers it for every engine in this rootfs.
 *
 * No token and no socket handshake: readiness is the server answering
 * `/api/v1/info` (see [CodeBuddyController]).
 */
class CodeBuddyProcess(
    private val context: Context,
    private val manifest: RuntimeManifest,
    private val rootfs: File,
    private val port: Int,
    /** 本机引擎's stored launch method — the container's option, read by its owner. */
    private val tawc: DirectLaunch.Preference,
    private val listener: Listener,
) {
    interface Listener {
        fun onLog(line: String)
        fun onExit(code: Int, expected: Boolean)
    }

    companion object {
        /** This half's name in `DSH_GO_RUNTIME_ENGINE`; DSH writes its own. */
        const val ENGINE = "codebuddy"

        private fun pidFileIn(rootfs: File) = File(rootfs, "tmp/codebuddy.pid")

        /** Only after the server is known to be down: a stale pid is worse than none. */
        fun clearPidFile(rootfs: File) {
            pidFileIn(rootfs).delete()
        }
    }

    private val tmp = File(context.cacheDir, "proot-tmp").apply { mkdirs() }
    private val pidFile = File(rootfs, "tmp/codebuddy.pid")

    @Volatile private var process: Process? = null
    @Volatile private var expectedExit = false

    /** How this container runs a command — shared with the DSH half, decided in one place. */
    private val guest by lazy {
        GuestProcess(
            context,
            manifest,
            rootfs,
            { line -> listener.onLog(line) },
            { busy -> if (busy) listener.onLog("[app] tidying PRoot's fake hard links before this launch") },
        )
    }

    /** The launch this run used, in the shape DSH reports its own (see [LaunchDiagnostics]). */
    val launchDiagnostics = LaunchDiagnostics()
    val executionMode: String? get() = launchDiagnostics.currentMode(alive)
    val alive: Boolean get() = process?.isAlive == true

    /** Spawns the server. [binds] are the same extra mounts `dsh web` would get. */
    @Synchronized
    fun start(binds: List<String> = emptyList()) {
        check(process == null) { "already running" }
        killStray()
        pidFile.delete()
        // Which method this start gets is the container's question, not this engine's:
        // the same `GuestProcess.choose` the DSH half calls, reading the same stored option.
        // This half has no leftovers beyond `killStray` above, so it says so and lets
        // `choose` ask the tree whether anything still runs in it.
        val mode = guest.choose(
            tawcEngine = tawc.saved == true,
            tawcFailed = tawc.failed,
            directEngine = false,
            directFailed = false,
            safe = false,
            binds = binds,
            // Nothing of ours to clean up beyond the stray above; `choose` asks the tree itself.
            cleanupComplete = true,
        )
        val prootArgv = argv(binds)
        val mapped = if (mode.tawc) guest.tawcPlan(prootArgv, hostEnvironment()) else null
        val plan = mapped?.plan
        // Switching the tree back to PRoot means rewriting it: not while the other engine runs.
        if (plan == null && TawcrootLinks.pending(rootfs)) guest.untangle()
        val method = if (plan != null) "tawcroot" else "proot"
        launchDiagnostics.selected(method, if (plan != null) null else (mapped?.reason ?: mode.fallbackReason))
        val builder = ProcessBuilder(prootArgv).directory(context.filesDir).redirectErrorStream(true)
        val env = builder.environment()
        env.clear()
        env.putAll(hostEnvironment())
        // tawcroot runs the same guest command through its own loader.
        if (plan != null) guest.applyPlan(builder, env, plan)
        listener.onLog("[app] launch method: $method")
        val started = builder.start()
        launchDiagnostics.spawned()
        process = started
        expectedExit = false
        listener.onLog("[app] launching codebuddy --serve on 127.0.0.1:$port")
        thread(name = "cb-log", isDaemon = true) { pump(started) }
        thread(name = "cb-wait", isDaemon = true) {
            val code = try { started.waitFor() } catch (_: InterruptedException) { -1 }
            synchronized(this) { if (process === started) process = null }
            if (!expectedExit) launchDiagnostics.failed("exit:$code")
            listener.onExit(code, expectedExit)
        }
    }

    /** PRoot exits once its child is gone; this is the "did it" question. */
    fun awaitExit(millis: Long): Boolean = try {
        process?.waitFor(millis, java.util.concurrent.TimeUnit.MILLISECONDS) ?: true
    } catch (_: InterruptedException) {
        false
    }

    /** The stop was ours: an exit after this is not a failure to report. */
    fun expectExit() { expectedExit = true }

    fun force() {
        process?.destroyForcibly()
    }

    /** A pid file left by a previous app process: only kill what still is codebuddy. */
    private fun killStray() {
        val pid: Int = pidFile.takeIf { it.isFile }?.readText()?.trim()?.toIntOrNull() ?: return
        val cmdline = File("/proc/$pid/cmdline").takeIf { it.isFile }?.readText().orEmpty()
        if (cmdline.contains("codebuddy")) {
            try {
                Os.kill(pid, OsConstants.SIGKILL)
                listener.onLog("[app] stopped a leftover codebuddy (pid $pid)")
            } catch (_: ErrnoException) {
                // Already gone: the pid file was stale.
            }
        }
        pidFile.delete()
    }

    /** PRoot itself is an Android binary: it needs the system linker paths. */
    private fun hostEnvironment(): Map<String, String> = linkedMapOf<String, String>().apply {
        put("PATH", "/system/bin:/system/xbin")
        put("HOME", context.filesDir.absolutePath)
        put("TMPDIR", tmp.absolutePath)
        put("ANDROID_ROOT", System.getenv("ANDROID_ROOT") ?: "/system")
        put("ANDROID_DATA", System.getenv("ANDROID_DATA") ?: "/data")
        put("PROOT_TMP_DIR", tmp.absolutePath)
        manifest.launchEnv.forEach { (k, v) -> put(k, expand(v)) }
        // Whose process this is, readable on this side of the guest too: cleanup decides by it
        // (see `RuntimeProcessOwnership.owned`). The same two also travel inside the command
        // line, where the guest process can see them.
        put("DSH_GO_RUNTIME_ROOT", rootfs.canonicalPath)
        put("DSH_GO_RUNTIME_ENGINE", ENGINE)
    }

    private fun argv(binds: List<String>): List<String> {
        // Same assembly as `dsh web`: manifest prefix, mounts, guest environment. Only the
        // shell tail differs, so both engines cannot disagree about the container.
        val tail = listOf("/bin/sh", "-c", script())
        val built = GuestLaunch.build(
            template = manifest.launchArgv,
            rootfs = rootfs,
            direct = false,
            binds = binds,
            expand = { expand(it) },
            guestEnv = mapOf(
                "DSH_GO_RUNTIME_ROOT" to rootfs.canonicalPath,
                "DSH_GO_RUNTIME_ENGINE" to ENGINE,
            ),
            tail = tail,
        )
        check(built.argv.takeLast(tail.size) == tail) { "runtime manifest has no shell tail" }
        return built.argv
    }

    /**
     * `exec` keeps one process; the pid file lets a later app process clean up.
     *
     * `DISABLE_AUTOUPDATER` is the engine's own switch: without it the server
     * installs a newer CLI under us (2.191.0) while the image still carries
     * 2.189.0, and the running server no longer matches the packaged one.
     */
    private fun script(): String =
        "echo \"[app] guest pid \$\$\" ; echo \$\$ > /tmp/codebuddy.pid; " +
            "DISABLE_AUTOUPDATER=1 exec /usr/local/bin/codebuddy --serve " +
            "--host 127.0.0.1 --port $port --auth none"

    private fun expand(value: String): String = value
        .replace("{NATIVE_LIB_DIR}", context.applicationInfo.nativeLibraryDir)
        .replace("{ROOTFS}", rootfs.canonicalPath)
        .replace("{TMP}", tmp.absolutePath)
        .replace("{FILES_DIR}", context.filesDir.absolutePath)
        .replace("{PORT}", port.toString())

    private fun pump(started: Process) {
        try {
            BufferedReader(InputStreamReader(started.inputStream)).use { reader ->
                reader.forEachLine { line -> if (line.isNotBlank()) listener.onLog(line) }
            }
        } catch (_: Exception) {
            // The stream closes when the process exits; nothing to report.
        }
    }
}
