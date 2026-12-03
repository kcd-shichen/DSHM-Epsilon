package io.github.ccch1mneyyy.dsh_app.runtime

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings

/**
 * Optional access to the phone's shared storage from the Linux environment.
 *
 * With targetSdk 28 the app keeps legacy external storage, so the classic
 * READ/WRITE_EXTERNAL_STORAGE grant is enough; "All files access" is the fallback
 * for devices that don't honour legacy mode.
 */
object PhoneStorage {
    /** Guest path the phone's internal storage appears at. */
    const val GUEST_PATH = "/sdcard"

    fun hostRoot(): String = Environment.getExternalStorageDirectory().absolutePath // /storage/emulated/0

    fun isGranted(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && Environment.isExternalStorageManager()) return true
        val write = context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED
        if (!write) return false
        // Legacy view: the permission really grants file-path access to shared storage.
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Environment.isExternalStorageLegacy()
    }

    fun status(context: Context): Map<String, Any?> = mapOf(
        "granted" to isGranted(context),
        "permission" to (context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED),
        "legacy" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || Environment.isExternalStorageLegacy()),
        "guestPath" to GUEST_PATH,
        "hostPath" to hostRoot(),
    )

    /** proot `-b` values: the phone's storage at /sdcard, plus /storage for absolute paths apps share. */
    fun binds(): List<String> {
        // Skip the mount rather than fail the launch when the path isn't readable.
        if (!java.io.File(hostRoot()).canRead()) return emptyList()
        return listOf("${hostRoot()}:$GUEST_PATH", "/storage")
    }

    /**
     * The extra mounts one launch gets: the toggle is on, the permission is granted, and the
     * host path is readable. Every engine asks this, so `dsh web` and `codebuddy --serve`
     * cannot disagree about whether the phone's storage is mounted.
     */
    fun launchBinds(context: Context, enabled: Boolean): List<String> =
        if (enabled && isGranted(context)) binds() else emptyList()

    /**
     * Absolute roots that an app-initiated recursive delete must never touch.
     *
     * The guest already sees shared storage at `/sdcard` through [binds]. It must never get a
     * second, deletable path to the same tree (`/root/手机存储 -> /sdcard` was exactly that):
     * one recursive delete of `/root` would otherwise follow the link and erase all of
     * `/storage/emulated/0`, including DCIM, Movies and Download.
     */
    private val PROTECTED_ROOTS = listOf(
        "/storage/emulated",
        "/sdcard",
        "/storage",
        "/mnt/user/0/emulated",
        "/mnt/androidwritable/0/emulated",
        "/mnt/installer/0/emulated",
        "/data/media",
    )

    /** True for a path that is shared phone storage or any of its aliases. */
    fun isProtectedPath(file: java.io.File): Boolean {
        val path = runCatching { file.canonicalPath }.getOrElse { file.absolutePath }
        return PROTECTED_ROOTS.any { path == it || path.startsWith("$it/") }
    }

    /**
     * Removes the legacy `/root/手机存储 -> /sdcard` link left by older versions.
     *
     * Deleting the link is intentional: a recursive delete of `/root` must not be able to reach
     * shared storage through it. The guest still has `/sdcard` from [binds].
     */
    fun removeLegacyShortcut(rootfs: java.io.File) {
        val link = java.io.File(rootfs, "root/手机存储")
        try {
            val info = android.system.Os.lstat(link.path)
            if (android.system.OsConstants.S_ISLNK(info.st_mode) &&
                android.system.Os.readlink(link.path) == GUEST_PATH) {
                link.delete()
            }
        } catch (_: Exception) {
            // absent, or already a real directory
        }
    }

    /** Opens the system "All files access" page for this app (Android 11+). */
    fun allFilesAccessIntent(context: Context): Intent? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        return Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}
