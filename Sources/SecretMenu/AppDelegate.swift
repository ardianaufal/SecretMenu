import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settings: SettingsStore!
    private var menuBarController: MenuBarController!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        settings = SettingsStore()
        menuBarController = MenuBarController(
            settings: settings,
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onOpenOnboarding: { [weak self] in
                self?.openOnboardingWindow()
            }
        )

        if !settings.hasCompletedOnboarding {
            openOnboardingWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        menuBarController?.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Windows

    func openSettingsWindow() {
        if let window = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(
            settings: settings,
            onShowOnboarding: { [weak self] in
                self?.openOnboardingWindow()
            }
        )

        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "SecretMenu Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()

        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func openOnboardingWindow() {
        // Keep menu bar expanded while onboarding is visible so the user can ⌘-drag icons.
        menuBarController.setPinned(true)

        if let window = onboardingWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = OnboardingView(
            onDone: { [weak self] in
                guard let self else { return }
                self.settings.hasCompletedOnboarding = true
                self.onboardingWindow?.close()
                self.menuBarController.setPinned(false)
                if self.settings.hideOnLaunch {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.menuBarController.collapse()
                    }
                }
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            }
        )

        let hostingController = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Welcome to SecretMenu"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        onboardingWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === onboardingWindow else {
            return
        }

        settings.hasCompletedOnboarding = true
        if menuBarController.isPinned {
            menuBarController.setPinned(false)
        }
    }
}
