package com.bogoch.rami_sales

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Receives "Share" from other apps (a list written in WhatsApp) and hands the text to the app.
 *
 * It has no screen of its own. The share menu opens its target in a new task, so with the filter on MainActivity
 * a second copy of the app would run next to an open one, each saving its own shopping list over the other's.
 * Passing it on with these flags reaches the copy that is already open, or starts the app when there is none.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = if (intent?.action == Intent.ACTION_SEND) {
            try {
                intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            } catch (_: RuntimeException) {
                null // another app's extras can fail to unpack
            }
        } else {
            null
        }
        startActivity(
            Intent(this, MainActivity::class.java)
                .setAction(MainActivity.ACTION_SHARED_TEXT)
                // empty: a file or a picture without text, the app says so. One character over the limit in
                // list_paste.dart, so the app knows the text was cut.
                .putExtra(MainActivity.EXTRA_SHARED_TEXT, text.orEmpty().take(MainActivity.MAX_CHARS + 1))
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
        )
        finish()
    }
}
