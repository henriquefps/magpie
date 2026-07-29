import Foundation
import Network
import Security

/// One accepted WebSocket connection, tracked from handshake through
/// pairing (or rejection/close). `pendingBinaryFrame` holds a
/// clipboard-image/file control frame while we wait for the binary WS
/// frame that must immediately follow it.
private final class ClientConnection {
    let connection: NWConnection
    var token: String?
    var deviceName: String?
    var pendingBinaryFrame: ControlFrame?

    var isPaired: Bool { token != nil }

    init(connection: NWConnection) {
        self.connection = connection
    }
}

/// Accepts WebSocket connections on a fixed TCP port, authorizes each via
/// a pair-request against `PairingManager`, and fans out clipboard/file
/// messages to every paired, connected client. All callbacks fire on the
/// main queue.
final class WebSocketServer {
    private let port: NWEndpoint.Port
    private let pairing: PairingManager
    private let identity: SecIdentity
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: ClientConnection] = [:]
    private let queue = DispatchQueue(label: "dev.hfps.magpie.server")

    var onClipboardText: ((String, _ from: String) -> Void)?
    var onClipboardImage: ((Data, String, _ from: String) -> Void)?
    var onFile: ((Data, String, String?, _ from: String) -> Void)?
    var onPairedCountChanged: ((Int) -> Void)?
    /// Fires when a new device pairs — pairing codes are single-use, so
    /// this is also how the UI learns the next code to show.
    var onDevicePaired: ((_ deviceName: String, _ nextCode: String) -> Void)?

    init(port: UInt16, pairing: PairingManager, identity: SecIdentity) {
        self.port = NWEndpoint.Port(rawValue: port)!
        self.pairing = pairing
        self.identity = identity
    }

    func start() throws {
        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true

        let tlsOptions = NWProtocolTLS.Options()
        guard let secIdentity = sec_identity_create(identity) else {
            throw TLSIdentity.TLSError.importFailed
        }
        sec_protocol_options_set_local_identity(tlsOptions.securityProtocolOptions, secIdentity)

        let parameters = NWParameters(tls: tlsOptions, tcp: .init())
        parameters.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)
        parameters.allowLocalEndpointReuse = true

        let listener = try NWListener(using: parameters, on: port)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                FileHandle.standardError.write(Data("listener failed: \(error)\n".utf8))
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for client in clients.values { client.connection.cancel() }
        clients.removeAll()
    }

    /// Forcibly closes any live connection currently using this device
    /// token — used right after the device is forgotten via the UI, so a
    /// still-open connection doesn't linger as if nothing happened.
    func disconnectDevice(token: String) {
        queue.async { [weak self] in
            guard let self else { return }
            for client in self.clients.values where client.token == token {
                client.connection.cancel()
            }
        }
    }

    /// Send a frame (and optional binary payload) to every paired,
    /// connected client, optionally skipping one connection — used to
    /// avoid echoing a message straight back to whoever sent it.
    func broadcast(_ frame: ControlFrame, payload: Data?, excluding: NWConnection? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            for client in self.clients.values where client.isPaired {
                guard client.connection !== excluding else { continue }
                self.send(frame, payload: payload, to: client.connection)
            }
        }
    }

    // MARK: - Accepting connections

    private func accept(_ connection: NWConnection) {
        let client = ClientConnection(connection: connection)
        clients[ObjectIdentifier(connection)] = client

        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let connection else { return }
            switch state {
            case .failed, .cancelled:
                self?.remove(connection)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveNext(on: connection, client: client)
    }

    private func remove(_ connection: NWConnection) {
        clients.removeValue(forKey: ObjectIdentifier(connection))
        publishPairedCount()
    }

    private func publishPairedCount() {
        let count = clients.values.filter(\.isPaired).count
        DispatchQueue.main.async { [onPairedCountChanged] in
            onPairedCountChanged?(count)
        }
    }

    // MARK: - Receiving

    private func receiveNext(on connection: NWConnection, client: ClientConnection) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if let error {
                FileHandle.standardError.write(Data("receive error: \(error)\n".utf8))
                return
            }
            if let data, let context {
                self.handle(data: data, context: context, connection: connection, client: client)
            }
            if connection.state == .ready {
                self.receiveNext(on: connection, client: client)
            }
        }
    }

    private func handle(
        data: Data, context: NWConnection.ContentContext, connection: NWConnection, client: ClientConnection
    ) {
        guard
            let metadata = context.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata
        else { return }

        switch metadata.opcode {
        case .text:
            guard let frame = try? JSONDecoder().decode(ControlFrame.self, from: data) else { return }
            handleControlFrame(frame, connection: connection, client: client)
        case .binary:
            guard let frame = client.pendingBinaryFrame else { return }
            client.pendingBinaryFrame = nil
            handleBinaryPayload(data, for: frame, connection: connection, client: client)
        case .close:
            connection.cancel()
        default:
            break
        }
    }

    private func handleControlFrame(_ frame: ControlFrame, connection: NWConnection, client: ClientConnection) {
        switch frame.type {
        case .pairRequest:
            let token = frame.token ?? ""
            let deviceName = frame.deviceName ?? "Android device"
            // authorize() regenerates pairingCode iff this is a brand-new
            // pairing (single-use codes) — comparing before/after is how
            // we tell a new pairing from a reconnect using an already-
            // issued device token.
            let codeBeforeAuth = pairing.pairingCode
            if let deviceToken = pairing.authorize(token: token, deviceName: deviceName) {
                client.token = deviceToken
                client.deviceName = deviceName
                send(
                    ControlFrame(
                        id: UUID().uuidString, type: .pairAccepted,
                        token: deviceToken, deviceName: Host.current().localizedName
                    ),
                    payload: nil, to: connection
                )
                publishPairedCount()
                if pairing.pairingCode != codeBeforeAuth {
                    let nextCode = pairing.pairingCode
                    DispatchQueue.main.async { [onDevicePaired] in onDevicePaired?(deviceName, nextCode) }
                }
            } else {
                send(
                    ControlFrame(id: UUID().uuidString, type: .pairRejected, reason: "invalid token"),
                    payload: nil, to: connection
                )
            }

        case .clipboardText:
            guard client.isPaired, let text = frame.text else { return }
            let from = client.deviceName ?? "phone"
            DispatchQueue.main.async { [onClipboardText] in onClipboardText?(text, from) }
            broadcastInternal(frame, payload: nil, excluding: connection)

        case .clipboardImage, .file:
            guard client.isPaired else { return }
            client.pendingBinaryFrame = frame

        case .pairAccepted, .pairRejected:
            break  // server-to-client only; ignore if a client ever sends one
        }
    }

    private func handleBinaryPayload(
        _ data: Data, for frame: ControlFrame, connection: NWConnection, client: ClientConnection
    ) {
        let from = client.deviceName ?? "phone"
        switch frame.type {
        case .clipboardImage:
            let mime = frame.mime ?? "image/png"
            DispatchQueue.main.async { [onClipboardImage] in onClipboardImage?(data, mime, from) }
            broadcastInternal(frame, payload: data, excluding: connection)
        case .file:
            let name = frame.name ?? "file"
            let mime = frame.mime
            DispatchQueue.main.async { [onFile] in onFile?(data, name, mime, from) }
        default:
            break
        }
    }

    /// Same as `broadcast`, but callable from `queue` directly (avoids a
    /// redundant hop back through `queue.async` from an already-queue
    /// context).
    private func broadcastInternal(_ frame: ControlFrame, payload: Data?, excluding: NWConnection?) {
        for client in clients.values where client.isPaired {
            guard client.connection !== excluding else { continue }
            send(frame, payload: payload, to: client.connection)
        }
    }

    // MARK: - Sending

    private func send(_ frame: ControlFrame, payload: Data?, to connection: NWConnection) {
        guard let json = try? JSONEncoder().encode(frame) else { return }

        let textMetadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let textContext = NWConnection.ContentContext(identifier: "text", metadata: [textMetadata])
        connection.send(content: json, contentContext: textContext, isComplete: true, completion: .contentProcessed { _ in })

        guard let payload else { return }
        let binaryMetadata = NWProtocolWebSocket.Metadata(opcode: .binary)
        let binaryContext = NWConnection.ContentContext(identifier: "binary", metadata: [binaryMetadata])
        connection.send(
            content: payload, contentContext: binaryContext, isComplete: true, completion: .contentProcessed { _ in }
        )
    }
}
