import MonitorCore
import SwiftUI

struct ExpandedView: View {
    let model: MonitorViewModel

    private var snap: DisplaySnapshot { model.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerSection

            Divider()

            metricRow(
                title: "CPU",
                value: snap.cpuExpanded,
                severity: snap.cpuSeverity,
                detail: snap.cpuDetail,
                sparkline: snap.cpuHistory,
                sparkColor: Palette.resourceColor(for: snap.cpuSeverity, increaseContrast: model.increaseContrast)
            )

            metricRow(
                title: "GPU",
                value: snap.gpuExpanded,
                severity: snap.gpuSeverity,
                detail: snap.gpuDetail,
                sparkline: snap.gpuHistory,
                sparkColor: Palette.resourceColor(for: snap.gpuSeverity, increaseContrast: model.increaseContrast)
            )

            VStack(alignment: .leading, spacing: 2) {
                metricRow(
                    title: "記憶體",
                    value: snap.memExpanded,
                    severity: snap.memSeverity,
                    detail: snap.memDetail,
                    sparkline: snap.memHistory,
                    sparkColor: Palette.resourceColor(for: snap.memSeverity, increaseContrast: model.increaseContrast)
                )
                HStack(spacing: 0) {
                    Color.clear.frame(width: 60, height: 1)
                    Text(snap.memSubDetail)
                        .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 244, alignment: .leading)
                }
                .frame(height: 14)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 0) {
                    Text("磁碟")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .leading)
                    Text(snap.diskExpanded)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.valueTextColor(for: snap.diskSeverity, isPaused: snap.isPaused, increaseContrast: model.increaseContrast))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    UsageBar(
                        fraction: snap.diskFraction,
                        severity: snap.diskSeverity,
                        increaseContrast: model.increaseContrast,
                        width: 96,
                        height: 4
                    )
                }
                .frame(height: 18)

                HStack(spacing: 0) {
                    Color.clear.frame(width: 60, height: 1)
                    Text(snap.diskDetail)
                        .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 244, alignment: .leading)
                }
                .frame(height: 14)
            }

            metricRow(
                title: "網路",
                value: snap.netExpandedDown,
                severity: .normal,
                detail: snap.netExpandedDetail,
                sparkline: snap.netDownHistory,
                sparkColor: Palette.networkDown
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 0) {
                    Text("Tailscale")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .leading)
                    HStack(spacing: 5) {
                        ServiceDot(
                            status: snap.tailscaleConnected ? .running : .idle,
                            increaseContrast: model.increaseContrast,
                            size: 6
                        )
                        Text(snap.tailscaleStatusText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    Spacer(minLength: 8)
                }
                .frame(height: 18)

                HStack(spacing: 0) {
                    Color.clear.frame(width: 60, height: 1)
                    Text(snap.tailscaleDetail)
                        .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 244, alignment: .leading)
                }
                .frame(height: 14)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 0) {
                    Text("系統")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .leading)
                    Text(snap.loadExpanded)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.valueTextColor(for: snap.loadSeverity, isPaused: snap.isPaused, increaseContrast: model.increaseContrast))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                }
                .frame(height: 18)

                HStack(spacing: 0) {
                    Color.clear.frame(width: 60, height: 1)
                    Text(snap.systemDetail)
                        .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 244, alignment: .leading)
                }
                .frame(height: 14)
            }

            Divider()

            servicesSection
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: PlacementMath.expandedWidth)
    }

    @ViewBuilder
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 6) {
                Text(snap.headerTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Button {
                    model.onTogglePause?()
                } label: {
                    Image(systemName: snap.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .interactiveRegion()
                .accessibilityLabel(snap.isPaused ? "恢復採樣" : "暫停採樣")

                Button {
                    model.onToggleMode?()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .interactiveRegion()
                .accessibilityLabel("收合")
            }
            .frame(height: 18)

            Text(snap.headerSubtitle)
                .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 14, alignment: .leading)
        }
    }

    @ViewBuilder
    private func metricRow(
        title: String,
        value: String,
        severity: Severity,
        detail: String,
        sparkline: [Double]?,
        sparkColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 0) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .leading)

                HStack(spacing: 4) {
                    Text(value)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.valueTextColor(for: severity, isPaused: snap.isPaused, increaseContrast: model.increaseContrast))
                        .lineLimit(1)
                    if severity == .critical && !snap.isPaused {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.resourceColor(for: .critical, increaseContrast: model.increaseContrast))
                    }
                }
                .frame(minWidth: 84, alignment: .leading)

                Spacer(minLength: 8)

                if let sparkline {
                    Sparkline(values: sparkline, color: sparkColor, width: 96, height: 16)
                }
            }
            .frame(height: 18)

            HStack(spacing: 0) {
                Color.clear.frame(width: 60, height: 1)
                Text(detail)
                    .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 244, alignment: .leading)
            }
            .frame(height: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value)，\(detail)，\(severity.accessibilityDescription)")
    }

    @ViewBuilder
    private var servicesSection: some View {
        if snap.services.count > 12 {
            ScrollView {
                servicesList
            }
            .frame(maxHeight: 12 * 22)
        } else {
            servicesList
        }
    }

    @ViewBuilder
    private var servicesList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(snap.services) { svc in
                HStack(alignment: .center, spacing: 4) {
                    ServiceDot(status: svc.status, increaseContrast: model.increaseContrast, size: 7)
                        .frame(width: 14, alignment: .center)

                    Text(svc.displayName)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    Text(svc.detailText)
                        .font(.system(size: 10.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(svc.status == .stopped ? Palette.serviceDotColor(for: .stopped) : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 110, alignment: .trailing)
                }
                .frame(height: 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(svc.displayName)：\(svc.status.displayText)，\(svc.detailText)")
            }
        }
    }
}
