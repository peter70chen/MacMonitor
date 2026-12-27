import CoreGraphics
import Foundation

public enum WindowAvoidanceMath {
    /// Evaluates the four corners of `visibleFrame` in tie-break priority order:
    /// bottomLeft -> topLeft -> bottomRight -> topRight.
    /// Picks the corner whose candidate frame has the smallest total overlap area with `avoidRects`.
    public static func bestCornerFrame(
        size: CGSize,
        in visibleFrame: CGRect,
        avoidRects: [CGRect],
        inset: CGFloat = PlacementMath.defaultInset
    ) -> (corner: PanelCorner, frame: CGRect, overlapArea: CGFloat) {
        let order: [PanelCorner] = [.bottomLeft, .topLeft, .bottomRight, .topRight]
        var bestCorner: PanelCorner = .bottomLeft
        var bestFrame = PlacementMath.frameForCorner(.bottomLeft, size: size, in: visibleFrame, inset: inset)
        var bestArea = totalOverlapArea(of: bestFrame, against: avoidRects)

        for corner in order.dropFirst() {
            let candidate = PlacementMath.frameForCorner(corner, size: size, in: visibleFrame, inset: inset)
            let area = totalOverlapArea(of: candidate, against: avoidRects)
            if area < bestArea {
                bestCorner = corner
                bestFrame = candidate
                bestArea = area
            }
        }
        return (bestCorner, bestFrame, bestArea)
    }

    public static func totalOverlapArea(of frame: CGRect, against rects: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        for r in rects {
            let inter = frame.intersection(r)
            if !inter.isNull && !inter.isEmpty {
                total += inter.width * inter.height
            }
        }
        return total
    }

    public static func overlapsAny(_ frame: CGRect, against rects: [CGRect]) -> Bool {
        totalOverlapArea(of: frame, against: rects) > 0
    }
}
