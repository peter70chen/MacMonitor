import Foundation
import MonitorCore
import Observation

@MainActor
@Observable
final class MonitorViewModel {
    var snapshot: DisplaySnapshot = .placeholder
    var displayMode: PanelDisplayMode = .compact
    var increaseContrast: Bool = false
    var reduceTransparency: Bool = false
    var isEditPositionMode: Bool = false

    @ObservationIgnored var onToggleMode: (@MainActor () -> Void)?
    @ObservationIgnored var onTogglePause: (@MainActor () -> Void)?
    @ObservationIgnored var onContentSizeChanged: (@MainActor (CGSize) -> Void)?
    @ObservationIgnored var onInteractiveRegionsChanged: (@MainActor ([CGRect]) -> Void)?

    func apply(snapshot newSnapshot: DisplaySnapshot) {
        guard newSnapshot != snapshot else { return }
        snapshot = newSnapshot
    }
}
