package dev.hfps.magpie

import android.content.Context
import android.os.Build

/** Connection settings entered once on the pairing screen. */
class Prefs(context: Context) {
    private val sp = context.getSharedPreferences("magpie", Context.MODE_PRIVATE)

    var host: String
        get() = sp.getString("host", "") ?: ""
        set(value) = sp.edit().putString("host", value).apply()

    var port: Int
        get() = sp.getInt("port", 7420)
        set(value) = sp.edit().putInt("port", value).apply()

    var token: String
        get() = sp.getString("token", "") ?: ""
        set(value) = sp.edit().putString("token", value).apply()

    /** SHA-256 fingerprint (lowercase hex) of the Mac's self-signed TLS
     * certificate, pinned from the pairing QR (trust-on-first-use — there's
     * no CA to validate against on a LAN with no domain). */
    var certFingerprint: String
        get() = sp.getString("certFingerprint", "") ?: ""
        set(value) = sp.edit().putString("certFingerprint", value).apply()

    val deviceName: String
        get() = Build.MODEL ?: "Android device"

    val isConfigured: Boolean
        get() = host.isNotBlank() && token.isNotBlank() && certFingerprint.isNotBlank()
}
