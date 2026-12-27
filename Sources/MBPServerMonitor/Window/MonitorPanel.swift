import AppKit
import CoreGraphics

@MainActor
final class MonitorPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = false
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        worksWhenModal = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        // Disabled so PanelHostingView handles drag vs double-click cleanly without conflicts.
        isMovableByWindowBackground = false
        isMovable = true
        applyDesktopLevel()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func applyDesktopLevel() {
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        ignoresMouseEvents = false
    }

    func applyFloatingClickThrough(allowEditing: Bool = false) {
        level = .floating
        ignoresMouseEvents = !allowEditing
    }
}
