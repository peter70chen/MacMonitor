import CoreGraphics
import Testing
@testable import MonitorCore

@Suite("BackgroundGesture, DisplayKey, PlacementMath, and WindowAvoidanceMath Tests")
struct PlacementAndGestureTests {
    @Test("BackgroundGesture classifies all (inInteractiveRegion, clickCount) combinations and drag threshold")
    func gestureClassification() {
        #expect(BackgroundGesture.classify(inInteractiveRegion: true, clickCount: 1) == .passThrough)
        #expect(BackgroundGesture.classify(inInteractiveRegion: true, clickCount: 2) == .passThrough)
        #expect(BackgroundGesture.classify(inInteractiveRegion: true, clickCount: 3) == .passThrough)

        #expect(BackgroundGesture.classify(inInteractiveRegion: false, clickCount: 1) == .trackForDrag)
        #expect(BackgroundGesture.classify(inInteractiveRegion: false, clickCount: 2) == .toggleMode)
        #expect(BackgroundGesture.classify(inInteractiveRegion: false, clickCount: 3) == .ignore)

        #expect(!BackgroundGesture.exceedsThreshold(.zero, CGPoint(x: 2.9, y: 0)))
        #expect(BackgroundGesture.exceedsThreshold(.zero, CGPoint(x: 3.0, y: 0)))
    }

    @Test("BackgroundGesture coordinate conversion, interactive region hit-testing, and manual drag origin")
    func coordinateConversionHitTestAndDragOrigin() {
        let compactBounds = CGRect(origin: .zero, size: PlacementMath.compactSize)
        // Compact chevron button occupies top-right (266, 8, 20, 20) in SwiftUI top-left coordinates.
        let chevronRect = CGRect(x: 266, y: 8, width: 20, height: 20)
        let interactive = [chevronRect, .zero, .null]

        // Flipped hosting view (macOS NSHostingView): top-left origin already matches SwiftUI.
        let flippedChevronCenter = BackgroundGesture.swiftUIPoint(
            fromLocal: CGPoint(x: 276, y: 18),
            boundsHeight: compactBounds.height,
            isFlipped: true
        )
        #expect(flippedChevronCenter == CGPoint(x: 276, y: 18))
        #expect(BackgroundGesture.isInInteractiveRegion(flippedChevronCenter, rects: interactive))

        // Unflipped view fallback: y = 50 from bottom of 68 pt view -> y = 18 from top.
        let unflippedChevronCenter = BackgroundGesture.swiftUIPoint(
            fromLocal: CGPoint(x: 276, y: 50),
            boundsHeight: compactBounds.height,
            isFlipped: false
        )
        #expect(unflippedChevronCenter == CGPoint(x: 276, y: 18))
        #expect(BackgroundGesture.isInInteractiveRegion(unflippedChevronCenter, rects: interactive))

        // Hit slop (2 pt) around button passes through; non-button areas in compact panel intercept hitTest for drag.
        #expect(!BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: 264.5, y: 18),
            bounds: compactBounds,
            isFlipped: true,
            interactiveRects: interactive
        ))
        #expect(BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: 40, y: 20),
            bounds: compactBounds,
            isFlipped: true,
            interactiveRects: interactive
        ))
        #expect(BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: 150, y: 56),
            bounds: compactBounds,
            isFlipped: true,
            interactiveRects: interactive
        ))

        // Mini mode has no interactive buttons -> any point inside bounds intercepts for drag.
        let miniBounds = CGRect(origin: .zero, size: PlacementMath.miniSize)
        #expect(BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: 84, y: 12),
            bounds: miniBounds,
            isFlipped: true,
            interactiveRects: []
        ))

        // Scroll events and out-of-bounds points do not intercept hitTest.
        #expect(!BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: 40, y: 20),
            bounds: compactBounds,
            isFlipped: true,
            interactiveRects: interactive,
            isScrollEvent: true
        ))
        #expect(!BackgroundGesture.shouldInterceptHitTest(
            localPoint: CGPoint(x: -5, y: 20),
            bounds: compactBounds,
            isFlipped: true,
            interactiveRects: interactive
        ))

        // Manual drag origin preserves exact mouse delta including negative multi-display coordinates.
        let next = BackgroundGesture.draggedOrigin(
            startOrigin: CGPoint(x: 16, y: 86),
            startMouse: CGPoint(x: 120, y: 110),
            currentMouse: CGPoint(x: -280, y: 310)
        )
        #expect(next == CGPoint(x: -384, y: 286))
    }

    @Test("DisplayKey fallback hierarchy: uuid -> attr -> name")
    func displayKeyFallback() {
        let k1 = DisplayKey.make(uuidString: "ABC-123", vendorNumber: 1, modelNumber: 2, serialNumber: 3, isBuiltin: true, localizedName: "LCD", pixelWidth: 1728, pixelHeight: 1117)
        #expect(k1 == "uuid:ABC-123")

        let k2 = DisplayKey.make(uuidString: nil, vendorNumber: 1552, modelNumber: 4100, serialNumber: 0, isBuiltin: true, localizedName: "LCD", pixelWidth: 1728, pixelHeight: 1117)
        #expect(k2 == "attr:1552-4100-0-b")

        let k3 = DisplayKey.make(uuidString: nil, vendorNumber: 0, modelNumber: 0, serialNumber: 0, isBuiltin: false, localizedName: "Virtual", pixelWidth: 1920, pixelHeight: 1080)
        #expect(k3 == "name:Virtual@1920x1080")
    }

    @Test("Primary screen selection, headless empty list, and CG<->Cocoa multi-display negative coordinates")
    func screensAndCoordinates() throws {
        // Empty screens (headless)
        #expect(PlacementMath.selectScreen(from: [], state: PlacementState()) == nil)

        let secondaryLeft = ScreenDescriptor(
            key: "uuid:EXT",
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055),
            isBuiltin: false
        )
        let primary = ScreenDescriptor(
            key: "uuid:BUILTIN",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 70, width: 1728, height: 1009),
            isBuiltin: true
        )

        let chosenPrimary = try #require(PlacementMath.primaryScreen(from: [secondaryLeft, primary]))
        #expect(chosenPrimary.key == "uuid:BUILTIN")

        // Missing lastDisplayKey falls back cleanly
        let state = PlacementState(anchors: [:], lastDisplayKey: "uuid:REMOVED", pinned: true, mode: .compact)
        let fallback = try #require(PlacementMath.selectScreen(from: [secondaryLeft, primary], state: state))
        #expect(fallback.key == "uuid:BUILTIN")

        // CG <-> Cocoa round-trip with negative X and negative Y (display above/left of primary)
        let cocoaRect = CGRect(x: -400, y: 1200, width: 300, height: 200)
        let cg = PlacementMath.cocoaRectToCG(cocoaRect, primaryScreenHeight: primary.frame.height)
        let roundTrip = PlacementMath.cgRectToCocoa(cg, primaryScreenHeight: primary.frame.height)
        #expect(roundTrip == cocoaRect)
    }

    @Test("Anchor clamping on expand near bottom edge does not overwrite stored anchor; collapses back to anchor")
    func frameAnchorClampAndRestore() {
        let visible = CGRect(x: 0, y: 40, width: 1728, height: 1040)
        // Panel positioned near bottom-left edge
        let compactAtBottom = CGRect(x: 16, y: 48, width: 296, height: 68)
        let storedAnchor = PlacementMath.anchorFromFrame(compactAtBottom, in: visible)

        let topLeft = CGPoint(x: visible.minX + storedAnchor.dx, y: visible.maxY - storedAnchor.dy)
        let expanded = PlacementMath.resizedFrame(
            anchorTopLeft: topLeft,
            targetSize: CGSize(width: 328, height: 340),
            mode: .expanded,
            in: visible
        )
        #expect(visible.contains(expanded))

        let collapsed = PlacementMath.resizedFrame(
            anchorTopLeft: topLeft,
            targetSize: PlacementMath.compactSize,
            mode: .compact,
            in: visible
        )
        #expect(collapsed.origin.x == topLeft.x)
        #expect(abs(collapsed.maxY - topLeft.y) < 0.001)
    }

    @Test("WindowAvoidance picks unobstructed corner when bottom-left is covered by emulator")
    func windowAvoidanceCornerSelection() {
        let visible = CGRect(x: 0, y: 40, width: 1728, height: 1040)
        let emulatorAtBottomLeft = CGRect(x: 0, y: 40, width: 500, height: 600)
        let best = WindowAvoidanceMath.bestCornerFrame(
            size: PlacementMath.compactSize,
            in: visible,
            avoidRects: [emulatorAtBottomLeft]
        )
        #expect(best.corner == .topLeft)
        #expect(best.overlapArea == 0)
    }
}
