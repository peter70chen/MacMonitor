import AppKit
import Darwin
import Foundation
import MonitorCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private let viewModel = MonitorViewModel()
    private let windowAvoidance = WindowAvoidance()

    private var configStore: ConfigStore!
    private var config: MonitorConfig = .default
    private var panel: MonitorPanel!
    private var effectView: BackgroundEffectView!
    private var hostingView: PanelHostingView<PanelRootView>!
    private var placement: PanelPlacement!
    private var systemEvents: SystemEventObserver!
    private var statusController: StatusItemController!
    private var samplingEngine: SamplingEngine!

    private var panelHiddenByUser = false
    private var panelHiddenByAvoidance = false
    private var latestAvoidPIDs: Set<pid_t> = []
    private var lastContentSize: CGSize = PlacementMath.compactSize

    private var screenChangeDebounce: DispatchWorkItem?
    private var avoidanceDebounce: DispatchWorkItem?
    private var peekResetWorkItem: DispatchWorkItem?
    private var editPosTimeoutWorkItem: DispatchWorkItem?
    private var logRotationTimer: DispatchSourceTimer?
    private var termSignalSource: DispatchSourceSignal?

    private static let logDirectory: String = {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return base.appendingPathComponent("Logs/MBPServerMonitor").path
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.lifecycle.info("MBPServerMonitor launching")

        installSIGTERMHandler()
        scheduleLogRotation()

        let bundledDefault = Bundle.main.url(forResource: "services.default", withExtension: "json")
        configStore = ConfigStore(configURL: ConfigStore.defaultConfigURL(), bundledDefaultURL: bundledDefault)
        configStore.ensureConfigFileExists()
        let loadResult = configStore.load()
        config = loadResult.config
        if let err = loadResult.errorDescription {
            Log.config.error("Failed to decode config.json, using defaults: \(err, privacy: .public)")
        }

        placement = PanelPlacement(preferences: preferences)
        viewModel.displayMode = placement.state.mode
        syncAccessibilityDisplayOptions()

        setupPanel()
        setupStatusItem()
        setupSystemEvents()
        setupSamplingEngine()

        applyWindowMode()
        relayoutPanel(runAvoidance: true)

        #if DEBUG
        if ProcessInfo.processInfo.environment["MBPMON_FAKE_METRICS"] == "worst" {
            viewModel.apply(snapshot: .worstCaseDebug)
        }
        #endif

        // Kick off sampling according to initial ActivityInputs
        samplingEngine.setActivityInputs(systemEvents.inputs)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        persistStateNow()
        systemEvents?.stop()
        return .terminateNow
    }

    private func persistStateNow() {
        placement?.persist()
        preferences.flush()
    }

    private func installSIGTERMHandler() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                Log.lifecycle.info("Received SIGTERM, persisting state and exiting 0")
                self?.persistStateNow()
                exit(0)
            }
        }
        source.activate()
        termSignalSource = source
    }

    private func scheduleLogRotation() {
        let dir = Self.logDirectory
        LogRotation.rotateStandardStreams(logDirectory: dir)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + .seconds(86_400), repeating: .seconds(86_400), leeway: .seconds(300))
        timer.setEventHandler {
            LogRotation.rotateStandardStreams(logDirectory: dir)
        }
        timer.activate()
        logRotationTimer = timer
    }

    private func setupPanel() {
        let initialSize = defaultSizeForMode(viewModel.displayMode)
        panel = MonitorPanel(contentRect: NSRect(origin: .zero, size: initialSize))
        effectView = BackgroundEffectView(frame: NSRect(origin: .zero, size: initialSize))
        effectView.autoresizingMask = [.width, .height]
        effectView.applyStyle(
            appearanceMode: preferences.appearanceMode,
            increaseContrast: viewModel.increaseContrast,
            reduceTransparency: viewModel.reduceTransparency
        )

        hostingView = PanelHostingView(rootView: PanelRootView(model: viewModel))
        hostingView.sizingOptions = []
        hostingView.frame = effectView.bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.isPositionLocked = preferences.positionLocked
        hostingView.onToggleMode = { [weak self] in
            self?.toggleCompactExpanded()
        }
        hostingView.onUserDragBegan = { [weak self] in
            self?.placement.markUserDragBegan()
        }
        hostingView.onUserDragEnded = { [weak self] finalFrame in
            guard let self else { return }
            if let resolved = self.placement.markUserDragEnded(frame: finalFrame),
               abs(resolved.origin.x - self.panel.frame.origin.x) > 0.5
                || abs(resolved.origin.y - self.panel.frame.origin.y) > 0.5 {
                self.placement.programmaticMove {
                    self.panel.setFrameOrigin(resolved.origin)
                }
            }
        }
        hostingView.onContextMenu = { [weak self] event, view in
            self?.statusController.popUpContextMenu(with: event, for: view)
        }

        viewModel.onToggleMode = { [weak self] in
            self?.toggleCompactExpanded()
        }
        viewModel.onTogglePause = { [weak self] in
            self?.toggleUserPaused()
        }
        viewModel.onContentSizeChanged = { [weak self] size in
            self?.applyContentSize(size)
        }
        viewModel.onInteractiveRegionsChanged = { [weak self] rects in
            self?.hostingView.interactiveRects = rects
        }

        effectView.addSubview(hostingView)
        panel.contentView = effectView
    }

    private func setupStatusItem() {
        statusController = StatusItemController()
        statusController.isPanelVisible = { [weak self] in
            guard let self else { return false }
            return !self.panelHiddenByUser && self.panel.isVisible
        }
        statusController.currentDisplayMode = { [weak self] in self?.viewModel.displayMode ?? .compact }
        statusController.currentWindowMode = { [weak self] in self?.preferences.windowMode ?? .desktop }
        statusController.currentAppearance = { [weak self] in self?.preferences.appearanceMode ?? .auto }
        statusController.isPositionLocked = { [weak self] in self?.preferences.positionLocked ?? false }
        statusController.isEditPositionMode = { [weak self] in self?.viewModel.isEditPositionMode ?? false }
        statusController.isUserPaused = { [weak self] in self?.systemEvents.inputs.userPaused ?? false }
        statusController.isBackgroundAlertsEnabled = { [weak self] in self?.preferences.backgroundAlerts ?? true }
        statusController.currentSnapshot = { [weak self] in self?.viewModel.snapshot ?? .placeholder }

        statusController.onMenuWillOpen = { [weak self] in
            guard let self else { return }
            self.systemEvents.update { $0.statusMenuOpen = true }
            self.samplingEngine.requestImmediateRefresh()
        }
        statusController.onMenuDidClose = { [weak self] in
            self?.systemEvents.update { $0.statusMenuOpen = false }
        }
        statusController.onTogglePanelVisibility = { [weak self] in self?.togglePanelVisibility() }
        statusController.onSelectDisplayMode = { [weak self] mode in self?.setDisplayMode(mode) }
        statusController.onSelectWindowMode = { [weak self] mode in self?.setWindowMode(mode) }
        statusController.onTemporaryPeek = { [weak self] in self?.triggerTemporaryPeek() }
        statusController.onToggleEditPosition = { [weak self] in self?.toggleEditPositionMode() }
        statusController.onToggleLockPosition = { [weak self] in self?.togglePositionLocked() }
        statusController.onResetPosition = { [weak self] in self?.resetPosition() }
        statusController.onSelectAppearance = { [weak self] mode in self?.setAppearanceMode(mode) }
        statusController.onTogglePause = { [weak self] in self?.toggleUserPaused() }
        statusController.onToggleBackgroundAlerts = { [weak self] in self?.toggleBackgroundAlerts() }
        statusController.onOpenConfig = { [weak self] in self?.openConfigFile() }
        statusController.onReloadConfig = { [weak self] in self?.reloadConfig() }
        statusController.onOpenLogs = { [weak self] in self?.openLogDirectory() }
        statusController.onQuit = { NSApp.terminate(nil) }

        statusController.setVisible(preferences.showStatusItem)
    }

    private func setupSystemEvents() {
        systemEvents = SystemEventObserver(backgroundAlertsEnabled: preferences.backgroundAlerts)
        systemEvents.onInputsChanged = { [weak self] inputs in
            self?.samplingEngine.setActivityInputs(inputs)
        }
        systemEvents.onScreenParametersChanged = { [weak self] in
            self?.scheduleScreenParametersRelayout()
        }
        systemEvents.onTargetAppActivated = { [weak self] pid, name in
            guard let self else { return }
            let isAvoidPID = self.latestAvoidPIDs.contains(pid)
            let isAvoidName = name.map { self.config.avoidWindows.ownerNames.contains($0) } ?? false
            if isAvoidPID || isAvoidName {
                self.scheduleAvoidanceCheck()
            }
        }
        systemEvents.onThermalStateChanged = { [weak self] in
            self?.samplingEngine.notifyThermalChanged()
        }
        systemEvents.onAccessibilityDisplayChanged = { [weak self] in
            self?.syncAccessibilityDisplayOptions()
        }
        systemEvents.start(panel: panel)
    }

    private func setupSamplingEngine() {
        samplingEngine = SamplingEngine(
            config: config,
            onDisplayUpdate: { [weak self] update in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        #if DEBUG
                        let forceWorst = ProcessInfo.processInfo.environment["MBPMON_FAKE_METRICS"] == "worst"
                        #else
                        let forceWorst = false
                        #endif
                        if !forceWorst {
                            self.viewModel.apply(snapshot: update.display)
                        }
                        let pidsChanged = update.avoidPIDs != self.latestAvoidPIDs
                        self.latestAvoidPIDs = update.avoidPIDs
                        if pidsChanged {
                            self.scheduleAvoidanceCheck()
                        }
                    }
                }
            },
            onAlertSeverityChange: { [weak self] severity in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.statusController.updateIcon(severity: severity)
                    }
                }
            },
            onModeTransition: { mode in
                Log.sampling.info("Activity mode -> \(String(describing: mode), privacy: .public)")
            }
        )
    }

    private func syncAccessibilityDisplayOptions() {
        let ws = NSWorkspace.shared
        viewModel.increaseContrast = ws.accessibilityDisplayShouldIncreaseContrast
        viewModel.reduceTransparency = ws.accessibilityDisplayShouldReduceTransparency
        effectView?.applyStyle(
            appearanceMode: preferences.appearanceMode,
            increaseContrast: viewModel.increaseContrast,
            reduceTransparency: viewModel.reduceTransparency
        )
    }

    private func defaultSizeForMode(_ mode: PanelDisplayMode) -> CGSize {
        switch mode {
        case .compact: return PlacementMath.compactSize
        case .expanded: return CGSize(width: PlacementMath.expandedWidth, height: 280)
        case .mini: return PlacementMath.miniSize
        }
    }

    private func toggleCompactExpanded() {
        let next: PanelDisplayMode = (viewModel.displayMode == .expanded) ? .compact : .expanded
        setDisplayMode(next)
    }

    private func setDisplayMode(_ mode: PanelDisplayMode) {
        guard viewModel.displayMode != mode else { return }
        viewModel.displayMode = mode
        placement.setMode(mode)
        if mode == .compact {
            applyContentSize(PlacementMath.compactSize)
        } else if mode == .mini {
            applyContentSize(PlacementMath.miniSize)
        }
    }

    private func applyContentSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        lastContentSize = size
        guard !placement.isUserDragging else { return }
        guard let screen = placement.currentScreen else { return }

        let anchorTopLeft = placement.userAnchorTopLeft(for: panel.frame)
        let targetFrame = PlacementMath.resizedFrame(
            anchorTopLeft: anchorTopLeft,
            targetSize: size,
            mode: viewModel.displayMode,
            in: screen.visibleFrame
        )
        guard targetFrame.size != panel.frame.size || targetFrame.origin != panel.frame.origin else { return }
        placement.programmaticMove {
            panel.setFrame(targetFrame, display: true, animate: false)
        }
        panel.invalidateShadow()
    }

    private func scheduleScreenParametersRelayout() {
        screenChangeDebounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.relayoutPanel(runAvoidance: true)
            }
        }
        screenChangeDebounce = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(500), execute: item)
    }

    private func scheduleAvoidanceCheck() {
        avoidanceDebounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.evaluateAvoidance()
            }
        }
        avoidanceDebounce = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1), execute: item)
    }

    private func relayoutPanel(runAvoidance: Bool) {
        if NSScreen.screens.isEmpty {
            Log.window.info("No displays available; hiding panel and entering dormant")
            panel.orderOut(nil)
            systemEvents.update { $0.noDisplay = true }
            return
        }

        if systemEvents.inputs.noDisplay {
            systemEvents.update { $0.noDisplay = false }
        }

        let avoidRects = runAvoidance ? currentAvoidRects() : []
        let size = currentPanelTargetSize()
        guard let resolved = placement.resolveFrame(size: size, avoidRects: avoidRects) else {
            panel.orderOut(nil)
            systemEvents.update { $0.noDisplay = true }
            return
        }

        placement.programmaticMove {
            panel.setFrame(resolved.frame, display: true, animate: false)
        }
        panel.invalidateShadow()

        updateFloatingAvoidanceVisibility(avoidRects: avoidRects)
        if !panelHiddenByUser && !panelHiddenByAvoidance && !panel.isVisible {
            panel.orderFrontRegardless()
        }
        updateOcclusionState()
    }

    private func evaluateAvoidance() {
        guard !NSScreen.screens.isEmpty else { return }
        guard !placement.isUserDragging else { return }
        let avoidRects = currentAvoidRects()
        if preferences.windowMode == .floatingClickThrough {
            updateFloatingAvoidanceVisibility(avoidRects: avoidRects)
            return
        }
        guard !placement.state.pinned else { return }
        if let resolved = placement.resolveFrame(size: currentPanelTargetSize(), avoidRects: avoidRects),
           resolved.frame != panel.frame {
            placement.programmaticMove {
                panel.setFrame(resolved.frame, display: true, animate: false)
            }
            panel.invalidateShadow()
        }
    }

    private func updateFloatingAvoidanceVisibility(avoidRects: [CGRect]) {
        guard preferences.windowMode == .floatingClickThrough && !viewModel.isEditPositionMode else {
            if panelHiddenByAvoidance {
                panelHiddenByAvoidance = false
                if !panelHiddenByUser && !NSScreen.screens.isEmpty {
                    panel.orderFrontRegardless()
                }
            }
            return
        }
        let overlaps = WindowAvoidanceMath.overlapsAny(panel.frame, against: avoidRects)
        if overlaps && !panelHiddenByAvoidance {
            panelHiddenByAvoidance = true
            panel.orderOut(nil)
        } else if !overlaps && panelHiddenByAvoidance {
            panelHiddenByAvoidance = false
            if !panelHiddenByUser && !NSScreen.screens.isEmpty {
                panel.orderFrontRegardless()
            }
        }
        updateOcclusionState()
    }

    private func currentAvoidRects() -> [CGRect] {
        guard let primaryH = placement.primaryScreenHeight() else { return [] }
        return windowAvoidance.targetWindowRects(
            targetPIDs: latestAvoidPIDs,
            ownerNames: Set(config.avoidWindows.ownerNames),
            primaryScreenHeight: primaryH
        )
    }

    private func currentPanelTargetSize() -> CGSize {
        switch viewModel.displayMode {
        case .compact: return PlacementMath.compactSize
        case .mini: return PlacementMath.miniSize
        case .expanded:
            return CGSize(
                width: PlacementMath.expandedWidth,
                height: max(PlacementMath.expandedMinHeight, lastContentSize.height)
            )
        }
    }

    private func updateOcclusionState() {
        let occluded = !panel.isVisible || !panel.occlusionState.contains(.visible)
        systemEvents.update { $0.panelOccluded = occluded }
    }

    private func togglePanelVisibility() {
        panelHiddenByUser.toggle()
        if panelHiddenByUser {
            panel.orderOut(nil)
        } else if !NSScreen.screens.isEmpty {
            panel.orderFrontRegardless()
        }
        updateOcclusionState()
    }

    private func setWindowMode(_ mode: WindowMode) {
        preferences.windowMode = mode
        viewModel.isEditPositionMode = false
        editPosTimeoutWorkItem?.cancel()
        applyWindowMode()
        evaluateAvoidance()
    }

    private func applyWindowMode() {
        switch preferences.windowMode {
        case .desktop:
            panel.applyDesktopLevel()
        case .floatingClickThrough:
            panel.applyFloatingClickThrough(allowEditing: viewModel.isEditPositionMode)
        }
    }

    private func triggerTemporaryPeek() {
        guard !NSScreen.screens.isEmpty else { return }
        peekResetWorkItem?.cancel()
        panel.applyFloatingClickThrough(allowEditing: false)
        panel.orderFrontRegardless()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.applyWindowMode()
                if self.panelHiddenByUser || self.panelHiddenByAvoidance {
                    self.panel.orderOut(nil)
                }
                self.updateOcclusionState()
            }
        }
        peekResetWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(5), execute: item)
    }

    private func toggleEditPositionMode() {
        guard preferences.windowMode == .floatingClickThrough else { return }
        viewModel.isEditPositionMode.toggle()
        editPosTimeoutWorkItem?.cancel()
        applyWindowMode()
        if viewModel.isEditPositionMode {
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.viewModel.isEditPositionMode = false
                    self.applyWindowMode()
                }
            }
            editPosTimeoutWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(10), execute: item)
        }
    }

    private func togglePositionLocked() {
        preferences.positionLocked.toggle()
        hostingView.isPositionLocked = preferences.positionLocked
    }

    private func resetPosition() {
        placement.resetPlacement()
        relayoutPanel(runAvoidance: true)
    }

    private func setAppearanceMode(_ mode: AppearanceMode) {
        preferences.appearanceMode = mode
        effectView.applyStyle(
            appearanceMode: mode,
            increaseContrast: viewModel.increaseContrast,
            reduceTransparency: viewModel.reduceTransparency
        )
    }

    private func toggleUserPaused() {
        let next = !systemEvents.inputs.userPaused
        systemEvents.update { $0.userPaused = next }
    }

    private func toggleBackgroundAlerts() {
        preferences.backgroundAlerts.toggle()
        systemEvents.update { $0.backgroundAlertsEnabled = preferences.backgroundAlerts }
    }

    private func openConfigFile() {
        configStore.ensureConfigFileExists()
        NSWorkspace.shared.open(configStore.configURL)
    }

    private func reloadConfig() {
        let res = configStore.load()
        config = res.config
        if let err = res.errorDescription {
            Log.config.error("Config reload error: \(err, privacy: .public)")
        } else {
            Log.config.info("Reloaded config.json")
        }
        samplingEngine.reloadConfig(config)
    }

    private func openLogDirectory() {
        let url = URL(fileURLWithPath: Self.logDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }
}
