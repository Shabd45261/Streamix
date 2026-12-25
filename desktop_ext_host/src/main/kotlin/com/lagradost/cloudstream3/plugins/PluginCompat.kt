package com.lagradost.cloudstream3.plugins

import android.content.Context
import android.content.res.Resources

/**
 * Compatibility host for CloudStream extensions that were built against the
 * full CloudStream app (the merged `cloudstream3` jar) rather than the
 * `library` artifact. Mirrors the copy the Android build ships so older
 * plugins like `com.eshk.eishkPlugin` (3isk) instantiate on desktop too.
 */
abstract class Plugin : BasePlugin() {
    @Throws(Throwable::class)
    open fun load(context: Context) {
        load()
    }

    /** Resources of the extension package when `requiresResources` is set. */
    var resources: Resources? = null

    /** Extension-provided settings screen; desktop hosts do not render one. */
    var openSettings: ((context: Context) -> Unit)? = null
}
