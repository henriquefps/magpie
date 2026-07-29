import Foundation

enum CheckStatus {
    case ok
    case warn(String)
    case fail(String)
}

struct Check {
    let name: String
    let status: CheckStatus
    let remediation: String?
}

enum DoctorReport {
    static func run(port: UInt16) -> [Check] {
        [
            checkPort(port),
            checkDownloadsWritable(),
        ]
    }

    /// Best-effort bind-and-release probe. Not perfectly race-free (the
    /// port could be taken between the probe and the real listener
    /// starting), but good enough to catch the common case of "magpie is
    /// already running" or another process squatting the port.
    static func checkPort(_ port: UInt16) -> Check {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else {
            return Check(name: "port \(port)", status: .warn("couldn't probe"), remediation: nil)
        }
        defer { close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY

        let result = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if result == 0 {
            return Check(name: "port \(port)", status: .ok, remediation: nil)
        }
        return Check(
            name: "port \(port)",
            status: .fail("already in use"),
            remediation: "another process is using port \(port), or magpie is already running (`--port` to use a different one)"
        )
    }

    static func checkDownloadsWritable() -> Check {
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        guard FileManager.default.isWritableFile(atPath: downloads.path) else {
            return Check(
                name: "Downloads folder", status: .fail("\(downloads.path) not writable"),
                remediation: "check permissions on the folder"
            )
        }
        return Check(name: "Downloads folder", status: .ok, remediation: nil)
    }

    static func print(_ checks: [Check]) {
        for c in checks {
            let (mark, label): (String, String) = {
                switch c.status {
                case .ok: return ("✓", "ok")
                case .warn(let msg): return ("!", msg)
                case .fail(let msg): return ("✗", msg)
                }
            }()
            Swift.print("\(mark) \(c.name): \(label)")
            if let r = c.remediation {
                Swift.print("    → \(r)")
            }
        }
    }

    /// True if no checks are in a hard-fail state. Warnings don't block.
    static func allOK(_ checks: [Check]) -> Bool {
        checks.allSatisfy {
            if case .fail = $0.status { return false }
            return true
        }
    }
}
