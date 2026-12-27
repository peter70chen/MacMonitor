import MonitorCore
import SwiftUI

struct CompactView: View {
    let model: MonitorViewModel

    private var snap: DisplaySnapshot { model.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Top row (30 pt): 4 metric cells (58 pt each) + 6 pt gaps + 20 pt chevron = 276 pt inner width
            HStack(alignment: .top, spacing: 6) {
                compactMetricCell(
                    label: "CPU",
                    value: snap.cpuCompact,
                    fraction: snap.cpuFraction,
                    severity: snap.cpuSeverity,
                    accessibility: "CPU 使用率 \(snap.cpuCompact)，\(snap.cpuSeverity.accessibilityDescription)"
                )
                compactMetricCell(
                    label: "GPU",
                    value: snap.gpuCompact,
                    fraction: snap.gpuFraction,
                    severity: snap.gpuSeverity,
                    accessibility: "GPU 使用率 \(snap.gpuCompact)，\(snap.gpuSeverity.accessibilityDescription)"
                )
                compactMetricCell(
                    label: "RAM",
                    value: snap.memCompact,
                    fraction: snap.memFraction,
                    severity: snap.memSeverity,
                    accessibility: "記憶體已用 \(snap.memCompact)，\(snap.memSeverity.accessibilityDescription)"
                )
                compactMetricCell(
                    label: "SSD",
                    value: snap.diskCompact,
                    fraction: snap.diskFraction,
                    severity: snap.diskSeverity,
                    accessibility: "磁碟可用 \(snap.diskCompact)，\(snap.diskSeverity.accessibilityDescription)"
                )

                Button {
                    model.onToggleMode?()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .interactiveRegion()
                .accessibilityLabel("展開")
            }
            .frame(height: 30)

            // Bottom row (16 pt): network rates (72 pt) + spacer (>= 8) + up to 5 service badges
            HStack(alignment: .center, spacing: 0) {
                HStack(spacing: 3) {
                    Text("↓\(snap.netCompactDown)")
                        .foregroundStyle(snap.isPaused ? .secondary : Palette.networkDown)
                    Text("↑\(snap.netCompactUp)")
                        .foregroundStyle(snap.isPaused ? .secondary : Palette.networkUp)
                }
                .font(.system(size: 10.0, weight: .regular, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 72, alignment: .leading)
                .accessibilityLabel("網路下行 \(snap.netExpandedDown)，\(snap.netExpandedDetail)")

                Spacer(minLength: 8)

                serviceBadgesRow
            }
            .frame(height: 16)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: PlacementMath.compactSize.width, height: PlacementMath.compactSize.height)
    }

    @ViewBuilder
    private func compactMetricCell(
        label: String,
        value: String,
        fraction: Double,
        severity: Severity,
        accessibility: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.3)
                    .foregroundStyle(.secondary)
                if severity == .critical && !snap.isPaused {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 7.5))
                        .foregroundStyle(Palette.resourceColor(for: .critical, increaseContrast: model.increaseContrast))
                }
            }
            Text(value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Palette.valueTextColor(for: severity, isPaused: snap.isPaused, increaseContrast: model.increaseContrast))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            UsageBar(
                fraction: fraction,
                severity: severity,
                increaseContrast: model.increaseContrast,
                width: 54,
                height: 3
            )
        }
        .frame(width: 58, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility)
    }

    @ViewBuilder
    private var serviceBadgesRow: some View {
        let all = snap.services
        let visible = all.count > 5 ? Array(all.prefix(4)) : all
        let overflow = all.count > 5 ? (all.count - 4) : 0

        HStack(spacing: 7) {
            ForEach(visible) { svc in
                HStack(spacing: 3) {
                    ServiceDot(status: svc.status, increaseContrast: model.increaseContrast, size: 6)
                    Text(svc.shortLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(svc.status == .stopped ? Palette.serviceDotColor(for: .stopped) : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: 24, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(svc.displayName)：\(svc.status.displayText)")
            }
            if overflow > 0 {
                Text("+\(overflow)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
