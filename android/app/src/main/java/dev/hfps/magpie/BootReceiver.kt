package dev.hfps.magpie

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

/** Restarts the sync service after a reboot — only if the phone has
 * paired with a Mac before (a token to reconnect with means "the user
 * wants this running," an unconfigured install shouldn't start anything). */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        if (!Prefs(context).isConfigured) return
        ContextCompat.startForegroundService(context, Intent(context, ClipboardSyncService::class.java))
    }
}
