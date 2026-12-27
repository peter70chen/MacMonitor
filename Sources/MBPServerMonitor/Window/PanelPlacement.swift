import AppKit
import ColorSync
import CoreGraphics
import MonitorCore

@MainActor
final class LiveScreenProvider: ScreenProviding {
    func allScreens() -> [ScreenDescriptor] {
        NSScreen.screens.map { Self.descriptor(for: $0) }
    }

    static func descriptor(for screen: NSScreen) -> ScreenDescriptor {
        let key: String
        let isBuiltin: Bool

        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            let displayID = CGDirectDisplayID(num.uint32Value)
            var uuidString: String?
            if let unmanaged = CGDisplayCreateUUIDFromDisplayID(displayID) {
                let uuid = unmanaged.takeRetainedValue()
                if let cfStr = CFUUIDCreateString(kCFAllocatorDefault, uuid) {
                    uuidString = cfStr as String
                }
            }
            let vendor = CGDisplayVendorNumber(displayID)
            let model = CGDisplayModelNumber(displayID)
            let serial = CGDisplaySerialNumber(displayID)
            isBuiltin = CGDisplayIsBuiltin(displayID) != 0
            key = DisplayKey.make(
                uuidString: uuidString,
                vendorNumber: vendor,
                modelNumber: model,
                serialNumber: serial,
                isBuiltin: isBuiltin,
                localizedName: screen.localizedName,
                pixelWidth: Int(screen.frame.width),
                pixelHeight: Int(screen.frame.height)
            )
        } else {
            isBuiltin = false
            key = DisplayKey.make(
                uuidString: nil,
                vendorNumber: 0,
                modelNumber: 0,
                serialNumber: 0,
                isBuiltin: false,
                localizedName: screen.localizedName,
                pixelWidth: Int(screen.frame.width),
                pixelHeight: Int(screen.frame.height)
            )
        }

        return ScreenDescriptor(
            key: key,
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            isBuiltin: isBuiltin
        )
    }
}

@MainActor
final class PanelPlacement {
    private let preferences: Preferences
    private let screenProvider: ScreenProviding
    private(set) var state: PlacementState
    private(set) var currentScreen: ScreenDescriptor?
    private var programmaticMoveDepth = 0
    private var userDragInProgress = false

    var isProgrammaticMove: Bool { programmaticMoveDepth > 0 }
    var isUserDragging: Bool { userDragInProgress }

    init(preferences: Preferences, screenProvider: ScreenProviding = LiveScreenProvider()) {
        self.preferences = preferences
        self.screenProvider = screenProvider
        self.state = preferences.placementState
    }

    func programmaticMove(_ body: () -> Void) {
        programmaticMoveDepth += 1
        defer { programmaticMoveDepth -= 1 }
        body()
    }

    func setMode(_ mode: PanelDisplayMode) {
        state.mode = mode
        persist()
    }

    func markUserDragBegan() {
        userDragInProgress = true
    }

    @discardableResult
    func markUserDragEnded(frame: CGRect) -> CGRect? {
        commitDraggedFrame(frame)
    }

    private func commitDraggedFrame(_ frame: CGRect) -> CGRect? {
        userDragInProgress = false
        let screens = screenProvider.allScreens()
        guard !screens.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let intersecting = screens
            .map { screen -> (ScreenDescriptor, CGFloat) in
                let inter = screen.frame.intersection(frame)
                let area = inter.isNull ? 0 : inter.width * inter.height
                return (screen, area)
            }
            .filter { $0.1 > 0 }
            .max { $0.1 < $1.1 }?
            .0
        let target = screens.first { $0.frame.contains(center) }
            ?? intersecting
            ?? PlacementMath.selectScreen(from: screens, state: state)
            ?? screens[0]

        currentScreen = target
        let anchor = PlacementMath.anchorFromFrame(frame, in: target.visibleFrame)
        state.anchors[target.key] = anchor
        state.lastDisplayKey = target.key
        state.pinned = true
        persist()
        return PlacementMath.frameFromAnchor(anchor, size: frame.size, in: target.visibleFrame)
    }

    func resetPlacement() {
        state.pinned = false
        state.anchors.removeAll()
        state.lastDisplayKey = nil
        persist()
    }

    /// Resolves screen and frame for the current mode and optional avoidance rects.
    /// Returns `nil` when no display is attached (headless / transient display switch).
    func resolveFrame(
        size: CGSize,
        avoidRects: [CGRect] = []
    ) -> (screen: ScreenDescriptor, frame: CGRect)? {
        let screens = screenProvider.allScreens()
        guard let screen = PlacementMath.selectScreen(from: screens, state: state) else {
            currentScreen = nil
            return nil
        }
        currentScreen = screen

        if state.pinned, let anchor = state.anchors[screen.key] {
            let f = PlacementMath.frameFromAnchor(anchor, size: size, in: screen.visibleFrame)
            return (screen, f)
        }

        if !avoidRects.isEmpty {
            let best = WindowAvoidanceMath.bestCornerFrame(
                size: size,
                in: screen.visibleFrame,
                avoidRects: avoidRects
            )
            return (screen, best.frame)
        }

        let def = PlacementMath.defaultFrame(size: size, in: screen.visibleFrame)
        return (screen, def)
    }

    func userAnchorTopLeft(for panelFrame: CGRect) -> CGPoint {
        if let screen = currentScreen, state.pinned, let anchor = state.anchors[screen.key] {
            return CGPoint(
                x: screen.visibleFrame.minX + anchor.dx,
                y: screen.visibleFrame.maxY - anchor.dy
            )
        }
        return CGPoint(x: panelFrame.minX, y: panelFrame.maxY)
    }

    func primaryScreenHeight() -> CGFloat? {
        let screens = screenProvider.allScreens()
        assert(screens.first == nil || screens.first?.frame.origin == .zero)
        return PlacementMath.primaryScreenHeight(from: screens)
    }

    func persist() {
        preferences.placementState = state
        preferences.flush()
    }
}
