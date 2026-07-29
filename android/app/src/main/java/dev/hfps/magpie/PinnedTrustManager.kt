package dev.hfps.magpie

import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import javax.net.ssl.X509TrustManager

/**
 * Trust-on-first-use: the Mac's certificate is self-signed (no CA exists
 * for a LAN with no domain name), so instead of validating a chain, this
 * pins to the exact SHA-256 fingerprint scanned from the pairing QR code.
 * Anything presenting a different certificate — including a real MITM on
 * the LAN — is rejected outright.
 */
class PinnedTrustManager(private val expectedFingerprint: String) : X509TrustManager {
    override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        throw CertificateException("client certificates not supported")
    }

    override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
        val cert = chain?.firstOrNull() ?: throw CertificateException("no certificate presented")
        val digest = MessageDigest.getInstance("SHA-256").digest(cert.encoded)
        val fingerprint = digest.joinToString("") { "%02x".format(it) }
        if (!fingerprint.equals(expectedFingerprint, ignoreCase = true)) {
            throw CertificateException(
                "certificate fingerprint mismatch — expected $expectedFingerprint, got $fingerprint"
            )
        }
    }

    override fun getAcceptedIssuers(): Array<X509Certificate> = arrayOf()
}
