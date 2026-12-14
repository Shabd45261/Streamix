package com.lagradost.cloudstream3.syncproviders.providers

/**
 * Compatibility host for extensions that were compiled against CloudStream's
 * app module and read [Companion.headers] (the OpenSubtitles HTTP headers)
 * while building requests. The real implementation is a subtitle API that
 * needs the full app; extensions only use the constant headers, so that is
 * all this provides.
 */
class OpenSubtitlesApi {
    companion object {
        const val API_KEY = "uyBLgFD17MgrYmA0gSXoKllMJBelOYj2"
        const val HOST = "https://api.opensubtitles.com/api/v1"
        const val TAG = "OPENSUBS"
        const val userAgent = "Cloudstream3 v0.2"
        val headers = mapOf("user-agent" to userAgent, "Api-Key" to API_KEY)
    }
}
