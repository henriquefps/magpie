import Foundation

enum LocalNetwork {
    /// Best-guess LAN IPv4 address for the pairing QR code: the first
    /// non-loopback, non-link-local IPv4 address, preferring interfaces
    /// named `en*` (Wi-Fi/Ethernet on macOS) over VPN/virtual adapters
    /// that might otherwise sort first.
    static func primaryIPv4Address() -> String? {
        var candidates: [(name: String, ip: String)] = []

        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else { return nil }
        defer { freeifaddrs(ifaddrPtr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let flags = Int32(interface.ifa_flags)
            guard (flags & IFF_UP) == IFF_UP, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let ifaAddr = interface.ifa_addr, ifaAddr.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                ifaAddr, socklen_t(ifaAddr.pointee.sa_len),
                &hostname, socklen_t(hostname.count),
                nil, 0, NI_NUMERICHOST
            )
            guard result == 0 else { continue }

            let ip = String(cString: hostname)
            guard !ip.hasPrefix("169.254.") else { continue }  // link-local, not useful
            candidates.append((String(cString: interface.ifa_name), ip))
        }

        return candidates.first(where: { $0.name.hasPrefix("en") })?.ip ?? candidates.first?.ip
    }
}
