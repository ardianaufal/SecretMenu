import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    let onShowOnboarding: () -> Void

    var body: some View {
        Form {
            Section("Reveal") {
                Toggle("Hover over SecretMenu icon to reveal", isOn: $settings.hoverToReveal)

                if settings.hoverToReveal {
                    Toggle("Hover anywhere on menu bar to reveal", isOn: $settings.hoverAnywhereInMenuBar)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Hover delay")
                            Spacer()
                            Text(String(format: "%.2fs", settings.hoverDelay))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $settings.hoverDelay, in: 0.0...0.8, step: 0.05)
                    }
                }
            }

            Section("Auto-Hide") {
                Toggle("Auto-hide icons after use", isOn: $settings.autoHideEnabled)

                if settings.autoHideEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Hide after leaving menu bar")
                            Spacer()
                            Text(String(format: "%.0fs", settings.autoHideDelay))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $settings.autoHideDelay, in: 1.0...15.0, step: 1.0)
                    }

                    Toggle("Hide quickly after clicking outside menu bar", isOn: $settings.hideOnClickOutside)
                }
            }

            Section("Appearance") {
                Picker("Menu bar icon", selection: $settings.toggleIconStyle) {
                    ForEach(ToggleIconStyle.allCases) { style in
                        Label(style.displayName, systemImage: style.collapsedSymbol)
                            .tag(style)
                    }
                }

                Toggle("Show divider line when expanded", isOn: $settings.showSeparatorLine)
            }

            Section("General") {
                Toggle("Hide icons automatically on launch", isOn: $settings.hideOnLaunch)

                Toggle("Launch at login", isOn: $settings.launchAtLogin)

                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.orange)
                }

                HStack {
                    Text("Need help choosing which icons to hide?")
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Show Guide") {
                        onShowOnboarding()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 500)
    }
}
