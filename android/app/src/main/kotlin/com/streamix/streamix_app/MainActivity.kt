package com.streamix.streamix_app

import android.app.PictureInPictureParams
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.util.Rational
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "streamix/system").setMethodCallHandler { call, result ->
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
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            enterPictureInPictureMode(
                                PictureInPictureParams.Builder()
                                    .setAspectRatio(Rational(16, 9))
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
    }
}
