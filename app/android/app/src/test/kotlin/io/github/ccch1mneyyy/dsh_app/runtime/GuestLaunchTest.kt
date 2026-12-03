package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** One assembly for both engines: mounts, guest environment, and the tail each half brings. */
class GuestLaunchTest {
    private fun rootfs(): File = Files.createTempDirectory("guest-launch-").toFile().also {
        File(it, "root").mkdirs()
    }

    private fun template() = listOf(
        "libproot.so", "--kill-on-exit", "-b", "{ROOTFS}:{ROOTFS}",
        "/usr/bin/env", "-i", "HOME=/root", "{GUEST_ENV}",
        "/bin/sh", "-c", "exec /usr/local/bin/dsh web --port {PORT} --no-open",
    )

    private fun expand(root: File) = { value: String ->
        value.replace("{ROOTFS}", root.canonicalPath).replace("{PORT}", "3080")
    }

    private fun build(
        root: File,
        binds: List<String> = emptyList(),
        transform: (String) -> String? = { null },
        tail: List<String>? = null,
    ) = GuestLaunch.build(
        template = template(),
        rootfs = root,
        direct = false,
        binds = binds,
        expand = expand(root),
        guestEnv = mapOf(
            "DSH_GO_RUNTIME_ROOT" to root.canonicalPath,
            "DSH_GO_RUNTIME_ENGINE" to "dsh",
        ),
        transform = transform,
        tail = tail,
    )

    @Test
    fun `dsh keeps the manifest tail and expands placeholders`() {
        val root = rootfs()
        try {
            val result = build(root)
            assertTrue(result.guestEnvPlaced)
            assertEquals(
                listOf(
                    "libproot.so", "--kill-on-exit",
                    "/usr/bin/env", "-i", "HOME=/root",
                    "DSH_GO_RUNTIME_ROOT=${root.canonicalPath}", "DSH_GO_RUNTIME_ENGINE=dsh",
                    "/bin/sh", "-c", "exec /usr/local/bin/dsh web --port 3080 --no-open",
                ),
                result.argv,
            )
        } finally {
            root.deleteRecursivelySafely()
        }
    }

    @Test
    fun `binds go in before env and the same-path bind is dropped`() {
        val root = rootfs()
        try {
            val same = DirectLaunch.samePathBind(root)
            val argv = build(
                root,
                binds = listOf(same, "/storage/emulated/0:/sdcard", "/storage"),
            ).argv
            val envAt = argv.indexOf("/usr/bin/env")
            assertEquals(
                listOf("-b", "/storage/emulated/0:/sdcard", "-b", "/storage"),
                argv.subList(envAt - 4, envAt),
            )
            assertFalse(argv.contains(same))
        } finally {
            root.deleteRecursivelySafely()
        }
    }

    @Test
    fun `codebuddy replaces the shell tail and drops dsh web`() {
        val root = rootfs()
        try {
            val tail = listOf(
                "/bin/sh", "-c",
                "echo $$ > /tmp/codebuddy.pid; exec /usr/local/bin/codebuddy --serve --host 127.0.0.1 --port 4599 --auth none",
            )
            val argv = build(root, binds = listOf("/storage/emulated/0:/sdcard"), tail = tail).argv
            assertEquals(tail, argv.takeLast(tail.size))
            assertFalse(argv.any { it.contains("dsh web") })
            assertEquals("/storage/emulated/0:/sdcard", argv[argv.indexOf("-b") + 1])
        } finally {
            root.deleteRecursivelySafely()
        }
    }

    @Test
    fun `transform rewrites an engine argument before expansion`() {
        val root = rootfs()
        try {
            val argv = build(root, transform = { arg ->
                if (arg.startsWith("exec /usr/local/bin/dsh web")) "$arg --patch {ROOTFS}/x.yml" else null
            }).argv
            assertEquals("exec /usr/local/bin/dsh web --port 3080 --no-open --patch ${root.canonicalPath}/x.yml", argv.last())
        } finally {
            root.deleteRecursivelySafely()
        }
    }
}
