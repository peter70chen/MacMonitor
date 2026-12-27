import MonitorCore
import SwiftUI

struct Sparkline: View {
    let values: [Double]
    let color: Color
    let width: CGFloat
    let height: CGFloat

    init(values: [Double], color: Color, width: CGFloat = 96, height: CGFloat = 16) {
        self.values = values
        self.color = color
        self.width = width
        self.height = height
    }

    var body: some View {
        GeometryReader { _ in
            Path { path in
                guard values.count >= 2 else { return }
                let count = values.count
                let stepX = width / CGFloat(max(1, count - 1))
                for idx in 0..<count {
                    let v = min(1.0, max(0.0, values[idx]))
                    let x = CGFloat(idx) * stepX
                    let y = height - CGFloat(v) * (height - 2) - 1
                    if idx == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
        }
        .frame(width: width, height: height)
    }
}
