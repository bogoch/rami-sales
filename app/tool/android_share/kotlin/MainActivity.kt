package com.bogoch.rami_sales

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The app's screen. Keeps text shared from another app until Dart asks for it (lib/shared_text.dart). */
class MainActivity : FlutterActivity() {
    private var sharedText: String? = null
    private var channel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Not again when Android rebuilds the screen, or when the app is reopened from the recent apps:
        // both bring the old intent back.
        val fromRecents = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !fromRecents) keep(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rami_sales/share").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(sharedText)
                    sharedText = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Shared while the app is open: tell Dart to come and take it. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (keep(intent)) channel?.invokeMethod("shared", null)
    }

    private fun keep(intent: Intent): Boolean {
        if (intent.action != ACTION_SHARED_TEXT) return false
        val text = try {
            intent.getStringExtra(EXTRA_SHARED_TEXT)
        } catch (_: RuntimeException) {
            null // extras can fail to unpack
        }
        // this screen can be started by any app, not only through ShareActivity
        sharedText = text?.take(MAX_CHARS + 1) ?: return false
        return true
    }

    companion object {
        const val ACTION_SHARED_TEXT = "com.bogoch.rami_sales.SHARED_TEXT"
        const val EXTRA_SHARED_TEXT = "text"
        const val MAX_CHARS = 10000 // kPasteMaxChars in list_paste.dart
    }
}
