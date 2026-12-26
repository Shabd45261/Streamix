package com.streamix.streamix_app

import android.app.PictureInPictureParams
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.util.Log
import android.util.Rational
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.launch

class MainActivity : FlutterActivity() {
    private var pipEnabled = false
    private var pipAspect: Rational = Rational(16, 9)
    private var channel: MethodChannel? = null
    private var extensionHost: ExtensionHost? = null
    private val pendingRepoLinks = mutableListOf<String>()

    private fun captureRepoLink(intent: android.content.Intent?) {
        val data = intent?.data ?: return
        if (data.scheme == "cloudstreamrepo") {
            val link = data.toString()
            synchronized(pendingRepoLinks) {
                if (!pendingRepoLinks.contains(link)) pendingRepoLinks.add(link)
            }
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureRepoLink(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val systemChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "streamix/system")
        channel = systemChannel
        systemChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setVolume" -> {
                    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    val target = ((call.arguments as? Double ?: 0.5) * max).toInt().coerceIn(0, max)
                    am.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                    result.success(target.toDouble() / max)
                }
                "setBrightness" -> {
                    val raw = (call.arguments as? Double ?: -1.0).toFloat()
                    runOnUiThread {
                        val attrs = window.attributes
                        attrs.screenBrightness = if (raw <= 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else raw.coerceIn(0.01f, 1f)
                        window.attributes = attrs
                    }
                    result.success(true)
                }
                "setSecure" -> {
                    val on = call.arguments as? Boolean ?: false
                    runOnUiThread {
                        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(true)
                }
                "keepScreenOn" -> {
                    val on = call.arguments as? Boolean ?: false
                    runOnUiThread {
                        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(true)
                }
                "setPipEnabled" -> {
                    // A map keeps the argument readable: {enabled, aspect}.
                    val args = call.arguments as? Map<*, *>
                    pipEnabled = args?.get("enabled") as? Boolean ?: false
                    val aspect = args?.get("aspect") as? Double
                    if (aspect != null) pipAspect = aspectToRational(aspect)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        // Android 12+: the system can enter PiP on the swipe home
                        // gesture without waiting for onUserLeaveHint.
                        setPictureInPictureParams(
                            PictureInPictureParams.Builder()
                                .setAspectRatio(pipAspect)
                                .setAutoEnterEnabled(pipEnabled)
                                .build()
                        )
                    }
                    result.success(true)
                }
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            enterPictureInPictureMode(
                                PictureInPictureParams.Builder()
                                    .setAspectRatio(pipAspect)
                                    .build()
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "webViewUserAgent" -> {
                    result.success(android.webkit.WebSettings.getDefaultUserAgent(this))
                }
                "getCookie" -> {
                    val url = call.arguments as? String ?: "https://www.youtube.com"
                    val cookie = android.webkit.CookieManager.getInstance().getCookie(url)
                    result.success(cookie)
                }
                "clearCookies" -> {
                    android.webkit.CookieManager.getInstance().removeAllCookies(null)
                    android.webkit.CookieManager.getInstance().flush()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        registerExtensionChannel(flutterEngine)
        captureRepoLink(intent)
        val deepLinks = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "streamix/deeplinks")
        deepLinks.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePending" -> {
                    val links = synchronized(pendingRepoLinks) {
                        val copy = pendingRepoLinks.toList()
                        pendingRepoLinks.clear()
                        copy
                    }
                    result.success(links)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// CloudStream extensions run in-process through ExtensionHost; this
    /// channel is the only bridge the Flutter side uses to reach them.
    private fun registerExtensionChannel(flutterEngine: FlutterEngine) {
        val host = ExtensionHost(this)
        extensionHost = host
        val extensions = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "streamix/extensions")
        extensions.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            fun str(key: String): String = args?.get(key)?.toString() ?: ""
            fun page(): Int = (args?.get("page") as? Number)?.toInt() ?: 1
            val wrapped = object : ExtensionHost.MethodChannelResult {
                override fun success(value: Any?) = result.success(value)
                override fun error(code: String, message: String?, details: Any?) = result.error(code, message, details)
            }
            val task: (suspend () -> Any?)? = when (call.method) {
                "loadExtension" -> ({ host.loadExtension(str("path")) })
                "unloadExtension" -> ({ host.unloadExtension(str("path")) })
                "listProviders" -> ({ host.listProviders() })
                "loadedExtensions" -> ({ host.loadedExtensions() })
                "getHome" -> ({ host.getHome(str("apiName"), page()) })
                "search" -> ({ host.search(str("apiName"), str("query"), page()) })
                "load" -> ({ host.load(str("apiName"), str("url")) })
                "loadLinks" -> ({ host.loadLinks(str("apiName"), str("url"), str("data")) })
                else -> null
            }
            if (task == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            host.scope.launch {
                try {
                    val value = task()
                    host.postResult(wrapped, value)
                } catch (t: Throwable) {
                    Log.e(ExtensionHost.TAG, "Channel ${call.method} failed", t)
                    host.postError(wrapped, "extension_error", t.message ?: t.javaClass.name, t)
                }
            }
        }
    }

    /// PiP accepts aspects between 0.42 and 2.39; clamp so a portrait short
    /// and a very wide film both stay legal.
    private fun aspectToRational(aspect: Double): Rational {
        val safe = aspect.coerceIn(0.42, 2.39)
        return Rational((safe * 1000).toInt(), 1000)
    }

    override fun onUserLeaveHint() {
        if (pipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !isInPictureInPictureMode) {
            try {
                enterPictureInPictureMode(
                    PictureInPictureParams.Builder()
                        .setAspectRatio(pipAspect)
                        .build()
                )
            } catch (_: Exception) {
                // Not allowed (e.g. no video surface yet): stay in the app.
            }
        }
        super.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: android.content.res.Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        // The player hides its controls in PiP; Flutter needs to know.
        channel?.invokeMethod("pipModeChanged", isInPictureInPictureMode)
    }
}
