import Foundation

public enum ActivityMode: Equatable, Sendable {
    case active
    case background
    case dormant
}

public struct ActivityInputs: Equatable, Sendable {
    public var screensAsleep: Bool
    public var screenLocked: Bool
    public var systemSleeping: Bool
    public var sessionActive: Bool
    public var noDisplay: Bool
    public var panelOccluded: Bool
    public var userPaused: Bool
    public var statusMenuOpen: Bool
    public var backgroundAlertsEnabled: Bool

    public init(
        screensAsleep: Bool = false,
        screenLocked: Bool = false,
        systemSleeping: Bool = false,
        sessionActive: Bool = true,
        noDisplay: Bool = false,
        panelOccluded: Bool = false,
        userPaused: Bool = false,
        statusMenuOpen: Bool = false,
        backgroundAlertsEnabled: Bool = true
    ) {
        self.screensAsleep = screensAsleep
        self.screenLocked = screenLocked
        self.systemSleeping = systemSleeping
        self.sessionActive = sessionActive
        self.noDisplay = noDisplay
        self.panelOccluded = panelOccluded
        self.userPaused = userPaused
        self.statusMenuOpen = statusMenuOpen
        self.backgroundAlertsEnabled = backgroundAlertsEnabled
    }

    public var mode: ActivityMode {
        if screensAsleep || screenLocked || systemSleeping || !sessionActive || noDisplay || userPaused {
            return .dormant
        }
        if panelOccluded && !statusMenuOpen {
            return backgroundAlertsEnabled ? .background : .dormant
        }
        return .active
    }
}
