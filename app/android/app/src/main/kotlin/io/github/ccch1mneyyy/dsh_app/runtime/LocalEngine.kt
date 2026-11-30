package io.github.ccch1mneyyy.dsh_app.runtime

/**
 * The engines 本机 can run (app/lib/state/local_engine_state.dart).
 *
 * Native code that must act before Flutter is up reads the same stored name through
 * this type, so "which engine" is decoded in one place instead of compared as a
 * string at each call site. A missing or unknown name reads as DSH — the same
 * fallback the Dart side uses — so the two halves always agree.
 */
enum class LocalEngine(val wire: String, val nativeEarlyStart: Boolean) {
    /** Boots with the app: `LaunchStart` starts it beside Flutter. */
    dsh("dsh", true),

    /** Started by the Dart side (CodeBuddyController), a moment after Flutter is up. */
    codebuddy("codebuddy", false);

    companion object {
        private const val DEFAULT = "dsh"

        fun from(value: String?): LocalEngine {
            val name = value ?: DEFAULT
            return values().firstOrNull { it.wire == name } ?: dsh
        }
    }
}
