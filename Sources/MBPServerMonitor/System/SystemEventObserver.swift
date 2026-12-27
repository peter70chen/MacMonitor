import AppKit
import CoreGraphics
import MonitorCore

@MainActor
final class SystemEventObserver {
    private var workspaceTokens: [NSObjectProtocol] = []
    private var defaultTokens: [NSObjectProtocol] = []
    private var distributedTokens: [NSObjectProtocol] = []

    var onInputsChanged: ((ActivityInputs) -> Void)?
    var onScreenParametersChanged: (() -> Void)?
    var onTargetAppActivated: ((pid_t, String?) -> Void)?
    var onThermalStateChanged: (() -> Void)?
    var onAccessibilityDisplayChanged: (() -> Void)?

    private(set) var inputs: ActivityInputs

    init(backgroundAlertsEnabled: Bool) {
        let displayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        let screenLocked = Self.querySessionScreenLocked()
        let noDisplay = NSScreen.screens.isEmpty
        self.inputs = ActivityInputs(
            screensAsleep: displayAsleep,
            screenLocked: screenLocked,
            systemSleeping: false,
            sessionActive: true,
            noDisplay: noDisplay,
            panelOccluded: false,
            userPaused: false,
            statusMenuOpen: false,
            backgroundAlertsEnabled: backgroundAlertsEnabled
        )
    }

    func start(panel: NSWindow) {
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default
        let dnc = DistributedNotificationCenter.default()

        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.screensAsleep = true } }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.update {
                        $0.screensAsleep = false
                        $0.screenLocked = Self.querySessionScreenLocked()
                    }
                }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.systemSleeping = true } }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.update {
                        $0.systemSleeping = false
                        $0.screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
                        $0.screenLocked = Self.querySessionScreenLocked()
                    }
                }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.sessionActive = false } }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.update {
                        $0.sessionActive = true
                        $0.screenLocked = Self.querySessionScreenLocked()
                    }
                }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self, weak panel] _ in
                MainActor.assumeIsolated {
                    guard let panel else { return }
                    let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
                    self?.update { $0.panelOccluded = occluded }
                }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier ?? 0
                let name = app?.localizedName
                MainActor.assumeIsolated {
                    if pid > 0 {
                        self?.onTargetAppActivated?(pid, name)
                    }
                }
            }
        )
        workspaceTokens.append(
            ws.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onAccessibilityDisplayChanged?() }
            }
        )

        defaultTokens.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
                MainActor.assumeIsolated {
                    guard let panel else { return }
                    let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
                    self?.update { $0.panelOccluded = occluded }
                }
            }
        )
        defaultTokens.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onScreenParametersChanged?() }
            }
        )
        defaultTokens.append(
            nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onThermalStateChanged?() }
            }
        )

        distributedTokens.append(
            dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.screenLocked = true } }
            }
        )
        distributedTokens.append(
            dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.screenLocked = false } }
            }
        )
        distributedTokens.append(
            dnc.addObserver(forName: Notification.Name("com.apple.screensaver.didstart"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.screenLocked = true } }
            }
        )
        distributedTokens.append(
            dnc.addObserver(forName: Notification.Name("com.apple.screensaver.didstop"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update { $0.screenLocked = Self.querySessionScreenLocked() } }
            }
        )
    }

    func stop() {
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default
        let dnc = DistributedNotificationCenter.default()
        for t in workspaceTokens { ws.removeObserver(t) }
        for t in defaultTokens { nc.removeObserver(t) }
        for t in distributedTokens { dnc.removeObserver(t) }
        workspaceTokens.removeAll()
        defaultTokens.removeAll()
        distributedTokens.removeAll()
    }

    func update(_ mutate: (inout ActivityInputs) -> Void) {
        var next = inputs
        mutate(&next)
        guard next != inputs else { return }
        inputs = next
        onInputsChanged?(next)
    }

    private static func querySessionScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any],
              let locked = dict["CGSSessionScreenIsLocked"] as? Bool else {
            return false
        }
        return locked
    }
}
