import CoreGraphics
import Foundation

public enum PanelDisplayMode: String, Codable, Equatable, Sendable {
    case compact
    case expanded
    case mini
}

public enum PanelCorner: String, Codable, Equatable, Sendable, CaseIterable {
    case bottomLeft
    case topLeft
    case bottomRight
    case topRight
}

public struct StoredAnchor: Codable, Equatable, Sendable {
    /// Offset of the panel's top-left corner from the display's `visibleFrame` top-left corner.
    public var dx: CGFloat
    public var dy: CGFloat

    public init(dx: CGFloat, dy: CGFloat) {
        self.dx = dx
        self.dy = dy
    }
}

public struct PlacementState: Codable, Equatable, Sendable {
    public var anchors: [String: StoredAnchor]
    public var lastDisplayKey: String?
    public var pinned: Bool
    public var mode: PanelDisplayMode

    public init(
        anchors: [String: StoredAnchor] = [:],
        lastDisplayKey: String? = nil,
        pinned: Bool = false,
        mode: PanelDisplayMode = .compact
    ) {
        self.anchors = anchors
        self.lastDisplayKey = lastDisplayKey
        self.pinned = pinned
        self.mode = mode
    }
}

public struct ScreenDescriptor: Equatable, Sendable {
    public var key: String
    public var frame: CGRect
    public var visibleFrame: CGRect
    public var isBuiltin: Bool

    public init(key: String, frame: CGRect, visibleFrame: CGRect, isBuiltin: Bool) {
        self.key = key
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.isBuiltin = isBuiltin
    }
}

@MainActor
public protocol ScreenProviding: AnyObject {
    func allScreens() -> [ScreenDescriptor]
}

public enum PlacementMath {
    public static let compactSize = CGSize(width: 296, height: 68)
    public static let expandedWidth: CGFloat = 328
    public static let expandedMinHeight: CGFloat = 120
    public static let miniSize = CGSize(width: 168, height: 24)
    public static let defaultInset: CGFloat = 16
    public static let clampMargin: CGFloat = 8
    public static let edgeSnapThreshold: CGFloat = 12

    /// Primary screen is defined as the display whose `frame.origin == .zero` (falls back to `screens.first`).
    public static func primaryScreen(from screens: [ScreenDescriptor]) -> ScreenDescriptor? {
        screens.first { $0.frame.origin == .zero } ?? screens.first
    }

    public static func primaryScreenHeight(from screens: [ScreenDescriptor]) -> CGFloat? {
        primaryScreen(from: screens)?.frame.height
    }

    /// Selects target display: lastDisplayKey -> first screen with a stored anchor -> builtin -> first screen.
    public static func selectScreen(
        from screens: [ScreenDescriptor],
        state: PlacementState
    ) -> ScreenDescriptor? {
        guard !screens.isEmpty else { return nil }
        if let lastKey = state.lastDisplayKey,
           let match = screens.first(where: { $0.key == lastKey }) {
            return match
        }
        if let anchored = screens.first(where: { state.anchors[$0.key] != nil }) {
            return anchored
        }
        if let builtin = screens.first(where: { $0.isBuiltin }) {
            return builtin
        }
        return screens.first
    }

    /// Default bottom-left corner frame with 16 pt inset inside `visibleFrame`.
    public static func defaultFrame(size: CGSize, in visibleFrame: CGRect, inset: CGFloat = defaultInset) -> CGRect {
        let f = CGRect(
            x: visibleFrame.minX + inset,
            y: visibleFrame.minY + inset,
            width: size.width,
            height: size.height
        )
        return clamp(f, into: visibleFrame, margin: clampMargin)
    }

    /// Computes frame for a specific corner with `inset`.
    public static func frameForCorner(
        _ corner: PanelCorner,
        size: CGSize,
        in visibleFrame: CGRect,
        inset: CGFloat = defaultInset
    ) -> CGRect {
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .bottomLeft:
            x = visibleFrame.minX + inset
            y = visibleFrame.minY + inset
        case .topLeft:
            x = visibleFrame.minX + inset
            y = visibleFrame.maxY - inset - size.height
        case .bottomRight:
            x = visibleFrame.maxX - inset - size.width
            y = visibleFrame.minY + inset
        case .topRight:
            x = visibleFrame.maxX - inset - size.width
            y = visibleFrame.maxY - inset - size.height
        }
        return clamp(CGRect(x: x, y: y, width: size.width, height: size.height), into: visibleFrame, margin: clampMargin)
    }

    /// Converts a panel frame to a top-left relative `StoredAnchor` within `visibleFrame`, applying magnetic edge snap.
    public static func anchorFromFrame(
        _ frame: CGRect,
        in visibleFrame: CGRect,
        snapThreshold: CGFloat = edgeSnapThreshold,
        snapMargin: CGFloat = clampMargin
    ) -> StoredAnchor {
        var x = frame.minX
        var topY = frame.maxY

        if abs(x - visibleFrame.minX) < snapThreshold {
            x = visibleFrame.minX + snapMargin
        } else if abs(visibleFrame.maxX - (x + frame.width)) < snapThreshold {
            x = visibleFrame.maxX - snapMargin - frame.width
        }

        if abs(visibleFrame.maxY - topY) < snapThreshold {
            topY = visibleFrame.maxY - snapMargin
        } else if abs((topY - frame.height) - visibleFrame.minY) < snapThreshold {
            topY = visibleFrame.minY + snapMargin + frame.height
        }

        let dx = x - visibleFrame.minX
        let dy = visibleFrame.maxY - topY
        return StoredAnchor(dx: dx, dy: dy)
    }

    /// Converts a `StoredAnchor` and target size into a Cocoa screen frame, anchored at top-left and clamped into `visibleFrame`.
    public static func frameFromAnchor(
        _ anchor: StoredAnchor,
        size: CGSize,
        in visibleFrame: CGRect,
        margin: CGFloat = clampMargin
    ) -> CGRect {
        let topLeftX = visibleFrame.minX + anchor.dx
        let topLeftY = visibleFrame.maxY - anchor.dy
        let raw = CGRect(
            x: topLeftX,
            y: topLeftY - size.height,
            width: size.width,
            height: size.height
        )
        return clamp(raw, into: visibleFrame, margin: margin)
    }

    /// Clamps a frame inside `visibleFrame` with `margin` without mutating any stored anchor.
    public static func clamp(_ rect: CGRect, into visibleFrame: CGRect, margin: CGFloat = clampMargin) -> CGRect {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - margin - rect.width)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - margin - rect.height)
        let x = min(max(rect.origin.x, minX), maxX)
        let y = min(max(rect.origin.y, minY), maxY)
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }

    /// Resizes a frame while keeping its top-left anchor fixed (clamped into `visibleFrame`).
    public static func resizedFrame(
        anchorTopLeft: CGPoint,
        targetSize: CGSize,
        mode: PanelDisplayMode,
        in visibleFrame: CGRect,
        margin: CGFloat = clampMargin
    ) -> CGRect {
        let minH: CGFloat
        switch mode {
        case .compact: minH = compactSize.height
        case .expanded: minH = expandedMinHeight
        case .mini: minH = miniSize.height
        }
        let maxH = max(minH, visibleFrame.height - 16)
        let clampedH = ceil(min(max(targetSize.height, minH), maxH))
        let clampedW = ceil(targetSize.width)
        let raw = CGRect(
            x: anchorTopLeft.x,
            y: anchorTopLeft.y - clampedH,
            width: clampedW,
            height: clampedH
        )
        return clamp(raw, into: visibleFrame, margin: margin)
    }

    // MARK: - CG <-> Cocoa Coordinate Conversions (using primary screen height where origin == .zero)

    public static func cgRectToCocoa(_ cgRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cgRect.origin.x,
            y: primaryScreenHeight - (cgRect.origin.y + cgRect.height),
            width: cgRect.width,
            height: cgRect.height
        )
    }

    public static func cocoaRectToCG(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - (cocoaRect.origin.y + cocoaRect.height),
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    public static func flipY(_ y: CGFloat, primaryScreenHeight: CGFloat) -> CGFloat {
        primaryScreenHeight - y
    }
}
