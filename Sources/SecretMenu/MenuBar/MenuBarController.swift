import AppKit
import Combine
import Foundation

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings: SettingsStore
    private let onOpenSettings: () -> Void
    private let onOpenOnboarding: () -> Void

    private let useNativeMacOS27Engine: Bool
    private let nativeEngine = MacOS27VisibilityEngine()

    private let toggleItem: NSStatusItem
    private let separatorItem: NSStatusItem?
    private var monitor: HoverAndAutoHideMonitor!
    private var cancellables = Set<AnyCancellable>()

    private let legacyCollapsedSeparatorLength: CGFloat = 10_000
    private let expandedSeparatorLength: CGFloat = 18

    private(set) var isExpanded: Bool = true
    private(set) var isPinned: Bool = false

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
        self.useNativeMacOS27Engine = MacOS27VisibilityEngine.isAvailable

        self.toggleItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.toggleItem.autosaveName = "SecretMenu.ToggleItem"

        if self.useNativeMacOS27Engine {
            // On macOS 27, the toggle icon itself acts as the divider (left = hidden, right = visible).
            self.separatorItem = nil
        } else {
            let sep = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
            sep.autosaveName = "SecretMenu.SeparatorItem"
            self.separatorItem = sep
        }

        super.init()

        configureItems()
        configureMonitor()
        observeSettings()

        if settings.hideOnLaunch && settings.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.collapse(promptIfNeeded: false)
            }
        } else {
            expand(notifyMonitor: false)
        }
    }

    func shutdown() {
        monitor.stop()
        if useNativeMacOS27Engine {
            nativeEngine.showAllIcons()
        } else {
            separatorItem?.length = expandedSeparatorLength
        }
    }

    // MARK: - Public Controls

    func expand(notifyMonitor: Bool = true) {
        isExpanded = true

        if useNativeMacOS27Engine {
            nativeEngine.showAllIcons()
        } else {
            separatorItem?.length = expandedSeparatorLength
            updateSeparatorAppearance()
        }

        updateToggleAppearance()

        if notifyMonitor {
            monitor.notifyExpanded()
        }
    }

    func collapse(promptIfNeeded: Bool = true) {
        if useNativeMacOS27Engine {
            collapseNativeMacOS27(promptIfNeeded: promptIfNeeded)
        } else {
            collapseLegacy()
        }
    }

    func toggle() {
        if isExpanded {
            collapse(promptIfNeeded: true)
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

    // MARK: - Collapse Engines

    private func collapseNativeMacOS27(promptIfNeeded: Bool) {
        guard MacOS27VisibilityEngine.isRunningFromApplications else {
            isExpanded = true
            updateToggleAppearance(warningMessage: "Move SecretMenu.app to /Applications to hide icons on macOS 27")
            if promptIfNeeded {
                onOpenSettings()
            }
            return
        }

        guard MacOS27VisibilityEngine.isAccessibilityGranted else {
            isExpanded = true
            updateToggleAppearance(warningMessage: "Grant Accessibility permission in Settings to hide icons on macOS 27")
            if promptIfNeeded {
                MacOS27VisibilityEngine.requestAccessibilityPermission()
                onOpenSettings()
            }
            return
        }

        isExpanded = false
        isPinned = false
        updateToggleAppearance()
        monitor.notifyCollapsed()

        let fallbackX = toggleItem.button?.window?.frame.minX
        nativeEngine.hideIconsLeftOf(fallbackBoundaryX: fallbackX) { [weak self] success in
            guard let self else { return }
            if !success && !self.isExpanded {
                self.isExpanded = true
                self.updateToggleAppearance(warningMessage: "Could not hide icons — check Accessibility permission in Settings")
            }
        }
    }

    private func collapseLegacy() {
        guard isSeparatorPositionedCorrectly() else {
            isExpanded = true
            separatorItem?.length = expandedSeparatorLength
            updateSeparatorAppearance()
            updateToggleAppearance(warningMessage: "⌘-drag the | divider to the left of this icon to hide icons")
            return
        }

        isExpanded = false
        isPinned = false
        separatorItem?.length = legacyCollapsedSeparatorLength
        updateSeparatorAppearance()
        updateToggleAppearance()
        monitor.notifyCollapsed()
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
                self?.collapse(promptIfNeeded: false)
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

        if useNativeMacOS27Engine && !MacOS27VisibilityEngine.isAccessibilityGranted {
            contextMenu.addItem(.separator())
            let axItem = NSMenuItem(
                title: "Grant Accessibility Permission…",
                action: #selector(menuGrantAccessibility),
                keyEquivalent: ""
            )
            axItem.target = self
            contextMenu.addItem(axItem)
        }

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
        toggleItem.menu = nil
    }

    @objc private func menuToggleIcons() {
        toggle()
    }

    @objc private func menuTogglePin() {
        setPinned(!isPinned)
    }

    @objc private func menuGrantAccessibility() {
        MacOS27VisibilityEngine.requestAccessibilityPermission()
        MacOS27VisibilityEngine.openAccessibilitySettings()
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

    private func updateToggleAppearance(warningMessage: String? = nil) {
        guard let button = toggleItem.button else { return }

        let symbolName: String
        if warningMessage != nil {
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

        if let warningMessage {
            button.toolTip = warningMessage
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
        guard let button = separatorItem?.button else { return }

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
              let separatorFrame = separatorItem?.button?.window?.frame else {
            return true
        }

        if toggleFrame.width == 0 || separatorFrame.width == 0 {
            return true
        }

        return separatorFrame.origin.x < toggleFrame.origin.x
    }
}
