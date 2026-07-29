import Foundation

/// Tracks the current one-time pairing code (for new devices) and the set
/// of already-paired devices (by token). Regenerating the pairing code
/// never invalidates devices that already paired — once a token is
/// accepted it's remembered permanently in `pairedDevices`, independent of
/// whatever the current pairing code is.
final class PairingManager {
    private let stateFile: URL
    private(set) var pairingCode: String
    private var pairedDevices: [String: String]  // permanent device token -> device name

    init() {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/magpie", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.stateFile = dir.appendingPathComponent("paired-devices.json")

        if let data = try? Data(contentsOf: stateFile),
            let state = try? JSONDecoder().decode(State.self, from: data)
        {
            self.pairingCode = state.pairingCode
            self.pairedDevices = state.pairedDevices
        } else {
            self.pairingCode = Self.generateCode()
            self.pairedDevices = [:]
        }
        save()
    }

    /// Regenerate the code new devices must enter. Already-paired devices
    /// are unaffected.
    func regenerateCode() -> String {
        pairingCode = Self.generateCode()
        save()
        return pairingCode
    }

    /// Validates an incoming pair-request. Returns the permanent device
    /// token the caller should use from now on, or `nil` on rejection.
    ///
    /// The one-time pairing code and a device's long-term credential are
    /// deliberately different strings: reusing the pairing code itself as
    /// the ongoing token would mean anyone who ever saw it (an old QR
    /// screenshot, a shoulder-surfed code) could keep reconnecting with it
    /// forever. So a successful pair-request mints a brand-new device
    /// token, and the pairing code is retired immediately — regenerated —
    /// meaning it authorizes nothing at all afterward, not even a
    /// reconnect from the device that just used it (that device now has
    /// its own token for that).
    func authorize(token: String, deviceName: String) -> String? {
        guard !token.isEmpty else { return nil }
        if pairedDevices[token] != nil { return token }
        guard token == pairingCode else { return nil }

        let deviceToken = Self.generateCode()
        pairedDevices[deviceToken] = deviceName
        pairingCode = Self.generateCode()
        save()
        return deviceToken
    }

    var pairedDeviceNames: [String] { Array(pairedDevices.values) }

    struct PairedDevice: Identifiable {
        var id: String { token }
        let token: String
        let name: String
    }

    var devices: [PairedDevice] {
        pairedDevices.map { PairedDevice(token: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Removes a paired device. It'll need a fresh pairing code to
    /// reconnect — its old token is gone for good.
    func forget(token: String) {
        pairedDevices.removeValue(forKey: token)
        save()
    }

    private func save() {
        let state = State(pairingCode: pairingCode, pairedDevices: pairedDevices)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateFile, options: .atomic)
    }

    /// 8 characters from an ambiguity-free alphabet (no 0/O/1/I), rendered
    /// as `XXXX-XXXX` for easy manual entry on the phone.
    private static func generateCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let chars = (0..<8).map { _ in alphabet.randomElement()! }
        let code = String(chars)
        let mid = code.index(code.startIndex, offsetBy: 4)
        return "\(code[..<mid])-\(code[mid...])"
    }

    private struct State: Codable {
        let pairingCode: String
        let pairedDevices: [String: String]
    }
}
