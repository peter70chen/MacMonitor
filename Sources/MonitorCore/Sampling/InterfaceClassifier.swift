import Foundation

public struct IPv4CIDR: Equatable, Sendable {
    public let network: UInt32
    public let mask: UInt32

    public init?(parsing text: String) {
        let parts = text.split(separator: "/")
        guard parts.count == 2,
              let prefix = Int(parts[1]),
              (0...32).contains(prefix),
              let ip = Self.parseIPv4(String(parts[0])) else {
            return nil
        }
        let m: UInt32 = prefix == 0 ? 0 : (~UInt32(0) << (32 - prefix))
        self.mask = m
        self.network = ip & m
    }

    public func contains(_ ipv4HostOrder: UInt32) -> Bool {
        (ipv4HostOrder & mask) == network
    }

    public static func parseIPv4(_ string: String) -> UInt32? {
        let octets = string.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in octets {
            guard let byte = UInt32(part), byte <= 255 else { return nil }
            result = (result << 8) | byte
        }
        return result
    }

    public static func formatIPv4(_ hostOrder: UInt32) -> String {
        let a = (hostOrder >> 24) & 0xFF
        let b = (hostOrder >> 16) & 0xFF
        let c = (hostOrder >> 8) & 0xFF
        let d = hostOrder & 0xFF
        return "\(a).\(b).\(c).\(d)"
    }
}

public enum InterfaceCategory: Equatable, Sendable {
    case physical
    case tailscale
    case ignored
}

public struct InterfaceClassifier: Equatable, Sendable {
    public let includePatterns: [String]
    public let excludePatterns: [String]
    public let tailscaleCIDR: IPv4CIDR

    public init(config: NetworkConfig = .default) {
        self.includePatterns = config.include
        self.excludePatterns = config.exclude
        self.tailscaleCIDR = IPv4CIDR(parsing: config.tailscaleCIDR)
            ?? IPv4CIDR(parsing: "100.64.0.0/10")!
    }

    public func classify(name: String, tailscaleInterfaces: Set<String>) -> InterfaceCategory {
        if tailscaleInterfaces.contains(name) {
            return .tailscale
        }
        if name.hasPrefix("utun") {
            return .ignored
        }
        for pat in excludePatterns where Glob.matches(pattern: pat, text: name) {
            return .ignored
        }
        for pat in includePatterns where Glob.matches(pattern: pat, text: name) {
            return .physical
        }
        return .ignored
    }

    public func detectTailscaleInterfaces(
        ipv4Interfaces: [(name: String, ipv4HostOrder: UInt32)]
    ) -> [(name: String, ipv4: String)] {
        var found: [(name: String, ipv4: String)] = []
        var seen = Set<String>()
        for entry in ipv4Interfaces {
            guard entry.name.hasPrefix("utun"),
                  tailscaleCIDR.contains(entry.ipv4HostOrder),
                  !seen.contains(entry.name) else { continue }
            seen.insert(entry.name)
            found.append((name: entry.name, ipv4: IPv4CIDR.formatIPv4(entry.ipv4HostOrder)))
        }
        return found
    }
}
