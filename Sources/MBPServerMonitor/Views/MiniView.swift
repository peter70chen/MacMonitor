import MonitorCore
import SwiftUI

struct MiniView: View {
    let model: MonitorViewModel

    private var snap: DisplaySnapshot { model.snapshot }

    var body: some View {
        HStack(spacing: 6) {
            miniMetric("C", snap.cpuCompact, snap.cpuSeverity)
            miniMetric("G", snap.gpuCompact, snap.gpuSeverity)
            miniMetric("M", "\(Int((snap.memFraction * 100).rounded()))%", snap.memSeverity)

            Spacer(minLength: 2)

            HStack(spacing: 3) {
                ForEach(snap.services.prefix(4)) { svc in
                    ServiceDot(status: svc.status, increaseContrast: model.increaseContrast, size: 5)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(width: PlacementMath.miniSize.width, height: PlacementMath.miniSize.height)
    }

    @ViewBuilder
    private func miniMetric(_ label: String, _ value: String, _ severity: Severity) -> some View {
        HStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(Palette.valueTextColor(for: severity, isPaused: snap.isPaused, increaseContrast: model.increaseContrast))
                .lineLimit(1)
        }
    }
}
