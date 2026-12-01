package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
import java.io.File

/**
 * How this app runs a command inside the guest — the container's half, and nothing else.
 *
 * It knows no engine: `dsh web` and `codebuddy --serve` are two npm packages in one rootfs,
 * and 本机引擎 › 诊断 › 开发者选项 的 tawcroot 选的是「这棵树由谁来执行」，不是「哪个包怎么跑」。
 * Every engine therefore asks this one place which method it gets, and the tree is prepared
 * in one place too, so the two halves cannot drift apart (He 2026-12-02).
 *
 * The command itself stays with the caller: the manifest's tail is *what to run*, and each
 * engine swaps only that part.
 */
class GuestProcess(
    private val context: Context,
    private val manifest: RuntimeManifest,
    private val rootfs: File,
    /** One line for the engine's log card; the stream is the caller's business. */
    private val log: (String) -> Unit,
    /** The start is busy rewriting PRoot's fake hard links (true) or done (false). */
    private val onTidying: (Boolean) -> Unit,
) {
    /** The method one start settled on. [name] is what `LaunchDiagnostics` records. */
    data class Mode(val tawc: Boolean, val direct: Boolean, val fallbackReason: String?) {
        val name: String get() = if (tawc) "tawcroot" else if (direct) "direct" else "proot"
    }

    /** tawcroot's own argv/cwd/environment, or null plus the reason this start stayed on PRoot. */
    data class Tawcroot(val plan: TawcrootLaunch.Plan?, val reason: String? = null)

    /**
     * tawcroot wins over Direct when both are on; like Direct it needs PRoot's fake hard links
     * gone. The tree is rewritten only when both hold: the caller has finished with its own
     * leftovers ([cleanupComplete]), and nothing of this app still lives in the root — either
     * engine — which is what [busy] answers. That second half is asked here, once, so no
     * caller can forget it.
     */
    fun choose(
        tawcEngine: Boolean,
        tawcFailed: Boolean,
        directEngine: Boolean,
        directFailed: Boolean,
        safe: Boolean,
        binds: List<String>,
        cleanupComplete: Boolean,
    ): Mode {
        val tawcWanted = tawcEngine && !safe
        val tawcMissing = if (tawcWanted) unavailable() else null
        val tawcReady = tawcWanted && !tawcFailed && tawcMissing == null
        var selection = if (tawcReady) DirectLaunch.select(rootfs, requested = true, safe = false)
            else DirectLaunch.select(rootfs, directEngine, safe, directFailed)
        // Only PRoot's fake hard links stand in the way: tidy them once the tree is quiet.
        val tidy = selection.fallbackReason == DirectLaunch.INCOMPATIBLE
        if (tidy && cleanupComplete && !busy()) selection = tidy(binds)
        val tawc = tawcReady && selection.direct
        val direct = selection.direct && !tawcReady
        return Mode(tawc, direct, selection.fallbackReason ?: when {
            tawcWanted && tawcFailed -> TawcrootLaunch.FAILED
            tawcMissing != null -> tawcMissing
            (directEngine || tawcEngine) && safe -> "safeRecovery"
            else -> null
        })
    }

    /**
     * True when some process of this app still lives in that root — either engine. The tree may
     * only be rewritten when this is false, and an observation that could not be completed
     * counts as busy: not knowing is not permission.
     */
    fun busy(): Boolean {
        val myPid = android.os.Process.myPid()
        val snapshot = RuntimeProcessOwnership.scan(RuntimeProcessOwnership.SystemReader, android.os.Process.myUid(), myPid)
        if (!snapshot.observed) return true
        val roots = setOf(rootfs.absolutePath, rootfs.canonicalPath)
        return RuntimeProcessOwnership.owned(snapshot.records, roots, myPid).isNotEmpty()
    }

    /** Why tawcroot cannot run in this build, if it cannot. */
    fun unavailable(): String? =
        TawcrootLaunch.unavailable(context.applicationInfo.nativeLibraryDir, android.os.Build.VERSION.SDK_INT)

    /**
     * Maps the prepared PRoot command line onto tawcroot. Anything it cannot map leaves the
     * start on PRoot with [TawcrootLaunch.UNSUPPORTED] rather than an exception.
     */
    fun tawcPlan(argv: List<String>, hostEnvironment: Map<String, String>): Tawcroot = try {
        Tawcroot(
            TawcrootLaunch.prepare(
                rootfs.canonicalPath,
                context.applicationInfo.nativeLibraryDir,
                argv,
                hostEnvironment,
            )
        )
    } catch (e: TawcrootLaunch.Unsupported) {
        log("[dsh-app] tawcroot fallback: ${e.message}; compatible launch this time")
        Tawcroot(null, TawcrootLaunch.UNSUPPORTED)
    }

    /**
     * Puts a [TawcrootLaunch.Plan] onto the process builder: the dev view, tawcroot's own argv
     * and cwd, and its host environment. One place, because both halves run the same loader.
     */
    fun applyPlan(builder: ProcessBuilder, environment: MutableMap<String, String>, plan: TawcrootLaunch.Plan) {
        TawcrootLaunch.writeDevView(plan.devView)
        builder.command(plan.argv).directory(File(plan.cwd))
        environment.clear()
        environment.putAll(plan.environment)
    }

    /**
     * Direct was asked for and PRoot's fake hard links are the only obstacle: make them real
     * files ([L2sMigration]). Short of room or on an error this start stays on PRoot with
     * every name intact, and the next start carries on from there.
     */
    fun tidy(binds: List<String>): DirectLaunch.Selection {
        val started = System.nanoTime()
        // Every bind a PRoot launch may have used: this one's, plus the rootfs alias of earlier ones.
        val guestBinds = L2sMigration.bindTargets(
            DirectLaunch.prootArguments(rootfs, manifest.launchArgv, direct = false),
            binds + DirectLaunch.samePathBind(rootfs),
        )
        val result = try {
            L2sMigration(rootfs, ::syncFilesystems, guestBinds = guestBinds).run(onSlow = { onTidying(true) })
        } catch (e: Exception) {
            log("[dsh-app] direct fallback: tidying PRoot links stopped (${e.javaClass.simpleName}: ${e.message}); compatible launch this time, the next start continues")
            return DirectLaunch.Selection(false, DirectLaunch.MIGRATION_FAILED)
        } finally {
            onTidying(false)
        }
        if (result is L2sMigration.Result.NotEnoughSpace) {
            log("[dsh-app] direct fallback: tidying PRoot links needs ${result.need shr 20} MB plus ${L2sMigration.MARGIN shr 20} MB spare, ${result.free shr 20} MB free; compatible launch this time")
            return DirectLaunch.Selection(false, DirectLaunch.NOT_ENOUGH_SPACE)
        }
        log("[dsh-app] direct: moved ${(result as L2sMigration.Result.Done).links} PRoot links to real files in ${(System.nanoTime() - started) / 1_000_000} ms")
        val reason = DirectLaunch.compatibilityReason(rootfs)
        return DirectLaunch.Selection(reason == null, reason)
    }

    /**
     * PRoot or Direct is next and tawcroot left emulated hard links: turn them into files
     * ([TawcrootLinks]). Without room this start fails with what to do; nothing is lost,
     * tawcroot can still read every name.
     */
    fun untangle() {
        // Same rule as [tidy]: never rewrite a tree something is still running in.
        check(!busy()) { "the runtime tree is still in use; stop the engine before switching it back to PRoot" }
        val started = System.nanoTime()
        val result = try {
            TawcrootLinks(rootfs, ::syncFilesystems).run(onSlow = { onTidying(true) })
        } finally {
            onTidying(false)
        }
        if (result is TawcrootLinks.Result.NotEnoughSpace) {
            throw IllegalStateException("files from the tawcroot launch need ${result.need shr 20} MB plus " +
                "${L2sMigration.MARGIN shr 20} MB spare to switch back, ${result.free shr 20} MB free; free up space or turn tawcroot on again")
        }
        log("[dsh-app] tawcroot: turned ${(result as TawcrootLinks.Result.Done).names} linked names into files in ${(System.nanoTime() - started) / 1_000_000} ms")
    }
}
