import AppKit
import ArgumentParser
import Foundation
import UniformTypeIdentifiers

@main
struct Magpie: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "magpie",
        abstract: "Local-network universal clipboard + file drop between this Mac and paired Android phones.",
        subcommands: [Run.self, Pair.self, Doctor.self, Install.self],
        defaultSubcommand: Run.self
    )
}

struct Run: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run",
        abstract: "Run the daemon (default)."
    )

    @Option(name: .long, help: "TCP port to listen on.")
    var port: UInt16 = 7420

    @Flag(name: .long, help: "Skip startup checks.")
    var skipDoctor: Bool = false

    func run() throws {
        if !skipDoctor {
            let checks = DoctorReport.run(port: port)
            if !DoctorReport.allOK(checks) {
                FileHandle.standardError.write(Data("startup checks failed:\n".utf8))
                DoctorReport.print(checks)
                FileHandle.standardError.write(Data("\nfix the above or pass --skip-doctor\n".utf8))
                throw ExitCode(1)
            }
        }

        let pairing = PairingManager()
        let (identity, fingerprint) = try TLSIdentity.loadOrCreate()
        let server = WebSocketServer(port: port, pairing: pairing, identity: identity)
        let watcher = ClipboardWatcher()

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let menuBar = MainActor.assumeIsolated { MenuBarController(pairingCode: pairing.pairingCode) }
        let qrWindow = MainActor.assumeIsolated { QRCodeWindowController() }
        let deviceWindow = MainActor.assumeIsolated { DeviceManagerWindowController() }

        // Server -> local state. All three callbacks already arrive on the
        // main queue (WebSocketServer hops there before invoking them), so
        // it's safe to touch the pasteboard/watcher/menu bar directly here.
        server.onPairedCountChanged = { count in
            MainActor.assumeIsolated { menuBar.setPairedCount(count) }
        }
        server.onClipboardText = { text, from in
            MainActor.assumeIsolated { watcher.suppressNextChange() }
            ClipboardWriter.applyText(text)
            FileHandle.standardError.write(Data("← text from \(from) (\(text.count) chars)\n".utf8))
        }
        server.onClipboardImage = { data, mime, from in
            MainActor.assumeIsolated { watcher.suppressNextChange() }
            ClipboardWriter.applyImage(data, mime: mime)
            FileHandle.standardError.write(Data("← image from \(from) (\(data.count) bytes)\n".utf8))
        }
        server.onDevicePaired = { deviceName, nextCode in
            MainActor.assumeIsolated {
                menuBar.setPairingCode(nextCode)
                qrWindow.update(host: LocalNetwork.primaryIPv4Address(), port: port, code: nextCode, fingerprint: fingerprint)
            }
            notifyUser(title: "magpie", body: "\(deviceName) paired")
        }
        server.onFile = { data, name, _, from in
            do {
                let url = try FileReceiver.save(data, name: name)
                FileHandle.standardError.write(Data(
                    "← file from \(from): \(url.lastPathComponent) (\(data.count) bytes)\n".utf8
                ))
                notifyUser(title: "magpie", body: "received \(url.lastPathComponent) from \(from)")
            } catch {
                FileHandle.standardError.write(Data("failed to save file from \(from): \(error)\n".utf8))
            }
        }

        // Local clipboard -> paired phones. ClipboardWatcher polls on the
        // main run loop (Timer), so these fire on main already.
        watcher.onText = { text in
            let frame = ControlFrame(id: UUID().uuidString, type: .clipboardText, text: text)
            server.broadcast(frame, payload: nil)
        }
        watcher.onImage = { data, mime in
            let frame = ControlFrame(id: UUID().uuidString, type: .clipboardImage, mime: mime, bytes: data.count)
            server.broadcast(frame, payload: data)
        }

        MainActor.assumeIsolated {
            menuBar.onRegenerateCode = {
                let code = pairing.regenerateCode()
                MainActor.assumeIsolated {
                    menuBar.setPairingCode(code)
                    qrWindow.update(host: LocalNetwork.primaryIPv4Address(), port: port, code: code, fingerprint: fingerprint)
                }
                FileHandle.standardError.write(Data("new pairing code: \(code)\n".utf8))
            }
            menuBar.onShowQRCode = {
                MainActor.assumeIsolated {
                    qrWindow.update(host: LocalNetwork.primaryIPv4Address(), port: port, code: pairing.pairingCode, fingerprint: fingerprint)
                    qrWindow.show()
                }
            }
            menuBar.onManageDevices = {
                MainActor.assumeIsolated {
                    deviceWindow.update(devices: pairing.devices)
                    deviceWindow.show()
                }
            }
            deviceWindow.onForget = { token in
                pairing.forget(token: token)
                // Disconnecting (if the device is currently connected) is
                // async on the server's queue; the paired-count in the menu
                // bar self-corrects via onPairedCountChanged once that lands.
                server.disconnectDevice(token: token)
                MainActor.assumeIsolated {
                    deviceWindow.update(devices: pairing.devices)
                }
            }
            menuBar.onSendFile = {
                let panel = NSOpenPanel()
                panel.canChooseFiles = true
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                panel.begin { response in
                    guard response == .OK, let url = panel.url else { return }
                    guard let data = try? Data(contentsOf: url) else {
                        FileHandle.standardError.write(Data("couldn't read \(url.path)\n".utf8))
                        return
                    }
                    let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                        ?? "application/octet-stream"
                    let frame = ControlFrame(
                        id: UUID().uuidString, type: .file, mime: mime, bytes: data.count,
                        name: url.lastPathComponent
                    )
                    server.broadcast(frame, payload: data)
                    FileHandle.standardError.write(Data("→ sent file \(url.lastPathComponent) (\(data.count) bytes)\n".utf8))
                }
            }
            menuBar.onQuit = {
                server.stop()
                NSApp.terminate(nil)
            }
        }

        do {
            try server.start()
        } catch {
            FileHandle.standardError.write(Data("failed to start server on port \(port): \(error)\n".utf8))
            throw ExitCode(1)
        }
        watcher.start()

        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigint.setEventHandler {
            FileHandle.standardError.write(Data("\nshutting down\n".utf8))
            server.stop()
            NSApp.terminate(nil)
        }
        sigint.resume()
        signal(SIGINT, SIG_IGN)

        FileHandle.standardError.write(Data(
            "magpie listening on :\(port) (wss) · pairing code: \(pairing.pairingCode) · cert fp: \(fingerprint) · ^C to quit\n"
                .utf8
        ))
        app.run()
    }
}

struct Pair: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Print (or regenerate) the pairing code — for reference only, pairing itself is QR-only."
    )

    @Flag(name: .long, help: "Generate a new code instead of showing the current one.")
    var regenerate: Bool = false

    func run() throws {
        let pairing = PairingManager()
        let code = regenerate ? pairing.regenerateCode() : pairing.pairingCode
        print("pairing code: \(code)")
        print("pairing needs the QR code (it also carries this Mac's TLS certificate fingerprint,")
        print("which can't be typed by hand) — click the bird in the menu bar → Show QR code…")
        print("(regenerating only affects new pairings — already-paired phones keep working)")
    }
}

struct Doctor: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Check port availability and Downloads folder access."
    )

    @Option(name: .long, help: "TCP port to check.")
    var port: UInt16 = 7420

    func run() throws {
        let checks = DoctorReport.run(port: port)
        DoctorReport.print(checks)
        if !DoctorReport.allOK(checks) {
            throw ExitCode(1)
        }
    }
}
