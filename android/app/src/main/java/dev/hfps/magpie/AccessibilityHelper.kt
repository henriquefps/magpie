package dev.hfps.magpie

import android.content.ComponentName
import android.content.Context
import android.provider.Settings

/**
 * An *enabled* accessibility service belonging to this app exempts it from
 * Android's "clipboard read requires focus" restriction (API 29+) — the
 * standard technique clipboard-manager apps rely on for full background
 * sync. Not part of the documented public contract, so treat as
 * best-effort per Android version/OEM, same caveat as everywhere else in
 * this app that touches background clipboard reads.
 */
fun isAccessibilityServiceEnabled(context: Context): Boolean {
    val expected = ComponentName(context, ClipboardAccessibilityService::class.java).flattenToString()
    val enabled =
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
            ?: return false
    return enabled.split(':').any { it.equals(expected, ignoreCase = true) }
}
