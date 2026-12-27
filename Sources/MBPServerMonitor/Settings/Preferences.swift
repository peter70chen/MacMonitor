import Foundation
import MonitorCore

enum WindowMode: String, Codable, Sendable {
    case desktop
    case floatingClickThrough
}

enum AppearanceMode: String, Codable, Sendable {
    case auto
    case darkHUD
}

@MainActor
final class Preferences {
    private let defaults: UserDefaults

    private enum Keys {
        static let placement = "placement.v2"
        static let windowMode = "windowMode"
        static let appearance = "appearance"
        static let showStatusItem = "showStatusItem"
        static let backgroundAlerts = "backgroundAlerts"
        static let positionLocked = "positionLocked"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var placementState: PlacementState {
        get {
            guard let data = defaults.data(forKey: Keys.placement),
                  let decoded = try? JSONDecoder().decode(PlacementState.self, from: data) else {
                return PlacementState()
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Keys.placement)
            }
        }
    }

    var windowMode: WindowMode {
        get {
            guard let raw = defaults.string(forKey: Keys.windowMode),
                  let val = WindowMode(rawValue: raw) else {
                return .desktop
            }
            return val
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.windowMode) }
    }

    var appearanceMode: AppearanceMode {
        get {
            guard let raw = defaults.string(forKey: Keys.appearance),
                  let val = AppearanceMode(rawValue: raw) else {
                return .auto
            }
            return val
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.appearance) }
    }

    var showStatusItem: Bool {
        get { defaults.object(forKey: Keys.showStatusItem) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.showStatusItem) }
    }

    var backgroundAlerts: Bool {
        get { defaults.object(forKey: Keys.backgroundAlerts) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Keys.backgroundAlerts) }
    }

    var positionLocked: Bool {
        get { defaults.bool(forKey: Keys.positionLocked) }
        set { defaults.set(newValue, forKey: Keys.positionLocked) }
    }

    func flush() {
        defaults.synchronize()
    }
}
