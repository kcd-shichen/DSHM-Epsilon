package io.github.ccch1mneyyy.dsh_app.runtime

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LocalEngineTest {
    @Test fun aMissingOrUnknownNameIsDshInBothHalves() {
        assertEquals(LocalEngine.dsh, LocalEngine.from(null))
        assertEquals(LocalEngine.dsh, LocalEngine.from(""))
        assertEquals(LocalEngine.dsh, LocalEngine.from("CodeBuddy"))
        assertEquals(LocalEngine.dsh, LocalEngine.from("weird"))
        assertEquals(LocalEngine.codebuddy, LocalEngine.from("codebuddy"))
        assertEquals(LocalEngine.dsh, LocalEngine.from("dsh"))
    }

    @Test fun theEarlyStartBelongsToDshAlone() {
        assertTrue(LocalEngine.dsh.bootsWithFlutter)
        assertFalse(LocalEngine.codebuddy.bootsWithFlutter)
    }

    @Test fun anUnusablePreferredPortFallsBackToTheChainThatAlwaysRan() {
        for (bad in listOf(0, 80, 65536, -1)) {
            val port = DshProcess.pickPort(bad)
            assertTrue("$bad picked $port", port in DshProcess.DEFAULT_PORT..DshProcess.DEFAULT_PORT + 20)
        }
    }
}
