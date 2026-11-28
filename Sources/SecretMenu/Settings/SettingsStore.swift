import Foundation
import ServiceManagement
import SwiftUI

enum ToggleIconStyle: String, CaseIterable, Identifiable {
    case chevron
    case dots
    case eye
    case filter

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chevron: return "Chevron"
        case .dots: return "Dots"
        case .eye: return "Eye"
        case .filter: return "Circle"
        }
    }

    var collapsedSymbol: String {
        switch self {
        case .chevron: return "chevron.left"
        case .dots: return "ellipsis"
        case .eye: return "eye.slash"
        case .filter: return "line.3.horizontal.decrease.circle"
        }
    }

    var expandedSymbol: String {
        switch self {
        case .chevron: return "chevron.right"
        case .dots: return "chevron.right"
        case .eye: return "eye"
        case .filter: return "line.3.horizontal.decrease.circle.fill"
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    private enum Keys {
        static let hoverToReveal = "SecretMenu.hoverToReveal"
        static let hoverAnywhereInMenuBar = "SecretMenu.hoverAnywhereInMenuBar"
        static let hoverDelay = "SecretMenu.hoverDelay"
        static let autoHideEnabled = "SecretMenu.autoHideEnabled"
        static let autoHideDelay = "SecretMenu.autoHideDelay"
        static let hideOnClickOutside = "SecretMenu.hideOnClickOutside"
        static let hideOnLaunch = "SecretMenu.hideOnLaunch"
        static let showSeparatorLine = "SecretMenu.showSeparatorLine"
        static let toggleIconStyle = "SecretMenu.toggleIconStyle"
        static let hasCompletedOnboarding = "SecretMenu.hasCompletedOnboarding"
    }

    private let defaults: UserDefaults

    @Published var hoverToReveal: Bool {
        didSet { defaults.set(hoverToReveal, forKey: Keys.hoverToReveal) }
    }

    @Published var hoverAnywhereInMenuBar: Bool {
        didSet { defaults.set(hoverAnywhereInMenuBar, forKey: Keys.hoverAnywhereInMenuBar) }
    }

    @Published var hoverDelay: Double {
        didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) }
    }

    @Published var autoHideEnabled: Bool {
        didSet { defaults.set(autoHideEnabled, forKey: Keys.autoHideEnabled) }
    }

    @Published var autoHideDelay: Double {
        didSet { defaults.set(autoHideDelay, forKey: Keys.autoHideDelay) }
    }

    @Published var hideOnClickOutside: Bool {
        didSet { defaults.set(hideOnClickOutside, forKey: Keys.hideOnClickOutside) }
    }

    @Published var hideOnLaunch: Bool {
        didSet { defaults.set(hideOnLaunch, forKey: Keys.hideOnLaunch) }
    }

    @Published var showSeparatorLine: Bool {
        didSet { defaults.set(showSeparatorLine, forKey: Keys.showSeparatorLine) }
    }

    @Published var toggleIconStyle: ToggleIconStyle {
        didSet { defaults.set(toggleIconStyle.rawValue, forKey: Keys.toggleIconStyle) }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            updateLaunchAtLogin(enabled: launchAtLogin)
        }
    }

    @Published var launchAtLoginError: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        defaults.register(defaults: [
            Keys.hoverToReveal: true,
            Keys.hoverAnywhereInMenuBar: false,
            Keys.hoverDelay: 0.15,
            Keys.autoHideEnabled: true,
            Keys.autoHideDelay: 5.0,
            Keys.hideOnClickOutside: true,
            Keys.hideOnLaunch: true,
            Keys.showSeparatorLine: true,
            Keys.toggleIconStyle: ToggleIconStyle.chevron.rawValue,
            Keys.hasCompletedOnboarding: false
        ])

        self.hoverToReveal = defaults.bool(forKey: Keys.hoverToReveal)
        self.hoverAnywhereInMenuBar = defaults.bool(forKey: Keys.hoverAnywhereInMenuBar)
        self.hoverDelay = defaults.double(forKey: Keys.hoverDelay)
        self.autoHideEnabled = defaults.bool(forKey: Keys.autoHideEnabled)
        self.autoHideDelay = defaults.double(forKey: Keys.autoHideDelay)
        self.hideOnClickOutside = defaults.bool(forKey: Keys.hideOnClickOutside)
        self.hideOnLaunch = defaults.bool(forKey: Keys.hideOnLaunch)
        self.showSeparatorLine = defaults.bool(forKey: Keys.showSeparatorLine)
        self.toggleIconStyle = ToggleIconStyle(
            rawValue: defaults.string(forKey: Keys.toggleIconStyle) ?? ""
        ) ?? .chevron
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func updateLaunchAtLogin(enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = "Launch at Login requires running SecretMenu.app from Applications."
            // Sync back to actual system status without re-triggering didSet loop
            let actual = SMAppService.mainApp.status == .enabled
            if launchAtLogin != actual {
                launchAtLogin = actual
            }
        }
    }
}
