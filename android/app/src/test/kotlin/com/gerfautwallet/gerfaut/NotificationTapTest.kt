package com.gerfautwallet.gerfaut

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

// What a release build keeps of the intent that starts it: a wallet id,
// from a tap on a notice, and nothing else.
class NotificationTapTest {
    private val wallet = "3f2b8c1e-9a4d-4e6f-8b7a-1c2d3e4f5a6b"

    private fun kept(
        action: String? = NotificationTap.ACTION,
        replayed: Boolean = false,
        bytes: Int = 200,
        tooHeavy: () -> Unit = { error("said to be too heavy") },
        payload: () -> String?,
    ) = NotificationTap.kept(action, replayed, { bytes }, payload, tooHeavy)

    @Test
    fun aTapOnANoticeKeepsItsWallet() {
        assertEquals(wallet, kept { wallet })
    }

    @Test
    fun anyOtherActionKeepsNothingAndReadsNothing() {
        for (action in listOf(null, "android.intent.action.MAIN", "SELECT_FOREGROUND_NOTIFICATION")) {
            assertNull(kept(action = action) { error("read under $action") })
        }
    }

    @Test
    fun aPayloadNotShapedLikeAWalletIdIsDropped() {
        val shapes = listOf(
            null,
            "",
            "../../etc",
            "w1 w2",
            "id\n",
            "x".repeat(65),
            "--dart-flags=--observe",
        )
        for (payload in shapes) {
            assertNull(payload, kept { payload })
        }
    }

    @Test
    fun extrasThatCannotBeReadAreNoTap() {
        assertNull(kept { throw RuntimeException("BadParcelable") })
        assertNull(kept { throw StackOverflowError() })
    }

    @Test
    fun extrasHeavierThanATapAreNotRead() {
        assertNull(kept(bytes = NotificationTap.MOST_BYTES + 1, tooHeavy = {}) { error("read") })
        assertEquals(wallet, kept(bytes = NotificationTap.MOST_BYTES) { wallet })
    }

    // Every other case above runs with a [tooHeavy] that throws: only
    // the weight of a tap served for the first time is told.
    @Test
    fun aTapDroppedForItsWeightIsToldOnce() {
        val heavy = NotificationTap.MOST_BYTES + 1
        var told = 0
        var read = 0
        assertNull(kept(bytes = heavy, tooHeavy = { told++ }) { read++; wallet })
        assertEquals(1, told)
        assertEquals(0, read)

        assertNull(kept(action = "android.intent.action.MAIN", bytes = heavy) { wallet })
        assertNull(kept(replayed = true, bytes = heavy) { wallet })
    }

    // Back from the recent apps, or remade by the system, the activity
    // gets the intent of the tap it served already.
    @Test
    fun aTapHandedAgainOpensNothing() {
        assertNull(kept(replayed = true) { error("read") })
    }
}
