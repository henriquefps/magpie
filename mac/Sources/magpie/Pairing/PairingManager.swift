import Foundation

/// Tracks the current one-time pairing code (for new devices) and the set
/// of already-paired devices (by token). Regenerating the pairing code
/// never invalidates devices that already paired — once a token is
/// accepted it's remembered permanently in `pairedDevices`, independent of
/// whatever the current pairing code is.
final class PairingManager {
    private let stateFile: URL
    private(set) var pairingCode: String
    private var pairedDevices: [String: String]  // token -> device name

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

    /// Validates an incoming pair-request token. Already-paired tokens are
    /// always accepted; a token matching the current pairing code pairs a
    /// new device (recorded under `deviceName`) and is remembered from
    /// then on, even after the pairing code is later regenerated.
    func authorize(token: String, deviceName: String) -> Bool {
        guard !token.isEmpty else { return false }
        if pairedDevices[token] != nil { return true }
        guard token == pairingCode else { return false }
        pairedDevices[token] = deviceName
        save()
        return true
    }

    var pairedDeviceNames: [String] { Array(pairedDevices.values) }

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
