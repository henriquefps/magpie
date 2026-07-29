package dev.hfps.magpie

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent

/**
 * Does nothing with accessibility events — its only purpose is that an
 * *enabled* accessibility service belonging to this app grants the app an
 * exemption from Android's background clipboard-read restriction (see
 * AccessibilityHelper.kt). Purely opt-in: the user has to enable it
 * manually in System Settings, and the description shown there explains
 * exactly what it's for.
 */
class ClipboardAccessibilityService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}
    override fun onInterrupt() {}
}
