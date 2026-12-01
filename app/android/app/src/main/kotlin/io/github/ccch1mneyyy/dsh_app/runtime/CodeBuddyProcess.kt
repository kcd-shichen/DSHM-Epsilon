package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
import android.os.Build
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
 * The launch method is the runtime's, not one engine's: when tawcroot is on
 * (本机引擎 › 诊断 › 开发者选项, on by default), the prepared command goes
 * through [TawcrootLaunch] here too — same loader, same tree, same settings.
 *
 * No token and no socket handshake: readiness is the server answering
 * `/api/v1/info` (see [CodeBuddyController]).
 */
class CodeBuddyProcess(
    private val context: Context,
    private val manifest: RuntimeManifest,
    private val rootfs: File,
    private val port: Int,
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

        /** The manifest's guest-environment placeholder; its assignments go into the command line. */
        const val GUEST_ENV = "{GUEST_ENV}"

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
        // Same rule as `DshProcess.start()`: tawcroot when the stored option says so and this
        // build can run it. What this half does *not* do is tidy the tree — that rewrites the
        // rootfs both engines share, and only the DSH half owns that step; without it we stay
        // on PRoot with the reason the page already knows how to say.
        val tawcMissing = TawcrootLaunch.unavailable(context.applicationInfo.nativeLibraryDir, Build.VERSION.SDK_INT)
        val compatible = if (tawc.requested && !tawc.failed && tawcMissing == null) {
            DirectLaunch.select(rootfs, requested = true, safe = false)
        } else {
            DirectLaunch.Selection(false)
        }
        val tawcroot = tawc.requested && !tawc.failed && tawcMissing == null && compatible.direct
        val fallback = when {
            tawcMissing != null && tawc.requested -> tawcMissing
            tawc.requested && tawc.failed -> TawcrootLaunch.FAILED
            tawc.requested && !tawcroot -> compatible.fallbackReason
            else -> null
        }
        var plan: TawcrootLaunch.Plan? = null
        val prootArgv = argv()
        if (tawcroot) {
            plan = try {
                TawcrootLaunch.prepare(rootfs.canonicalPath, context.applicationInfo.nativeLibraryDir, prootArgv, hostEnvironment())
            } catch (e: TawcrootLaunch.Unsupported) {
                listener.onLog("[app] tawcroot fallback: ${e.message}; launching under PRoot this time")
                null
            }
        }
        val launchedMode = if (plan != null) "tawcroot" else "proot"
        launchDiagnostics.selected(launchedMode, if (plan != null) null else fallback)
        val builder = ProcessBuilder(prootArgv).directory(context.filesDir).redirectErrorStream(true)
        val env = builder.environment()
        env.clear()
        env.putAll(hostEnvironment())
        if (plan != null) {
            // tawcroot runs the same guest command through its own loader: its argv, cwd and
            // host environment replace PRoot's.
            TawcrootLaunch.writeDevView(plan.devView)
            builder.command(plan.argv).directory(File(plan.cwd))
            env.clear()
            env.putAll(plan.environment)
        }
        listener.onLog("[app] launch method: $launchedMode")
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
        // Whose process this is, readable on this side of the guest too: cleanup decides
        // by it (see `RuntimeProcessOwnership.owned`). The same two also travel inside
        // the command line, where the guest process can see them.
        put("DSH_GO_RUNTIME_ROOT", rootfs.canonicalPath)
        put("DSH_GO_RUNTIME_ENGINE", ENGINE)
    }

    private fun argv(): List<String> {
        val template = manifest.launchArgv
        val cut = template.indexOfLast { it == "/bin/sh" }
        check(cut > 0) { "runtime manifest has no shell tail" }
        val head = template.subList(0, cut).flatMap { arg ->
            // The guest's own environment travels inside the command line, where both
            // launchers can see it: the root it runs in, and whose process this is. Without
            // the second, DSH's cleanup reaped this engine too (He 2026-12-02).
            if (arg == GUEST_ENV) {
                listOf("DSH_GO_RUNTIME_ROOT=${rootfs.canonicalPath}", "DSH_GO_RUNTIME_ENGINE=$ENGINE")
            } else {
                listOf(expand(arg))
            }
        }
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
