import AppKit

/// Small window listing paired devices with a "Forget" button per row.
/// Plain manual frames (no NSTableView/autolayout) — the list is small
/// (a handful of phones), same style as the rest of this app's AppKit UI.
@MainActor
final class DeviceManagerWindowController: NSWindowController {
    private var rowViews: [NSView] = []
    private let emptyLabel: NSTextField

    var onForget: ((String) -> Void)?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "magpie — paired devices"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
    }

    override init(window: NSWindow?) {
        emptyLabel = NSTextField(labelWithString: "No devices paired yet.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        super.init(window: window)
        window?.contentView?.addSubview(emptyLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(devices: [PairingManager.PairedDevice]) {
        for view in rowViews { view.removeFromSuperview() }
        rowViews.removeAll()

        let rowHeight: CGFloat = 32
        let topMargin: CGFloat = 20
        let width: CGFloat = 320
        let height = max(120, topMargin * 2 + CGFloat(max(devices.count, 1)) * rowHeight)

        window?.setContentSize(NSSize(width: width, height: height))
        guard let contentView = window?.contentView else { return }

        emptyLabel.isHidden = !devices.isEmpty
        emptyLabel.frame = NSRect(x: 20, y: height / 2 - 10, width: width - 40, height: 20)

        for (index, device) in devices.enumerated() {
            let y = height - topMargin - CGFloat(index + 1) * rowHeight + 6

            let label = NSTextField(labelWithString: device.name)
            label.frame = NSRect(x: 20, y: y, width: 190, height: 20)
            label.lineBreakMode = .byTruncatingTail
            contentView.addSubview(label)
            rowViews.append(label)

            let button = NSButton(title: "Forget", target: self, action: #selector(forgetClicked(_:)))
            button.frame = NSRect(x: 220, y: y - 4, width: 80, height: 24)
            button.identifier = NSUserInterfaceItemIdentifier(device.token)
            contentView.addSubview(button)
            rowViews.append(button)
        }
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func forgetClicked(_ sender: NSButton) {
        guard let token = sender.identifier?.rawValue else { return }
        onForget?(token)
    }
}
