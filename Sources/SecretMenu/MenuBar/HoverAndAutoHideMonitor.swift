import AppKit
import Foundation

@MainActor
final class HoverAndAutoHideMonitor {
    private let settings: SettingsStore
    private let isExpandedProvider: () -> Bool
    private let isPinnedProvider: () -> Bool
    private let toggleButtonFrameProvider: () -> NSRect?
    private let onRevealRequested: () -> Void
    private let onHideRequested: () -> Void

    private var globalMouseMoveMonitor: Any?
    private var localMouseMoveMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var workspaceActivationObserver: NSObjectProtocol?

    private var hoverRevealWorkItem: DispatchWorkItem?
    private var autoHideWorkItem: DispatchWorkItem?

    /// Tracks whether the user clicked another menu bar item while icons were expanded
    /// (e.g., opening a popover or dropdown menu that they are actively using).
    private var didInteractWithMenuBarItem = false

    init(
        settings: SettingsStore,
        isExpandedProvider: @escaping () -> Bool,
        isPinnedProvider: @escaping () -> Bool,
        toggleButtonFrameProvider: @escaping () -> NSRect?,
        onRevealRequested: @escaping () -> Void,
        onHideRequested: @escaping () -> Void
    ) {
        self.settings = settings
        self.isExpandedProvider = isExpandedProvider
        self.isPinnedProvider = isPinnedProvider
        self.toggleButtonFrameProvider = toggleButtonFrameProvider
        self.onRevealRequested = onRevealRequested
        self.onHideRequested = onHideRequested
    }

    func start() {
        stop()

        globalMouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved(at: NSEvent.mouseLocation)
            }
        }

        localMouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved(at: NSEvent.mouseLocation)
            }
            return event
        }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseDown(at: NSEvent.mouseLocation)
            }
        }

        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleMouseDown(at: NSEvent.mouseLocation)
            }
            return event
        }

        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleApplicationActivated()
            }
        }
    }

    func stop() {
        cancelHoverReveal()
        cancelAutoHide()

        if let monitor = globalMouseMoveMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMoveMonitor = nil
        }
        if let monitor = localMouseMoveMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMoveMonitor = nil
        }
        if let monitor = globalMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseDownMonitor = nil
        }
        if let monitor = localMouseDownMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseDownMonitor = nil
        }
        if let observer = workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceActivationObserver = nil
        }
    }

    /// Called by MenuBarController whenever the menu bar transitions to expanded.
    func notifyExpanded() {
        cancelHoverReveal()
        didInteractWithMenuBarItem = false
        scheduleAutoHideIfAppropriate(customDelay: nil)
    }

    /// Called by MenuBarController whenever the menu bar transitions to collapsed.
    func notifyCollapsed() {
        cancelAutoHide()
        didInteractWithMenuBarItem = false
    }

    /// Called when the pin state or settings change while expanded.
    func refreshAutoHideState() {
        if !isExpandedProvider() || isPinnedProvider() || !settings.autoHideEnabled {
            cancelAutoHide()
        } else {
            scheduleAutoHideIfAppropriate(customDelay: nil)
        }
    }

    // MARK: - Event Handling

    private func handleMouseMoved(at location: NSPoint) {
        if isExpandedProvider() {
            handleMouseMovedWhileExpanded(at: location)
        } else {
            handleMouseMovedWhileCollapsed(at: location)
        }
    }

    private func handleMouseMovedWhileCollapsed(at location: NSPoint) {
        guard settings.hoverToReveal else {
            cancelHoverReveal()
            return
        }

        if isPointInRevealTriggerZone(location) {
            scheduleHoverReveal()
        } else {
            cancelHoverReveal()
        }
    }

    private func handleMouseMovedWhileExpanded(at location: NSPoint) {
        guard settings.autoHideEnabled, !isPinnedProvider() else {
            cancelAutoHide()
            return
        }

        let isCommandHeld = NSEvent.modifierFlags.contains(.command)

        // Never auto-hide while the cursor is inside the menu bar or while ⌘-dragging icons.
        if isPointInMenuBar(location) || isCommandHeld {
            cancelAutoHide()
            return
        }

        // Cursor has left the menu bar.
        if autoHideWorkItem == nil {
            if didInteractWithMenuBarItem {
                // User clicked a revealed icon (likely interacting with its popover/menu).
                // Give them comfortable time to finish before auto-hiding.
                let generousDelay = max(settings.autoHideDelay, 8.0)
                scheduleAutoHideIfAppropriate(customDelay: generousDelay)
            } else {
                // User just peeked at icons and moved away without clicking any icon.
                scheduleAutoHideIfAppropriate(customDelay: settings.autoHideDelay)
            }
        }
    }

    private func handleMouseDown(at location: NSPoint) {
        guard isExpandedProvider(), settings.autoHideEnabled, !isPinnedProvider() else {
            return
        }

        // Ignore clicks on SecretMenu's own toggle button (handled directly by MenuBarController).
        if let toggleFrame = toggleButtonFrameProvider(),
           toggleFrame.insetBy(dx: -2, dy: -2).contains(location) {
            return
        }

        if isPointInMenuBar(location) {
            // User clicked one of the revealed menu bar icons!
            // Keep icons visible while they interact with its dropdown/popover.
            didInteractWithMenuBarItem = true
            cancelAutoHide()
        } else if settings.hideOnClickOutside {
            // User clicked outside the menu bar (either selecting an item inside a dropdown/popover
            // or clicking back into an app window). Hide smoothly once that click settles.
            let settleDelay = didInteractWithMenuBarItem ? 0.8 : 0.6
            scheduleAutoHideIfAppropriate(customDelay: settleDelay, forceReschedule: true)
        }
    }

    private func handleApplicationActivated() {
        guard isExpandedProvider(), settings.autoHideEnabled, !isPinnedProvider() else {
            return
        }

        if !isPointInMenuBar(NSEvent.mouseLocation) {
            scheduleAutoHideIfAppropriate(customDelay: 0.5, forceReschedule: true)
        }
    }

    // MARK: - Scheduling

    private func scheduleHoverReveal() {
        guard hoverRevealWorkItem == nil else { return }

        let delay = max(0.0, settings.hoverDelay)
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hoverRevealWorkItem = nil

                guard !self.isExpandedProvider(),
                      self.settings.hoverToReveal,
                      self.isPointInRevealTriggerZone(NSEvent.mouseLocation) else {
                    return
                }
                self.onRevealRequested()
            }
        }
        hoverRevealWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelHoverReveal() {
        hoverRevealWorkItem?.cancel()
        hoverRevealWorkItem = nil
    }

    private func scheduleAutoHideIfAppropriate(customDelay: Double?, forceReschedule: Bool = false) {
        guard isExpandedProvider(), settings.autoHideEnabled, !isPinnedProvider() else {
            cancelAutoHide()
            return
        }

        if forceReschedule {
            cancelAutoHide()
        } else if autoHideWorkItem != nil {
            return
        }

        let delay = max(0.2, customDelay ?? settings.autoHideDelay)
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.autoHideWorkItem = nil

                guard self.isExpandedProvider(),
                      self.settings.autoHideEnabled,
                      !self.isPinnedProvider() else {
                    return
                }

                // Do not collapse if the user moved back into the menu bar or is holding ⌘.
                let mouseLocation = NSEvent.mouseLocation
                if self.isPointInMenuBar(mouseLocation) || NSEvent.modifierFlags.contains(.command) {
                    return
                }

                self.onHideRequested()
            }
        }
        autoHideWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func cancelAutoHide() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }

    // MARK: - Geometry Helpers

    private func isPointInRevealTriggerZone(_ point: NSPoint) -> Bool {
        if let toggleFrame = toggleButtonFrameProvider(),
           toggleFrame.insetBy(dx: -4, dy: -2).contains(point) {
            return true
        }

        if settings.hoverAnywhereInMenuBar && isPointInMenuBar(point) {
            return true
        }

        return false
    }

    private func isPointInMenuBar(_ point: NSPoint) -> Bool {
        guard let screen = screenContaining(point) ?? NSScreen.main else {
            return false
        }

        let calculatedHeight = screen.frame.maxY - screen.visibleFrame.maxY
        let menuBarHeight: CGFloat
        if calculatedHeight >= 20 && calculatedHeight <= 50 {
            menuBarHeight = calculatedHeight
        } else {
            menuBarHeight = max(NSStatusBar.system.thickness, 24)
        }

        return point.y >= screen.frame.maxY - menuBarHeight - 2
    }

    private func screenContaining(_ point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }
}
