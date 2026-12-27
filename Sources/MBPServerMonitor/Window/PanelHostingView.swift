import AppKit
import MonitorCore
import SwiftUI

/// Unified mouse-event dispatcher resolving background drag vs double-click collapse/expand
/// without conflicting with SwiftUI buttons.
@MainActor
final class PanelHostingView<Content: View>: NSHostingView<Content> {
    var interactiveRects: [CGRect] = []
    var isPositionLocked: Bool = false
    var onToggleMode: () -> Void = {}
    var onUserDragBegan: () -> Void = {}
    var onUserDragEnded: ((CGRect) -> Void)?
    var onContextMenu: ((NSEvent, NSView) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let isScroll = NSApp.currentEvent?.type == .scrollWheel
        if BackgroundGesture.shouldInterceptHitTest(
            localPoint: local,
            bounds: bounds,
            isFlipped: isFlipped,
            interactiveRects: interactiveRects,
            isScrollEvent: isScroll
        ) {
            return self
        }
        return super.hitTest(point) ?? self
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let swiftUIPoint = BackgroundGesture.swiftUIPoint(
            fromLocal: local,
            boundsHeight: bounds.height,
            isFlipped: isFlipped
        )
        let inRegion = BackgroundGesture.isInInteractiveRegion(swiftUIPoint, rects: interactiveRects)

        switch BackgroundGesture.classify(inInteractiveRegion: inRegion, clickCount: event.clickCount) {
        case .passThrough:
            super.mouseDown(with: event)
        case .toggleMode:
            onToggleMode()
        case .ignore:
            break
        case .trackForDrag:
            guard !isPositionLocked, let window else { return }
            let startMouse = NSEvent.mouseLocation
            let startOrigin = window.frame.origin
            var didBeginDrag = false

            window.trackEvents(
                matching: [.leftMouseDragged, .leftMouseUp],
                timeout: NSEvent.foreverDuration,
                mode: .eventTracking
            ) { trackedEvent, stop in
                guard let trackedEvent else {
                    stop.pointee = true
                    return
                }
                switch trackedEvent.type {
                case .leftMouseDragged:
                    let currentMouse = NSEvent.mouseLocation
                    if !didBeginDrag {
                        guard BackgroundGesture.exceedsThreshold(startMouse, currentMouse) else {
                            return
                        }
                        didBeginDrag = true
                        self.onUserDragBegan()
                    }
                    let nextOrigin = BackgroundGesture.draggedOrigin(
                        startOrigin: startOrigin,
                        startMouse: startMouse,
                        currentMouse: currentMouse
                    )
                    window.setFrameOrigin(nextOrigin)
                case .leftMouseUp:
                    stop.pointee = true
                default:
                    stop.pointee = true
                }
            }

            if didBeginDrag {
                onUserDragEnded?(window.frame)
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let onContextMenu {
            onContextMenu(event, self)
        } else {
            super.rightMouseDown(with: event)
        }
    }
}
