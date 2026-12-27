import Foundation

public enum ServiceExpected: String, Codable, Equatable, Sendable {
    case always
    case scheduled
}

public struct TCPProbeConfig: Codable, Equatable, Sendable {
    public var host: String
    public var port: UInt16
    public var label: String?

    public init(host: String = "127.0.0.1", port: UInt16, label: String? = nil) {
        self.host = host
        self.port = port
        self.label = label
    }

    enum CodingKeys: String, CodingKey {
        case host, port, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? "127.0.0.1"
        port = try c.decode(UInt16.self, forKey: .port)
        label = try c.decodeIfPresent(String.self, forKey: .label)
    }
}

public struct ServiceChecks: Codable, Equatable, Sendable {
    public var requireTailnetInterface: Bool
    public var tcpProbes: [TCPProbeConfig]

    public init(requireTailnetInterface: Bool = false, tcpProbes: [TCPProbeConfig] = []) {
        self.requireTailnetInterface = requireTailnetInterface
        self.tcpProbes = tcpProbes
    }

    enum CodingKeys: String, CodingKey {
        case requireTailnetInterface, tcpProbes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requireTailnetInterface = try c.decodeIfPresent(Bool.self, forKey: .requireTailnetInterface) ?? false
        tcpProbes = try c.decodeIfPresent([TCPProbeConfig].self, forKey: .tcpProbes) ?? []
    }
}

public struct MatchClause: Codable, Equatable, Sendable {
    public var executablePathPrefix: String?
    public var executablePathRegex: String?
    public var executableNameRegex: String?
    public var argumentsContain: [String]?
    public var argumentsRegex: String?

    public var isEmpty: Bool {
        executablePathPrefix == nil
            && executablePathRegex == nil
            && executableNameRegex == nil
            && (argumentsContain?.isEmpty ?? true)
            && argumentsRegex == nil
    }

    public var needsArguments: Bool {
        !(argumentsContain?.isEmpty ?? true) || argumentsRegex != nil
    }

    public init(
        executablePathPrefix: String? = nil,
        executablePathRegex: String? = nil,
        executableNameRegex: String? = nil,
        argumentsContain: [String]? = nil,
        argumentsRegex: String? = nil
    ) {
        self.executablePathPrefix = executablePathPrefix
        self.executablePathRegex = executablePathRegex
        self.executableNameRegex = executableNameRegex
        self.argumentsContain = argumentsContain
        self.argumentsRegex = argumentsRegex
    }

    enum CodingKeys: String, CodingKey {
        case executablePathPrefix
        case executablePathRegex
        case executableNameRegex
        case argumentsContain
        case argumentsRegex
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        executablePathPrefix = try c.decodeIfPresent(String.self, forKey: .executablePathPrefix)
        executablePathRegex = try c.decodeIfPresent(String.self, forKey: .executablePathRegex)
        executableNameRegex = try c.decodeIfPresent(String.self, forKey: .executableNameRegex)
        argumentsRegex = try c.decodeIfPresent(String.self, forKey: .argumentsRegex)
        if let single = try? c.decodeIfPresent(String.self, forKey: .argumentsContain) {
            argumentsContain = [single]
        } else {
            argumentsContain = try c.decodeIfPresent([String].self, forKey: .argumentsContain)
        }
    }
}

public struct MatchSpec: Codable, Equatable, Sendable {
    public var anyOf: [MatchClause]

    public init(anyOf: [MatchClause]) {
        self.anyOf = anyOf
    }

    private enum CodingKeys: String, CodingKey {
        case anyOf
    }

    public init(from decoder: Decoder) throws {
        if let c = try? decoder.container(keyedBy: CodingKeys.self), c.contains(.anyOf) {
            anyOf = try c.decode([MatchClause].self, forKey: .anyOf)
        } else {
            anyOf = [try MatchClause(from: decoder)]
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(anyOf, forKey: .anyOf)
    }
}

public struct ServiceRule: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var displayName: String
    public var shortLabel: String
    public var enabled: Bool
    public var expected: ServiceExpected
    public var verified: Bool
    public var launchdLabel: String?
    public var match: MatchSpec
    public var checks: ServiceChecks

    public init(
        id: String,
        displayName: String,
        shortLabel: String,
        enabled: Bool = true,
        expected: ServiceExpected = .always,
        verified: Bool = true,
        launchdLabel: String? = nil,
        match: MatchSpec,
        checks: ServiceChecks = ServiceChecks()
    ) {
        self.id = id
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.enabled = enabled
        self.expected = expected
        self.verified = verified
        self.launchdLabel = launchdLabel
        self.match = match
        self.checks = checks
    }

    enum CodingKeys: String, CodingKey {
        case id, displayName, shortLabel, shortName, enabled, expected, verified, launchdLabel, match, checks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        displayName = try c.decode(String.self, forKey: .displayName)
        if let label = try c.decodeIfPresent(String.self, forKey: .shortLabel) {
            shortLabel = label
        } else if let legacy = try c.decodeIfPresent(String.self, forKey: .shortName) {
            shortLabel = legacy
        } else {
            shortLabel = String(id.prefix(3)).uppercased()
        }
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        expected = try c.decodeIfPresent(ServiceExpected.self, forKey: .expected) ?? .always
        verified = try c.decodeIfPresent(Bool.self, forKey: .verified) ?? true
        launchdLabel = try c.decodeIfPresent(String.self, forKey: .launchdLabel)
        match = try c.decode(MatchSpec.self, forKey: .match)
        checks = try c.decodeIfPresent(ServiceChecks.self, forKey: .checks) ?? ServiceChecks()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(displayName, forKey: .displayName)
        try c.encode(shortLabel, forKey: .shortLabel)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(expected, forKey: .expected)
        try c.encode(verified, forKey: .verified)
        try c.encodeIfPresent(launchdLabel, forKey: .launchdLabel)
        try c.encode(match, forKey: .match)
        try c.encode(checks, forKey: .checks)
    }

    public static func isValidShortLabel(_ label: String) -> Bool {
        guard (1...3).contains(label.count) else { return false }
        return label.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x41 && scalar.value <= 0x5A)
        }
    }
}

public struct SamplingConfig: Codable, Equatable, Sendable {
    public var fastSeconds: Int
    public var mediumSeconds: Int
    public var slowSeconds: Int

    public static let `default` = SamplingConfig(fastSeconds: 2, mediumSeconds: 10, slowSeconds: 60)

    public init(fastSeconds: Int = 2, mediumSeconds: Int = 10, slowSeconds: Int = 60) {
        self.fastSeconds = max(1, fastSeconds)
        self.mediumSeconds = max(self.fastSeconds, mediumSeconds)
        self.slowSeconds = max(self.mediumSeconds, slowSeconds)
    }

    enum CodingKeys: String, CodingKey {
        case fastSeconds, mediumSeconds, slowSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let f = try c.decodeIfPresent(Int.self, forKey: .fastSeconds) ?? 2
        let m = try c.decodeIfPresent(Int.self, forKey: .mediumSeconds) ?? 10
        let s = try c.decodeIfPresent(Int.self, forKey: .slowSeconds) ?? 60
        self.init(fastSeconds: f, mediumSeconds: m, slowSeconds: s)
    }
}

public struct NetworkConfig: Codable, Equatable, Sendable {
    public var include: [String]
    public var exclude: [String]
    public var tailscaleCIDR: String

    public static let `default` = NetworkConfig(
        include: ["en*"],
        exclude: ["lo0", "awdl0", "llw0", "gif*", "stf*", "anpi*", "ap*", "bridge*"],
        tailscaleCIDR: "100.64.0.0/10"
    )

    public init(include: [String], exclude: [String], tailscaleCIDR: String) {
        self.include = include
        self.exclude = exclude
        self.tailscaleCIDR = tailscaleCIDR
    }

    enum CodingKeys: String, CodingKey {
        case include, exclude, tailscaleCIDR
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        include = try c.decodeIfPresent([String].self, forKey: .include) ?? Self.default.include
        exclude = try c.decodeIfPresent([String].self, forKey: .exclude) ?? Self.default.exclude
        tailscaleCIDR = try c.decodeIfPresent(String.self, forKey: .tailscaleCIDR) ?? Self.default.tailscaleCIDR
    }
}

public struct AvoidWindowsConfig: Codable, Equatable, Sendable {
    public var serviceIDs: [String]
    public var ownerNames: [String]

    public static let `default` = AvoidWindowsConfig(
        serviceIDs: ["android-emulator", "tart-mac-v"],
        ownerNames: ["scrcpy"]
    )

    public init(serviceIDs: [String], ownerNames: [String]) {
        self.serviceIDs = serviceIDs
        self.ownerNames = ownerNames
    }

    enum CodingKeys: String, CodingKey {
        case serviceIDs, ownerNames
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serviceIDs = try c.decodeIfPresent([String].self, forKey: .serviceIDs) ?? Self.default.serviceIDs
        ownerNames = try c.decodeIfPresent([String].self, forKey: .ownerNames) ?? Self.default.ownerNames
    }
}

public struct MonitorConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var sampling: SamplingConfig
    public var network: NetworkConfig
    public var avoidWindows: AvoidWindowsConfig
    public var thresholds: Thresholds
    public var services: [ServiceRule]

    public static let `default` = MonitorConfig(
        version: 2,
        sampling: .default,
        network: .default,
        avoidWindows: .default,
        thresholds: .default,
        services: [
            ServiceRule(
                id: "tailscale",
                displayName: "Tailscale",
                shortLabel: "TS",
                enabled: true,
                expected: .always,
                verified: true,
                match: MatchSpec(anyOf: [
                    MatchClause(executablePathPrefix: "/Applications/Tailscale.app/Contents/MacOS/"),
                    MatchClause(executableNameRegex: "^io\\.tailscale\\.ipn\\.macsys\\.network-extension$")
                ]),
                checks: ServiceChecks(requireTailnetInterface: true, tcpProbes: [])
            ),
            ServiceRule(
                id: "android-emulator",
                displayName: "Android Emulator",
                shortLabel: "EMU",
                enabled: true,
                expected: .always,
                verified: true,
                launchdLabel: "com.peter.line-emulator",
                match: MatchSpec(anyOf: [
                    MatchClause(executablePathRegex: "/emulator/qemu/[^/]+/qemu-system-(aarch64|x86_64)$")
                ])
            ),
            ServiceRule(
                id: "tart-mac-v",
                displayName: "Tart Mac-V",
                shortLabel: "VM",
                enabled: true,
                expected: .always,
                verified: true,
                launchdLabel: "com.peter.tart-mac-v",
                match: MatchSpec(anyOf: [
                    MatchClause(executablePathRegex: "/tart\\.app/Contents/MacOS/tart$")
                ])
            ),
            ServiceRule(
                id: "livedub",
                displayName: "LiveDub",
                shortLabel: "LD",
                enabled: true,
                expected: .always,
                verified: true,
                launchdLabel: "com.peter.yt-live-translate",
                match: MatchSpec(anyOf: [
                    MatchClause(executablePathRegex: "/YTTranslateServer\\.app/Contents/MacOS/YTTranslateServer$"),
                    MatchClause(executableNameRegex: "^YTTranslateServer$"),
                    MatchClause(
                        executablePathRegex: "/(Python|python3(\\.[0-9]+)?)$",
                        argumentsContain: ["server.worker", "yt-live-translate"]
                    ),
                    MatchClause(executableNameRegex: "(?i)^livedub"),
                    MatchClause(
                        executablePathRegex: "/(Python|python3(\\.[0-9]+)?)$",
                        argumentsRegex: "(?i)livedub"
                    )
                ])
            ),
            ServiceRule(
                id: "line-aidiary",
                displayName: "LINE AI Diary",
                shortLabel: "AD",
                enabled: false,
                expected: .scheduled,
                verified: false,
                launchdLabel: "com.peter.line-aidiary",
                match: MatchSpec(anyOf: [
                    MatchClause(argumentsRegex: "(?i)line[-_]?aidiary")
                ])
            )
        ]
    )

    public init(
        version: Int = 2,
        sampling: SamplingConfig = .default,
        network: NetworkConfig = .default,
        avoidWindows: AvoidWindowsConfig = .default,
        thresholds: Thresholds = .default,
        services: [ServiceRule] = MonitorConfig.default.services
    ) {
        self.version = version
        self.sampling = sampling
        self.network = network
        self.avoidWindows = avoidWindows
        self.thresholds = thresholds
        self.services = services
    }

    enum CodingKeys: String, CodingKey {
        case version, sampling, network, avoidWindows, thresholds, services
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 2
        sampling = try c.decodeIfPresent(SamplingConfig.self, forKey: .sampling) ?? .default
        network = try c.decodeIfPresent(NetworkConfig.self, forKey: .network) ?? .default
        avoidWindows = try c.decodeIfPresent(AvoidWindowsConfig.self, forKey: .avoidWindows) ?? .default
        thresholds = try c.decodeIfPresent(Thresholds.self, forKey: .thresholds) ?? .default
        services = try c.decodeIfPresent([ServiceRule].self, forKey: .services) ?? Self.default.services
    }
}
