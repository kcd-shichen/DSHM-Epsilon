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
 * No token and no socket handshake: readiness is the server answering
 * `/api/v1/info` (see [CodeBuddyController]).
 */
class CodeBuddyProcess(
    private val context: Context,
    private val manifest: RuntimeManifest,
    private val rootfs: File,
    private val port: Int,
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

    /** The launch this run used, in the shape DSH reports its own (see [LaunchDiagnostics]). */
    val launchDiagnostics = LaunchDiagnostics()
    val executionMode: String? get() = launchDiagnostics.currentMode(alive)
    val alive: Boolean get() = process?.isAlive == true

    /** Spawns the server. Readiness is polled by the controller. */
    @Synchronized
    fun start() {
        check(process == null) { "already running" }
        killStray()
        pidFile.delete()
        val builder = ProcessBuilder(argv()).directory(context.filesDir).redirectErrorStream(true)
        val env = builder.environment()
        env.clear()
        // PRoot itself is an Android binary: it needs the system linker paths.
        env["PATH"] = "/system/bin:/system/xbin"
        env["HOME"] = context.filesDir.absolutePath
        env["TMPDIR"] = tmp.absolutePath
        env["ANDROID_ROOT"] = System.getenv("ANDROID_ROOT") ?: "/system"
        env["ANDROID_DATA"] = System.getenv("ANDROID_DATA") ?: "/data"
        env["PROOT_TMP_DIR"] = tmp.absolutePath
        manifest.launchEnv.forEach { (k, v) -> env[k] = expand(v) }
        // Same two facts DSH writes into its guest: the root it runs in, and whose process
        // this is. Without the second, DSH's cleanup reaped this engine too.
        env["DSH_GO_RUNTIME_ROOT"] = rootfs.canonicalPath
        env["DSH_GO_RUNTIME_ENGINE"] = ENGINE
        // The template head is the PRoot line: this half never takes Direct or Tawcroot.
        launchDiagnostics.selected("proot", null)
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

    private fun argv(): List<String> {
        val template = manifest.launchArgv
        val cut = template.indexOfLast { it == "/bin/sh" }
        check(cut > 0) { "runtime manifest has no shell tail" }
        val head = template.subList(0, cut)
            // DSH's own env block; ours comes from the manifest and ProcessBuilder.
            .filterNot { it == "{GUEST_ENV}" }
            .map { expand(it) }
        return head + listOf("/bin/sh", "-c", script())
    }

    /** `exec` keeps one process; the pid file lets a later app process clean up. */
    private fun script(): String =
        "echo \"[app] guest pid \$\$\" ; echo \$\$ > /tmp/codebuddy.pid; exec /usr/local/bin/codebuddy --serve " +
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
