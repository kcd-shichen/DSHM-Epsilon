package io.github.ccch1mneyyy.dsh_app.runtime

import android.content.Context
import android.content.SharedPreferences

/**
 * 本机引擎 (`app/lib/state/local_engine_state.dart`), as the native side reads it.
 *
 * Two halves read the same stored name: Dart once it is up, and this package when it has to act
 * before that. Decoding it here — with Dart's own fallback — is what keeps them agreeing: a name
 * that is missing or unknown is DSH, in both halves.
 */
enum class LocalEngine(val wire: String, val bootsWithFlutter: Boolean) {
    /** `dsh web` on this phone, which [LaunchStart] boots beside Flutter. */
    dsh("dsh", true),

    /** `codebuddy --serve`, started by the Dart side once Flutter is up. */
    codebuddy("codebuddy", false);

    companion object {
        fun from(value: String?): LocalEngine = entries.firstOrNull { it.wire == value } ?: dsh
    }
}

/**
 * The Flutter preferences this package reads: shared_preferences' Android store
 * (`FlutterSharedPreferences`) with its `flutter.` key prefix.
 */
internal object EnginePreferences {
    private const val PREFS = "FlutterSharedPreferences"

    /** `engine.local`: which engine 本机 runs. */
    const val ENGINE = "flutter.engine.local"

    /** `engine.dsh.port`: the port 本机 DSH tries first. Absent or empty means "pick one". */
    const val PORT = "flutter.engine.dsh.port"

    /** `phone.storage`: mount the phone's shared storage into the guest at `/sdcard`. */
    const val PHONE_STORAGE = "flutter.phone_storage"

    fun store(context: Context): SharedPreferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** The storage toggle, read by both engines' launches so they agree on the mount. */
    fun phoneStorage(context: Context): Boolean = try {
        store(context).getBoolean(PHONE_STORAGE, false)
    } catch (_: Exception) {
        false
    }

    /** The port to try first, or null when nothing usable is stored: the engine then picks one. */
    fun preferredPort(context: Context): Int? =
        read(context, PORT)?.trim()?.toIntOrNull()?.takeIf { it in 1024..65535 }

    private fun read(context: Context, key: String): String? = try {
        store(context).getString(key, null)
    } catch (_: Exception) {
        null
    }
}
