import SwiftUI

struct OnboardingView: View {
    let onDone: () -> Void
    let onOpenSettings: () -> Void

    @State private var isAccessibilityGranted = MacOS27VisibilityEngine.isAccessibilityGranted
    private let isMacOS27 = MacOS27VisibilityEngine.isAvailable

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 32))
                    .foregroundColor(.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to SecretMenu")
                        .font(.title2.bold())
                    Text("Keep your Mac menu bar clean and reveal icons on demand.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }

            // Visual diagram of menu bar layout
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "cloud.fill")
                        Image(systemName: "network")
                        Image(systemName: "bolt.fill")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.14))
                    .cornerRadius(6)

                    if !isMacOS27 {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.6))
                            .frame(width: 2, height: 14)
                    }

                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.accentColor)

                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                        Image(systemName: "battery.100")
                        Text("9:41")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                )

                HStack {
                    Text("← Hidden when collapsed")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                    Spacer()
                    Text("Always visible →")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 12) {
                stepRow(
                    number: "1",
                    title: "Choose icons to hide",
                    detail: isMacOS27
                        ? "Hold ⌘ (Command) and drag any menu bar icon to the left of the SecretMenu icon."
                        : "Hold ⌘ (Command) and drag any menu bar icon to the left of the | divider."
                )
                stepRow(
                    number: "2",
                    title: "Hover or click to bring them back",
                    detail: "Hover over the SecretMenu icon — or click it once — to reveal your hidden icons."
                )
                stepRow(
                    number: "3",
                    title: "Auto-hides when you're done",
                    detail: "After you click an icon and finish using it, SecretMenu tucks everything away automatically. Right-click the icon anytime for Settings or to Pin."
                )
            }

            if isMacOS27 && !isAccessibilityGranted {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield")
                        .foregroundColor(.orange)
                    Text("macOS 27 requires Accessibility permission so SecretMenu can see which icons sit to the left of the arrow.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Grant…") {
                        MacOS27VisibilityEngine.requestAccessibilityPermission()
                        MacOS27VisibilityEngine.openAccessibilitySettings()
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(8)
            }

            Divider()

            HStack {
                Button("Settings…") {
                    onOpenSettings()
                }
                Spacer()
                Button("Got It") {
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 480)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            if isMacOS27 {
                isAccessibilityGranted = MacOS27VisibilityEngine.isAccessibilityGranted
            }
        }
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.bold())
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
