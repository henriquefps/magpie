import CryptoKit
import Foundation
import Security

/// Self-signed TLS identity for the WebSocket server. There's no public CA
/// to get a real certificate from on a LAN with no domain name, so this is
/// the standard trust-on-first-use approach instead: generate a
/// self-signed cert once, and let clients pin to its exact fingerprint the
/// first time they see it (via the pairing QR code) rather than validating
/// a certificate chain that doesn't exist.
enum TLSIdentity {
    enum TLSError: Error {
        case opensslFailed
        case importFailed
    }

    private static let p12Password = "magpie"

    /// Loads the identity from `~/.config/magpie/identity.p12`, generating
    /// it on first run. Returns the identity (for `NWProtocolTLS.Options`)
    /// and its certificate's SHA-256 fingerprint (for the pairing QR).
    static func loadOrCreate() throws -> (identity: SecIdentity, fingerprint: String) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/magpie", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let p12URL = dir.appendingPathComponent("identity.p12")
        if !FileManager.default.fileExists(atPath: p12URL.path) {
            try generate(dir: dir, p12URL: p12URL)
        }

        let p12Data = try Data(contentsOf: p12URL)
        let identity = try importIdentity(p12Data: p12Data)
        let fingerprint = try fingerprint(for: identity)
        return (identity, fingerprint)
    }

    // MARK: - Generation (shells out to the system's openssl — no public
    // API on Apple platforms builds a self-signed X.509 cert from scratch
    // without a lot of low-level ASN.1 work; openssl at /usr/bin is part
    // of the base macOS install)

    private static func generate(dir: URL, p12URL: URL) throws {
        let certURL = dir.appendingPathComponent("cert.pem")
        let keyURL = dir.appendingPathComponent("key.pem")

        try run(
            "/usr/bin/openssl",
            [
                "req", "-x509", "-newkey", "rsa:2048",
                "-keyout", keyURL.path, "-out", certURL.path,
                "-days", "3650", "-nodes", "-subj", "/CN=magpie",
            ]
        )
        try run(
            "/usr/bin/openssl",
            [
                "pkcs12", "-export",
                "-inkey", keyURL.path, "-in", certURL.path,
                "-out", p12URL.path, "-passout", "pass:\(p12Password)",
            ]
        )

        // The key only needs to exist transiently to get packed into the
        // p12; no reason to leave a second copy of it on disk.
        try? FileManager.default.removeItem(at: keyURL)
    }

    private static func run(_ launchPath: String, _ arguments: [String]) throws {
        let task = Process()
        task.launchPath = launchPath
        task.arguments = arguments
        let errPipe = Pipe()
        task.standardError = errPipe
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            FileHandle.standardError.write(Data("openssl failed: \(stderr)\n".utf8))
            throw TLSError.opensslFailed
        }
    }

    // MARK: - Import / fingerprint

    private static func importIdentity(p12Data: Data) throws -> SecIdentity {
        let options: [String: Any] = [kSecImportExportPassphrase as String: p12Password]
        var rawItems: CFArray?
        let status = SecPKCS12Import(p12Data as CFData, options as CFDictionary, &rawItems)
        guard status == errSecSuccess,
            let items = rawItems as? [[String: Any]],
            let identity = items.first?[kSecImportItemIdentity as String]
        else {
            throw TLSError.importFailed
        }
        return (identity as! SecIdentity)
    }

    private static func fingerprint(for identity: SecIdentity) throws -> String {
        var certRef: SecCertificate?
        let status = SecIdentityCopyCertificate(identity, &certRef)
        guard status == errSecSuccess, let cert = certRef else { throw TLSError.importFailed }
        let derData = SecCertificateCopyData(cert) as Data
        let digest = SHA256.hash(data: derData)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
