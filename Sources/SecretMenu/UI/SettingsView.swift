import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    let onShowOnboarding: () -> Void

    @State private var isAccessibilityGranted = MacOS27VisibilityEngine.isAccessibilityGranted
    private let isMacOS27 = MacOS27VisibilityEngine.isAvailable
    private let isInApplications = MacOS27VisibilityEngine.isRunningFromApplications

    var body: some View {
        Form {
            if isMacOS27 {
                Section("macOS 27 Setup") {
                    HStack {
                        Image(systemName: isInApplications ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(isInApplications ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Installed in /Applications")
                            if !isInApplications {
                                Text("Move SecretMenu.app to /Applications so macOS keeps its icon visible while hiding.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                    }

                    HStack {
                        Image(systemName: isAccessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(isAccessibilityGranted ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Accessibility Permission")
                            Text(isAccessibilityGranted
                                 ? "Granted — SecretMenu can detect icons to the left of the arrow."
                                 : "Required on macOS 27 so SecretMenu knows which icons are to the left of the arrow.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if !isAccessibilityGranted {
                            Button("Grant…") {
                                MacOS27VisibilityEngine.requestAccessibilityPermission()
                                MacOS27VisibilityEngine.openAccessibilitySettings()
                            }
                        }
                    }

                    if !isAccessibilityGranted {
                        HStack {
                            Spacer()
                            Button("Refresh Status") {
                                isAccessibilityGranted = MacOS27VisibilityEngine.isAccessibilityGranted
                            }
                            .font(.caption)
                        }
                    }
                }
            }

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

                if !isMacOS27 {
                    Toggle("Show divider line when expanded", isOn: $settings.showSeparatorLine)
                }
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
        .frame(width: 460, height: isMacOS27 ? 600 : 500)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            if isMacOS27 {
                isAccessibilityGranted = MacOS27VisibilityEngine.isAccessibilityGranted
            }
        }
    }
}
