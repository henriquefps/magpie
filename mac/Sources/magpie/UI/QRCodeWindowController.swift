import AppKit

/// Small window showing the pairing QR code
/// (`magpie://<ip>:<port>/<code>?fp=<cert-sha256>`). The fingerprint is
/// what lets the phone pin trust to this exact self-signed certificate on
/// first pair (TOFU) instead of validating a CA chain that doesn't exist
/// for a LAN with no domain — which is also why there's no manual-entry
/// fallback anymore: typing a 64-character hex fingerprint by hand isn't
/// practical, so the QR is the only pairing path. `update(...)` is called
/// again whenever the pairing code changes (codes are single-use) so a
/// window left open stays current.
@MainActor
final class QRCodeWindowController: NSWindowController {
    private let imageView: NSImageView
    private let codeLabel: NSTextField
    private let hintLabel: NSTextField

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "magpie pairing"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
    }

    override init(window: NSWindow?) {
        imageView = NSImageView(frame: NSRect(x: 20, y: 90, width: 220, height: 220))
        imageView.imageScaling = .scaleProportionallyUpOrDown

        codeLabel = NSTextField(labelWithString: "")
        codeLabel.frame = NSRect(x: 20, y: 55, width: 220, height: 24)
        codeLabel.alignment = .center
        codeLabel.font = .monospacedSystemFont(ofSize: 16, weight: .medium)

        hintLabel = NSTextField(
            wrappingLabelWithString: "Scan with the magpie Android app."
        )
        hintLabel.frame = NSRect(x: 20, y: 15, width: 220, height: 36)
        hintLabel.alignment = .center
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor

        super.init(window: window)

        window?.contentView?.addSubview(imageView)
        window?.contentView?.addSubview(codeLabel)
        window?.contentView?.addSubview(hintLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(host: String?, port: UInt16, code: String, fingerprint: String) {
        codeLabel.stringValue = code
        guard let host else {
            imageView.image = nil
            hintLabel.stringValue = "Couldn't detect a LAN IP — pairing needs the QR code, so this Mac can't be paired right now."
            return
        }
        let qrString = "magpie://\(host):\(port)/\(code)?fp=\(fingerprint)"
        imageView.image = QRCodeGenerator.image(for: qrString)
        hintLabel.stringValue = "Scan with the magpie Android app."
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
