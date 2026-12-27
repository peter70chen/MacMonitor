import AppKit
import MonitorCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var currentAlertSeverity: Severity = .normal

    private let summaryItem = NSMenuItem(title: "採樣中…", action: nil, keyEquivalent: "")
    private let servicesSummaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let invalidRulesItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    var isPanelVisible: () -> Bool = { true }
    var currentDisplayMode: () -> PanelDisplayMode = { .compact }
    var currentWindowMode: () -> WindowMode = { .desktop }
    var currentAppearance: () -> AppearanceMode = { .auto }
    var isPositionLocked: () -> Bool = { false }
    var isEditPositionMode: () -> Bool = { false }
    var isUserPaused: () -> Bool = { false }
    var isBackgroundAlertsEnabled: () -> Bool = { true }
    var currentSnapshot: () -> DisplaySnapshot = { .placeholder }

    var onMenuWillOpen: (() -> Void)?
    var onMenuDidClose: (() -> Void)?
    var onTogglePanelVisibility: (() -> Void)?
    var onSelectDisplayMode: ((PanelDisplayMode) -> Void)?
    var onSelectWindowMode: ((WindowMode) -> Void)?
    var onTemporaryPeek: (() -> Void)?
    var onToggleEditPosition: (() -> Void)?
    var onToggleLockPosition: (() -> Void)?
    var onResetPosition: (() -> Void)?
    var onSelectAppearance: ((AppearanceMode) -> Void)?
    var onTogglePause: (() -> Void)?
    var onToggleBackgroundAlerts: (() -> Void)?
    var onOpenConfig: (() -> Void)?
    var onReloadConfig: (() -> Void)?
    var onOpenLogs: (() -> Void)?
    var onQuit: (() -> Void)?

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.menu = menu
                statusItem = item
                updateIcon(severity: currentAlertSeverity)
            }
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        }
    }

    func updateIcon(severity: Severity) {
        currentAlertSeverity = severity
        guard let button = statusItem?.button else { return }
        let symbolName = "gauge.with.dots.needle.33percent"
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MBP Server Monitor")
        if severity == .critical {
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let colored = base?.withSymbolConfiguration(config)
            colored?.isTemplate = false
            button.image = colored
        } else {
            base?.isTemplate = true
            button.image = base
        }
    }

    func popUpContextMenu(with event: NSEvent, for view: NSView) {
        rebuildMenu()
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    func menuWillOpen(_ menu: NSMenu) {
        onMenuWillOpen?()
        rebuildMenu()
    }

    func menuDidClose(_ menu: NSMenu) {
        onMenuDidClose?()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let snap = currentSnapshot()

        summaryItem.title = "CPU \(snap.cpuCompact) · GPU \(snap.gpuCompact) · RAM \(snap.memCompact) · SSD \(snap.diskCompact)"
        summaryItem.isEnabled = false
        menu.addItem(summaryItem)

        let svcLine = snap.services.map { "\($0.shortLabel):\($0.status.displayText)" }.joined(separator: "  ")
        if !svcLine.isEmpty {
            servicesSummaryItem.title = svcLine
            servicesSummaryItem.isEnabled = false
            menu.addItem(servicesSummaryItem)
        }

        if snap.invalidRuleCount > 0 {
            invalidRulesItem.title = "規則錯誤：\(snap.invalidRuleCount) 條規則已停用"
            invalidRulesItem.isEnabled = false
            menu.addItem(invalidRulesItem)
        }

        menu.addItem(.separator())

        let toggleVis = NSMenuItem(
            title: isPanelVisible() ? "隱藏面板" : "顯示面板",
            action: #selector(actTogglePanelVisibility),
            keyEquivalent: ""
        )
        toggleVis.target = self
        menu.addItem(toggleVis)

        let peekItem = NSMenuItem(title: "暫時置頂 5 秒", action: #selector(actTemporaryPeek), keyEquivalent: "")
        peekItem.target = self
        menu.addItem(peekItem)

        menu.addItem(.separator())

        let mode = currentDisplayMode()
        menu.addItem(makeRadioItem("精簡模式", selected: mode == .compact, action: #selector(actModeCompact)))
        menu.addItem(makeRadioItem("展開模式", selected: mode == .expanded, action: #selector(actModeExpanded)))
        menu.addItem(makeRadioItem("迷你模式", selected: mode == .mini, action: #selector(actModeMini)))

        menu.addItem(.separator())

        let winMode = currentWindowMode()
        menu.addItem(makeRadioItem("桌面層（建議，永不遮窗）", selected: winMode == .desktop, action: #selector(actWinDesktop)))
        menu.addItem(makeRadioItem("浮動穿透模式", selected: winMode == .floatingClickThrough, action: #selector(actWinFloating)))

        if winMode == .floatingClickThrough {
            let editPos = makeCheckItem("編輯位置（10 秒後恢復穿透）", checked: isEditPositionMode(), action: #selector(actToggleEditPosition))
            menu.addItem(editPos)
        }

        menu.addItem(.separator())

        let appearance = currentAppearance()
        menu.addItem(makeRadioItem("外觀：自動毛玻璃", selected: appearance == .auto, action: #selector(actAppearanceAuto)))
        menu.addItem(makeRadioItem("外觀：深色 HUD", selected: appearance == .darkHUD, action: #selector(actAppearanceDark)))

        menu.addItem(.separator())

        menu.addItem(makeCheckItem("鎖定位置", checked: isPositionLocked(), action: #selector(actToggleLockPosition)))
        let resetPos = NSMenuItem(title: "重設位置", action: #selector(actResetPosition), keyEquivalent: "")
        resetPos.target = self
        menu.addItem(resetPos)

        menu.addItem(makeCheckItem("暫停採樣", checked: isUserPaused(), action: #selector(actTogglePause)))
        menu.addItem(makeCheckItem("遮擋時背景服務警示", checked: isBackgroundAlertsEnabled(), action: #selector(actToggleBackgroundAlerts)))

        menu.addItem(.separator())

        let openCfg = NSMenuItem(title: "開啟設定檔…", action: #selector(actOpenConfig), keyEquivalent: "")
        openCfg.target = self
        menu.addItem(openCfg)

        let reloadCfg = NSMenuItem(title: "重新載入設定", action: #selector(actReloadConfig), keyEquivalent: "")
        reloadCfg.target = self
        menu.addItem(reloadCfg)

        let openLogs = NSMenuItem(title: "顯示日誌目錄", action: #selector(actOpenLogs), keyEquivalent: "")
        openLogs.target = self
        menu.addItem(openLogs)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "結束 MBP Server Monitor", action: #selector(actQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private func makeRadioItem(_ title: String, selected: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = selected ? .on : .off
        return item
    }

    private func makeCheckItem(_ title: String, checked: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        return item
    }

    @objc private func actTogglePanelVisibility() { onTogglePanelVisibility?() }
    @objc private func actTemporaryPeek() { onTemporaryPeek?() }
    @objc private func actModeCompact() { onSelectDisplayMode?(.compact) }
    @objc private func actModeExpanded() { onSelectDisplayMode?(.expanded) }
    @objc private func actModeMini() { onSelectDisplayMode?(.mini) }
    @objc private func actWinDesktop() { onSelectWindowMode?(.desktop) }
    @objc private func actWinFloating() { onSelectWindowMode?(.floatingClickThrough) }
    @objc private func actToggleEditPosition() { onToggleEditPosition?() }
    @objc private func actAppearanceAuto() { onSelectAppearance?(.auto) }
    @objc private func actAppearanceDark() { onSelectAppearance?(.darkHUD) }
    @objc private func actToggleLockPosition() { onToggleLockPosition?() }
    @objc private func actResetPosition() { onResetPosition?() }
    @objc private func actTogglePause() { onTogglePause?() }
    @objc private func actToggleBackgroundAlerts() { onToggleBackgroundAlerts?() }
    @objc private func actOpenConfig() { onOpenConfig?() }
    @objc private func actReloadConfig() { onReloadConfig?() }
    @objc private func actOpenLogs() { onOpenLogs?() }
    @objc private func actQuit() { onQuit?() }
}
