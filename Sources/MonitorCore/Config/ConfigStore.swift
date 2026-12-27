import Foundation

public struct ConfigLoadResult: Equatable, Sendable {
    public var config: MonitorConfig
    public var usedFallback: Bool
    public var errorDescription: String?

    public init(config: MonitorConfig, usedFallback: Bool, errorDescription: String? = nil) {
        self.config = config
        self.usedFallback = usedFallback
        self.errorDescription = errorDescription
    }
}

public final class ConfigStore: Sendable {
    public let configURL: URL
    public let bundledDefaultURL: URL?

    public init(configURL: URL, bundledDefaultURL: URL? = nil) {
        self.configURL = configURL
        self.bundledDefaultURL = bundledDefaultURL
    }

    public static func defaultConfigURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support
            .appendingPathComponent("MBPServerMonitor", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public func ensureConfigFileExists() {
        let fm = FileManager.default
        if fm.fileExists(atPath: configURL.path) {
            return
        }
        let dir = configURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        if let bundled = bundledDefaultURL, fm.fileExists(atPath: bundled.path) {
            try? fm.copyItem(at: bundled, to: configURL)
            return
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(MonitorConfig.default) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    public func load() -> ConfigLoadResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configURL.path) else {
            return ConfigLoadResult(config: .default, usedFallback: true, errorDescription: nil)
        }
        do {
            let data = try Data(contentsOf: configURL)
            let decoded = try JSONDecoder().decode(MonitorConfig.self, from: data)
            return ConfigLoadResult(config: decoded, usedFallback: false, errorDescription: nil)
        } catch {
            // Never overwrite a corrupted user config file.
            return ConfigLoadResult(
                config: .default,
                usedFallback: true,
                errorDescription: error.localizedDescription
            )
        }
    }
}
