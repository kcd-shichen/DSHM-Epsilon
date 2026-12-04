package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test

/**
 * The rootfs used to expose `/root/手机存储 -> /sdcard`. A recursive delete of any parent that
 * contained that link followed it and erased the phone's shared storage. These tests pin the two
 * properties that make the class of bug impossible: links are unlinked (never followed), and a
 * shared-storage path is refused before anything is deleted.
 */
class ProtectedDeleteTest {
    @Test fun aLinkToSharedStorageIsUnlinkedWithoutTouchingItsTarget() {
        val root = Files.createTempDirectory("protected-delete-root").toFile()
        val outside = Files.createTempDirectory("protected-delete-outside").toFile()
        val sentinel = File(outside, "keep.txt").apply { writeText("keep") }
        try {
            Files.createSymbolicLink(File(root, "手机存储").toPath(), outside.toPath())
            assertTrue(root.deleteRecursivelySafely())
            assertFalse(root.exists())
            assertTrue(sentinel.isFile)
            assertEquals("keep", sentinel.readText())
        } finally {
            outside.deleteRecursivelySafely()
        }
    }

    @Test fun sharedStorageAndItsAliasesAreRecognisedAsProtected() {
        for (path in listOf(
            "/storage/emulated/0",
            "/storage/emulated/0/DCIM",
            "/sdcard",
            "/sdcard/Movies",
            "/storage",
            "/data/media/0",
        )) {
            assertTrue(path, ProtectedDelete.isProtectedPath(File(path)))
        }
        val temp = Files.createTempDirectory("protected-delete-temp").toFile()
        try {
            assertFalse(ProtectedDelete.isProtectedPath(temp))
        } finally {
            temp.deleteRecursivelySafely()
        }
    }
}
