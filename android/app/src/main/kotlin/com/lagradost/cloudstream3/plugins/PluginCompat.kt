package com.lagradost.cloudstream3.plugins

import android.content.Context
import android.content.res.Resources

/**
 * Compatibility host for CloudStream extensions that were built against the
 * full CloudStream app (the merged `cloudstream3` jar) rather than the
 * `library` artifact. The real class lives in CloudStream's app module; this
 * copy mirrors the members an extension actually uses so old plugins like
 * `com.eshk.eishkPlugin` (3isk) can still be instantiated and loaded.
 */
abstract class Plugin : BasePlugin() {
    @Throws(Throwable::class)
    open fun load(context: Context) {
        load()
    }

    /** Resources of the extension package when `requiresResources` is set. */
    var resources: Resources? = null

    /** Extension-provided settings screen, shown by hosts that support it. */
    var openSettings: ((context: Context) -> Unit)? = null
}
