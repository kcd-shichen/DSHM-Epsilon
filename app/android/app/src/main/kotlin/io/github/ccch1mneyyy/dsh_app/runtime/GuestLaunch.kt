package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File

/**
 * One place that turns the runtime manifest into a PRoot command line.
 *
 * `dsh web` and `codebuddy --serve` are two npm packages in one rootfs: they see the same
 * runtime, the same mounts and the same guest environment, and differ only in the command at
 * the end. Keeping the assembly here is what stops the two halves from drifting apart — a
 * mount or a placeholder added once is added for both (He 2026-12-04).
 */
internal object GuestLaunch {
    /** The manifest's guest-environment placeholder; its assignments go into the command line. */
    const val GUEST_ENV = "{GUEST_ENV}"

    private const val ENV = "/usr/bin/env"
    private const val SHELL = "/bin/sh"

    data class Command(val argv: List<String>, val guestEnvPlaced: Boolean)

    /**
     * [binds] are extra `-b host:guest` mounts, inserted right before `/usr/bin/env`.
     * [guestEnv] replaces [GUEST_ENV]. [transform] sees every argument of the engine's own
     * tail and may replace it (DSH's overlays). When [tail] is non-null it replaces
     * `/bin/sh -c …` and everything after it (CodeBuddy's own script).
     */
    fun build(
        template: List<String>,
        rootfs: File,
        direct: Boolean,
        binds: List<String>,
        expand: (String) -> String,
        guestEnv: Map<String, String>,
        transform: (String) -> String? = { null },
        tail: List<String>? = null,
    ): Command {
        check(template.isNotEmpty()) { "runtime manifest has no launch.argv" }
        val sameBind = DirectLaunch.samePathBind(rootfs)
        val launchArgv = DirectLaunch.prootArguments(rootfs, template, direct)
        val allBinds = binds.filterNot { expand(it) == sameBind }.distinct()
        val argv = ArrayList<String>(launchArgv.size + allBinds.size * 2 + guestEnv.size + 3)
        var bindsPlaced = false
        var guestEnvPlaced = false
        var afterEnv = false
        for (arg in launchArgv) {
            if (!bindsPlaced && arg == ENV) {
                allBinds.forEach { argv += "-b"; argv += it }
                bindsPlaced = true
                afterEnv = true
            }
            if (tail != null && afterEnv && arg == SHELL) {
                argv += tail
                return Command(argv, guestEnvPlaced)
            }
            if (arg == GUEST_ENV) {
                guestEnv.forEach { (k, v) -> argv += "$k=$v" }
                guestEnvPlaced = true
            } else {
                argv += expand(transform(arg) ?: arg)
            }
        }
        return Command(argv, guestEnvPlaced)
    }
}
