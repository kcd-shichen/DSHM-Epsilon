package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import java.nio.file.Files

/**
 * Deletes that never follow a symlink and never touch shared phone storage.
 *
 * The 2026-12-02 accident: `/root/手机存储 -> /sdcard` was followed by
 * `File.deleteRecursively()`, and test cleanup erased the phone's shared storage.
 * These rules live in this file, not in an upstream one, so syncing from upstream
 * cannot collide with them. `PhoneStorage` and `RuntimeInstaller` only keep the
 * call sites that need them.
 */
internal object ProtectedDelete {
    /**
     * Absolute roots that an app-initiated recursive delete must never touch.
     *
     * The guest already sees shared storage at `/sdcard` through `PhoneStorage.binds()`.
     * It must never get a second, deletable path to the same tree (`/root/手机存储 -> /sdcard`
     * was exactly that): one recursive delete of `/root` would otherwise follow the link
     * and erase all of `/storage/emulated/0`, including DCIM, Movies and Download.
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
    fun isProtectedPath(file: File): Boolean {
        val path = runCatching { file.canonicalPath }.getOrElse { file.absolutePath }
        return PROTECTED_ROOTS.any { path == it || path.startsWith("$it/") }
    }

    /**
     * Removes the legacy `/root/手机存储 -> /sdcard` link left by older versions.
     *
     * Deleting the link is intentional: a recursive delete of `/root` must not be able to reach
     * shared storage through it. The guest still has `/sdcard` from `PhoneStorage.binds()`.
     */
    fun removeLegacyShortcut(rootfs: File) {
        val link = File(rootfs, "root/手机存储")
        try {
            val info = android.system.Os.lstat(link.path)
            if (android.system.OsConstants.S_ISLNK(info.st_mode) &&
                android.system.Os.readlink(link.path) == PhoneStorage.GUEST_PATH) {
                link.delete()
            }
        } catch (_: Exception) {
            // absent, or already a real directory
        }
    }
}

/** Recursive delete that removes symlinks without following them and copes with read-only dirs. */
internal fun File.deleteRecursivelySafely(): Boolean {
    // Unlink a symlink first; its target is never part of this tree. This is also what makes a
    // `/root/手机存储 -> /sdcard` style shortcut harmless.
    if (isSymlinkForDelete()) {
        delete()
        return !exists()
    }
    // Shared storage is user data. No app-initiated recursive delete may erase it, even if a
    // caller builds the path from a buggy fixture or a stale variable.
    if (ProtectedDelete.isProtectedPath(this)) {
        throw SecurityException("refusing to delete protected path: $absolutePath")
    }
    if (isDirectory) {
        if (!canWrite()) runCatching { android.system.Os.chmod(path, 0x1C0) } // 0700
        if (!canWrite()) setWritable(true) // no android.system off the device (JVM tests)
        listFiles()?.forEach { it.deleteRecursivelySafely() }
    }
    delete()
    return !exists()
}

private fun File.isSymlinkForDelete(): Boolean = try {
    android.system.OsConstants.S_ISLNK(android.system.Os.lstat(path).st_mode)
} catch (_: Exception) {
    // No android.system off the device (JVM tests).
    runCatching { Files.isSymbolicLink(toPath()) }.getOrDefault(false)
}
