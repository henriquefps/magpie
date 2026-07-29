import Foundation

/// Wire message types. Mirrored on the Android side — keep the two in sync.
/// See ../../../README.md for the full protocol description.
enum MessageType: String, Codable {
    case clipboardText = "clipboard-text"
    case clipboardImage = "clipboard-image"
    case file = "file"
    case pairRequest = "pair-request"
    case pairAccepted = "pair-accepted"
    case pairRejected = "pair-rejected"
}

/// A control frame (sent as a WS text frame). `clipboardImage` and `file`
/// are immediately followed by a WS binary frame of exactly `bytes` length
/// — the payload. Other types carry no binary payload.
struct ControlFrame: Codable {
    let id: String
    let type: MessageType
    var text: String?
    var mime: String?
    var bytes: Int?
    var name: String?
    var token: String?
    var deviceName: String?
    var reason: String?

    /// True if a binary WS frame is expected to follow this control frame.
    var expectsBinaryPayload: Bool {
        type == .clipboardImage || type == .file
    }
}
