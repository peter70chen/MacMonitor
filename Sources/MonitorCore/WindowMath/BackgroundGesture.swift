import CoreGraphics
import Foundation

public enum BackgroundGesture {
    public static let dragThreshold: CGFloat = 3.0
    public static let defaultInteractiveHitSlop: CGFloat = 2.0

    public enum Action: Equatable, Sendable {
        case passThrough
        case toggleMode
        case trackForDrag
        case ignore
    }

    public static func classify(inInteractiveRegion: Bool, clickCount: Int) -> Action {
        if inInteractiveRegion {
            return .passThrough
        }
        switch clickCount {
        case 1:
            return .trackForDrag
        case 2:
            return .toggleMode
        default:
            return .ignore
        }
    }

    public static func exceedsThreshold(_ start: CGPoint, _ current: CGPoint) -> Bool {
        hypot(current.x - start.x, current.y - start.y) >= dragThreshold
    }

    /// Converts a point in an `NSView`'s local coordinate space into SwiftUI top-left coordinates.
    public static func swiftUIPoint(
        fromLocal local: CGPoint,
        boundsHeight: CGFloat,
        isFlipped: Bool
    ) -> CGPoint {
        CGPoint(x: local.x, y: isFlipped ? local.y : boundsHeight - local.y)
    }

    /// Returns `true` when `swiftUIPoint` falls within any non-empty interactive rect (expanded by `hitSlop`).
    public static func isInInteractiveRegion(
        _ swiftUIPoint: CGPoint,
        rects: [CGRect],
        hitSlop: CGFloat = defaultInteractiveHitSlop
    ) -> Bool {
        rects.contains { rect in
            guard !rect.isNull, !rect.isEmpty else { return false }
            return rect.insetBy(dx: -hitSlop, dy: -hitSlop).contains(swiftUIPoint)
        }
    }

    /// Returns `true` when `PanelHostingView.hitTest` should return `self` directly so internal
    /// SwiftUI child views cannot intercept `mouseDown` or reject `acceptsFirstMouse` on inactive panels.
    public static func shouldInterceptHitTest(
        localPoint: CGPoint,
        bounds: CGRect,
        isFlipped: Bool,
        interactiveRects: [CGRect],
        isScrollEvent: Bool = false,
        hitSlop: CGFloat = defaultInteractiveHitSlop
    ) -> Bool {
        guard bounds.contains(localPoint) else { return false }
        guard !isScrollEvent else { return false }
        let point = swiftUIPoint(fromLocal: localPoint, boundsHeight: bounds.height, isFlipped: isFlipped)
        return !isInInteractiveRegion(point, rects: interactiveRects, hitSlop: hitSlop)
    }

    /// Computes the next window origin in Cocoa screen coordinates for a manual drag.
    public static func draggedOrigin(
        startOrigin: CGPoint,
        startMouse: CGPoint,
        currentMouse: CGPoint
    ) -> CGPoint {
        CGPoint(
            x: startOrigin.x + (currentMouse.x - startMouse.x),
            y: startOrigin.y + (currentMouse.y - startMouse.y)
        )
    }
}
