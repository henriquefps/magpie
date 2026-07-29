import AppKit

/// Status bar item — the only control surface for the daemon (runs as
/// `.accessory`, no dock icon, no window). Shows how many phones are
/// paired and connected, and the current pairing code for new devices.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let statusLabel: NSMenuItem
    private let pairingCodeLabel: NSMenuItem

    var onRegenerateCode: (() -> Void)?
    var onQuit: (() -> Void)?

    init(pairingCode: String) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        menu.autoenablesItems = false

        statusLabel = NSMenuItem(title: "0 devices connected", action: nil, keyEquivalent: "")
        statusLabel.isEnabled = false
        menu.addItem(statusLabel)

        pairingCodeLabel = NSMenuItem(title: "pairing code: \(pairingCode)", action: nil, keyEquivalent: "")
        pairingCodeLabel.isEnabled = false
        menu.addItem(pairingCodeLabel)

        menu.addItem(.separator())

        let regenerate = NSMenuItem(
            title: "Regenerate pairing code", action: #selector(regenerateClicked), keyEquivalent: ""
        )
        menu.addItem(regenerate)

        let quit = NSMenuItem(title: "Quit magpie", action: #selector(quitClicked), keyEquivalent: "q")
        menu.addItem(quit)

        for item in [regenerate, quit] { item.target = self }

        statusItem.menu = menu

        if let button = statusItem.button {
            if let symbol = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "magpie") {
                symbol.isTemplate = true
                button.image = symbol
            } else {
                // Fallback if this SF Symbol isn't available on the running OS.
                button.title = "🐦"
            }
        }
    }

    func setPairedCount(_ count: Int) {
        statusLabel.title = count == 1 ? "1 device connected" : "\(count) devices connected"
    }

    func setPairingCode(_ code: String) {
        pairingCodeLabel.title = "pairing code: \(code)"
    }

    @objc private func regenerateClicked() { onRegenerateCode?() }
    @objc private func quitClicked() { onQuit?() }
}
