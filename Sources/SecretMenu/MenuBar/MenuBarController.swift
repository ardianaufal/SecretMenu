import AppKit
import Combine
import Foundation

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings: SettingsStore
    private let onOpenSettings: () -> Void
    private let onOpenOnboarding: () -> Void

    private let toggleItem: NSStatusItem
    private let separatorItem: NSStatusItem
    private var monitor: HoverAndAutoHideMonitor!
    private var cancellables = Set<AnyCancellable>()
    private var screenParamsObserver: NSObjectProtocol?

    private let legacyCollapsedSeparatorLength: CGFloat = 10_000
    private let expandedSeparatorLength: CGFloat = 18

    /// On macOS 27+, requesting a status item wider than the remaining menu bar space
    /// causes macOS to eject only the separator instead of pushing icons off-screen.
    /// We binary-search and cache the maximum laid-out length for the current display.
    private var calibratedCollapsedLength: CGFloat?
    private var calibrationTask: Task<Void, Never>?

    private(set) var isExpanded: Bool = true
    private(set) var isPinned: Bool = false

    private var isMacOS27OrLater: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    private lazy var contextMenu: NSMenu = {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }()

    init(
        settings: SettingsStore,
        onOpenSettings: @escaping () -> Void,
        onOpenOnboarding: @escaping () -> Void
    ) {
        self.settings = settings
        self.onOpenSettings = onOpenSettings
        self.onOpenOnboarding = onOpenOnboarding

        // Create toggleItem first, then separatorItem.
        // macOS places newly created status items to the left of existing ones,
        // so separatorItem starts naturally to the left of toggleItem.
        self.toggleItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.toggleItem.autosaveName = "SecretMenu.ToggleItem"

        self.separatorItem = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
        self.separatorItem.autosaveName = "SecretMenu.SeparatorItem"

        super.init()

        configureItems()
        configureMonitor()
        observeSettings()
        observeDisplayChanges()

        // Apply initial visibility state after the status bar finishes initial layout.
        if settings.hideOnLaunch && settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.collapse()
            }
        } else {
            expand(notifyMonitor: false)
        }
    }

    func shutdown() {
        calibrationTask?.cancel()
        calibrationTask = nil
        monitor.stop()
        if let observer = screenParamsObserver {
            NotificationCenter.default.removeObserver(observer)
            screenParamsObserver = nil
        }
        // Restore separator length before terminating so layout stays clean.
        separatorItem.length = expandedSeparatorLength
    }

    // MARK: - Public Controls

    func expand(notifyMonitor: Bool = true) {
        calibrationTask?.cancel()
        calibrationTask = nil

        isExpanded = true
        separatorItem.length = expandedSeparatorLength
        updateSeparatorAppearance()
        updateToggleAppearance()

        if notifyMonitor {
            monitor.notifyExpanded()
        }
    }

    func collapse() {
        guard isSeparatorPositionedCorrectly() else {
            // Avoid hiding our own toggle button if the user accidentally dragged
            // the separator to the right of the toggle icon.
            isExpanded = true
            separatorItem.length = expandedSeparatorLength
            updateSeparatorAppearance()
            updateToggleAppearance(orderWarning: true)
            return
        }

        calibrationTask?.cancel()
        calibrationTask = nil

        isExpanded = false
        isPinned = false
        updateSeparatorAppearance()
        updateToggleAppearance()
        monitor.notifyCollapsed()

        if isMacOS27OrLater {
            collapseWithAdaptiveLength()
        } else {
            separatorItem.length = legacyCollapsedSeparatorLength
            verifyCollapseOrFallbackToCalibration()
        }
    }

    func toggle() {
        if isExpanded {
            collapse()
        } else {
            expand()
        }
    }

    func setPinned(_ pinned: Bool) {
        isPinned = pinned
        if pinned && !isExpanded {
            expand(notifyMonitor: false)
        }
        updateToggleAppearance()
        monitor.refreshAutoHideState()
    }

    // MARK: - Adaptive Collapse (macOS 27+ Support)

    private func collapseWithAdaptiveLength() {
        if let cached = calibratedCollapsedLength {
            separatorItem.length = cached
            // Verify the cached length wasn't ejected (e.g. if app menus grew wider).
            calibrationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self, !Task.isCancelled, !self.isExpanded else { return }
                if !self.isSeparatorPinnedNextToToggle() {
                    self.calibratedCollapsedLength = nil
                    await self.calibrateCollapsedLength()
                }
            }
        } else {
            calibrationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.calibrateCollapsedLength()
            }
        }
    }

    /// Safety net for older macOS versions or betas: if 10,000pt gets ejected,
    /// fall back automatically to binary-search calibration.
    private func verifyCollapseOrFallbackToCalibration() {
        calibrationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self, !Task.isCancelled, !self.isExpanded else { return }
            if !self.isSeparatorPinnedNextToToggle() {
                await self.calibrateCollapsedLength()
            }
        }
    }

    private func calibrateCollapsedLength() async {
        guard let toggleFrame = toggleItem.button?.window?.frame else {
            separatorItem.length = 400
            return
        }

        let screen = toggleItem.button?.window?.screen ?? NSScreen.main
        let screenMinX = screen?.frame.minX ?? 0
        let availableLeftOfToggle = max(200, toggleFrame.minX - screenMinX)

        var low: CGFloat = expandedSeparatorLength
        var high: CGFloat = availableLeftOfToggle
        var best: CGFloat = expandedSeparatorLength

        // 9 iterations narrows a 2000pt span to < 4pt precision in ~300ms.
        for _ in 0..<9 {
            if Task.isCancelled || isExpanded { return }

            let mid = floor((low + high) / 2)
            separatorItem.length = mid

            try? await Task.sleep(nanoseconds: 35_000_000)
            if Task.isCancelled || isExpanded { return }

            if isSeparatorPinnedNextToToggle() {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        guard !Task.isCancelled, !isExpanded else { return }

        // Leave a small safety margin so minor clock/menu width fluctuations
        // don't push the separator over the ejection threshold.
        let safeLength = max(expandedSeparatorLength + 20, best - 8)
        calibratedCollapsedLength = safeLength
        separatorItem.length = safeLength
    }

    /// On macOS 27, a laid-out separator grows leftward while its right edge stays
    /// anchored next to the toggle button. An ejected separator jumps far away.
    private func isSeparatorPinnedNextToToggle() -> Bool {
        guard let toggleWindow = toggleItem.button?.window,
              let sepWindow = separatorItem.button?.window else {
            return false
        }

        if !sepWindow.isVisible {
            return false
        }

        let toggleFrame = toggleWindow.frame
        let sepFrame = sepWindow.frame
        let gap = toggleFrame.minX - sepFrame.maxX

        return gap >= -12 && gap <= 48
    }

    // MARK: - Setup

    private func configureItems() {
        if let button = toggleItem.button {
            button.target = self
            button.action = #selector(handleToggleButtonAction(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        updateToggleAppearance()
        updateSeparatorAppearance()
    }

    private func configureMonitor() {
        monitor = HoverAndAutoHideMonitor(
            settings: settings,
            isExpandedProvider: { [weak self] in
                self?.isExpanded ?? false
            },
            isPinnedProvider: { [weak self] in
                self?.isPinned ?? false
            },
            toggleButtonFrameProvider: { [weak self] in
                self?.toggleItem.button?.window?.frame
            },
            onRevealRequested: { [weak self] in
                self?.expand()
            },
            onHideRequested: { [weak self] in
                self?.collapse()
            }
        )
        monitor.start()
    }

    private func observeSettings() {
        settings.$toggleIconStyle
            .sink { [weak self] _ in
                self?.updateToggleAppearance()
            }
            .store(in: &cancellables)

        settings.$showSeparatorLine
            .sink { [weak self] _ in
                self?.updateSeparatorAppearance()
            }
            .store(in: &cancellables)

        settings.$autoHideEnabled
            .sink { [weak self] _ in
                self?.monitor.refreshAutoHideState()
            }
            .store(in: &cancellables)

        settings.$autoHideDelay
            .sink { [weak self] _ in
                self?.monitor.refreshAutoHideState()
            }
            .store(in: &cancellables)
    }

    private func observeDisplayChanges() {
        screenParamsObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.calibratedCollapsedLength = nil
                if !self.isExpanded {
                    self.collapse()
                }
            }
        }
    }

    // MARK: - Button Actions & Context Menu

    @objc private func handleToggleButtonAction(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggle()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            showContextMenu()
            return
        }

        if event.modifierFlags.contains(.shift) {
            setPinned(!isPinned)
            return
        }

        toggle()
    }

    private func showContextMenu() {
        contextMenu.removeAllItems()

        let toggleTitle = isExpanded ? "Hide Icons" : "Show Icons"
        let toggleMenuItem = NSMenuItem(
            title: toggleTitle,
            action: #selector(menuToggleIcons),
            keyEquivalent: ""
        )
        toggleMenuItem.target = self
        contextMenu.addItem(toggleMenuItem)

        let pinMenuItem = NSMenuItem(
            title: "Keep Expanded (Pin)",
            action: #selector(menuTogglePin),
            keyEquivalent: ""
        )
        pinMenuItem.target = self
        pinMenuItem.state = isPinned ? .on : .off
        contextMenu.addItem(pinMenuItem)

        let recalibrateItem = NSMenuItem(
            title: "Recalibrate Hide Width",
            action: #selector(menuRecalibrate),
            keyEquivalent: ""
        )
        recalibrateItem.target = self
        contextMenu.addItem(recalibrateItem)

        contextMenu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        contextMenu.addItem(settingsItem)

        let guideItem = NSMenuItem(
            title: "How to Organize Icons…",
            action: #selector(menuOpenOnboarding),
            keyEquivalent: ""
        )
        guideItem.target = self
        contextMenu.addItem(guideItem)

        contextMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit SecretMenu",
            action: #selector(menuQuitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        contextMenu.addItem(quitItem)

        toggleItem.menu = contextMenu
        toggleItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // Clear menu so subsequent left-clicks trigger handleToggleButtonAction directly.
        toggleItem.menu = nil
    }

    @objc private func menuToggleIcons() {
        toggle()
    }

    @objc private func menuTogglePin() {
        setPinned(!isPinned)
    }

    @objc private func menuRecalibrate() {
        calibratedCollapsedLength = nil
        collapse()
    }

    @objc private func menuOpenSettings() {
        onOpenSettings()
    }

    @objc private func menuOpenOnboarding() {
        onOpenOnboarding()
    }

    @objc private func menuQuitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Appearance & Layout Safety

    private func updateToggleAppearance(orderWarning: Bool = false) {
        guard let button = toggleItem.button else { return }

        let symbolName: String
        if orderWarning {
            symbolName = "exclamationmark.triangle"
        } else if isPinned {
            symbolName = "pin.fill"
        } else if isExpanded {
            symbolName = settings.toggleIconStyle.expandedSymbol
        } else {
            symbolName = settings.toggleIconStyle.collapsedSymbol
        }

        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "SecretMenu")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image

        if orderWarning {
            button.toolTip = "⌘-drag the | divider to the left of this icon to hide icons"
        } else if isPinned {
            button.toolTip = "SecretMenu (Pinned) — Click to hide, right-click for options"
        } else if isExpanded {
            button.toolTip = "Click to hide menu bar icons • Right-click for Settings"
        } else {
            button.toolTip = settings.hoverToReveal
                ? "Hover or click to reveal hidden icons • Right-click for Settings"
                : "Click to reveal hidden icons • Right-click for Settings"
        }
    }

    private func updateSeparatorAppearance() {
        guard let button = separatorItem.button else { return }

        if isExpanded && settings.showSeparatorLine {
            button.image = makeSeparatorImage()
            button.toolTip = "⌘-drag icons to the left of this divider to hide them"
        } else {
            button.image = nil
            button.toolTip = nil
        }
    }

    private func makeSeparatorImage() -> NSImage {
        let size = NSSize(width: 8, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.withAlphaComponent(0.35).setFill()
            let barRect = NSRect(x: (rect.width - 1.5) / 2, y: 1, width: 1.5, height: rect.height - 2)
            let path = NSBezierPath(roundedRect: barRect, xRadius: 0.75, yRadius: 0.75)
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func isSeparatorPositionedCorrectly() -> Bool {
        guard let toggleFrame = toggleItem.button?.window?.frame,
              let separatorFrame = separatorItem.button?.window?.frame else {
            return true
        }

        // Only enforce when both frames have valid non-zero origins on screen.
        if toggleFrame.width == 0 || separatorFrame.width == 0 {
            return true
        }

        return separatorFrame.origin.x < toggleFrame.origin.x
    }
}
