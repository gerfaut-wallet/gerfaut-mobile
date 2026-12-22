package com.gerfautwallet.gerfaut

// The one thing a release build keeps from the intent that starts the
// activity: the wallet a tap on a transaction notice names. The
// notifications plugin sets the action and the extra; anything else an
// intent carries is dropped before the embedding or a plugin sees it.
object NotificationTap {
    // What the notifications plugin puts on the intent of a tap on one
    // of its notices, and the one extra of it the app reads.
    const val ACTION = "SELECT_NOTIFICATION"
    const val PAYLOAD = "payload"

    // The most a tap's extras weigh, parcelled. The plugin's carry a
    // notification id and a wallet id, a few hundred bytes at most.
    const val MOST_BYTES = 1024

    // A wallet id as the core hands them out, a UUID, with room for any
    // id of letters, digits and hyphens a vault may carry.
    private val WALLET_ID = Regex("[0-9A-Za-z-]{1,64}")

    // The wallet id to put back on the intent, or null.
    //
    // [replayed]: the intent was handed again to an activity made anew,
    // from the recent apps or after the system let it go. The tap was
    // served the first time; served again, it would open the wallet at
    // every return.
    //
    // [bytes] weighs the extras without reading them, and [payload]
    // reads the extra. Reading one extra reads them all, and a forged
    // intent can carry anything: too heavy, it is not read, and whatever
    // reading it throws, an unknown class or a nesting too deep for the
    // stack, it is no tap.
    //
    // [tooHeavy] is called for a tap dropped for its weight. A phone
    // that adds extras of its own to a tap would have every one of them
    // open the app and no wallet, with nothing to say why.
    fun kept(
        action: String?,
        replayed: Boolean,
        bytes: () -> Int,
        payload: () -> String?,
        tooHeavy: () -> Unit,
    ): String? {
        if (action != ACTION || replayed) return null
        var heavy = false
        val wallet = try {
            heavy = bytes() > MOST_BYTES
            if (heavy) null else payload()
        } catch (_: Throwable) {
            null
        }
        if (heavy) tooHeavy()
        return wallet?.takeIf { WALLET_ID.matches(it) }
    }
}
