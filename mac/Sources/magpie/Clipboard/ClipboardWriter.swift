import AppKit
import Foundation

/// Applies clipboard content received from a paired phone to
/// NSPasteboard.general. Always call `watcher.suppressNextChange()`
/// immediately before either of these, so the write doesn't get picked up
/// by `ClipboardWatcher` and re-broadcast as a new local copy.
enum ClipboardWriter {
    static func applyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    static func applyImage(_ data: Data, mime: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if mime == "image/png" {
            pasteboard.setData(data, forType: .png)
        } else if let image = NSImage(data: data) {
            pasteboard.writeObjects([image])
        }
    }
}
