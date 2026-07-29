import AppKit
import Foundation

/// Polls NSPasteboard.general for changes — there's no push API for the
/// system pasteboard — and reports new text/image content. Ignores the
/// next change after `suppressNextChange()`, so applying a remote
/// clipboard update doesn't get immediately re-broadcast back out as if
/// it were a fresh local copy.
final class ClipboardWatcher {
    private var lastChangeCount: Int
    private var timer: Timer?
    private var suppressNext = false

    var onText: ((String) -> Void)?
    var onImage: ((Data, String) -> Void)?

    init() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    func start(interval: TimeInterval = 0.5) {
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Call right before writing remote content to the pasteboard so the
    /// next poll tick treats it as our own write, not a new local copy.
    /// Must be called on the main thread (same as `poll()`).
    func suppressNextChange() {
        suppressNext = true
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        if suppressNext {
            suppressNext = false
            return
        }

        if let text = pasteboard.string(forType: .string) {
            onText?(text)
            return
        }
        if let png = pasteboard.data(forType: .png) {
            onImage?(png, "image/png")
            return
        }
        if let tiff = pasteboard.data(forType: .tiff),
            let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        {
            onImage?(png, "image/png")
        }
    }
}
