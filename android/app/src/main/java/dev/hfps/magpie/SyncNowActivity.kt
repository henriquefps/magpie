package dev.hfps.magpie

import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity

/**
 * Invisible trampoline launched from the notification's "Sync clipboard
 * now" action. A `PendingIntent.getService()` call (what this used to be)
 * does NOT give the app real window focus, so the clipboard read silently
 * failed — only a genuinely focused Activity satisfies Android's
 * background clipboard-read restriction. This activity exists purely to
 * become that focused window for a fraction of a second: the read+send
 * happens in `onResume()` (the point the activity actually has focus),
 * then it finishes itself immediately.
 */
class SyncNowActivity : ComponentActivity() {
    override fun onResume() {
        super.onResume()
        ClipboardSyncService.syncClipboardNow(applicationContext)
        Toast.makeText(this, "Clipboard synced to Mac", Toast.LENGTH_SHORT).show()
        finish()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        overridePendingTransition(0, 0)
    }
}
