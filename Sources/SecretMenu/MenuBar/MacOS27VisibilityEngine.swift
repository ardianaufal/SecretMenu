import AppKit
import ApplicationServices
import Foundation
import MenuBarClientBridge

@MainActor
final class MacOS27VisibilityEngine {
    static var isAvailable: Bool {
        SMNativeVisibilityIsAvailable()
    }

    static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    static var isRunningFromApplications: Bool {
        let path = Bundle.main.bundlePath
        let userApps = NSHomeDirectory() + "/Applications/"
        return path.hasPrefix("/Applications/") || path.hasPrefix(userApps)
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private var activeAssertion: AnyObject?
    private var generation: UInt64 = 0

    func hideIconsLeftOf(fallbackBoundaryX: CGFloat?, completion: @escaping (Bool) -> Void) {
        guard Self.isAvailable, Self.isAccessibilityGranted else {
            completion(false)
            return
        }

        let boundaryX = ownToggleAXMinX() ?? fallbackBoundaryX ?? 0
        guard boundaryX > 0 else {
            completion(false)
            return
        }

        let allowedSystemItems = (0..<256).map { NSNumber(value: $0) }
        let allowedBundles = computeAllowedBundleIdentifiers(boundaryX: boundaryX)

        generation &+= 1
        let expectedGeneration = generation

        SMNativeVisibilityActivate(allowedSystemItems, allowedBundles) { [weak self] assertion, error in
            Task { @MainActor [weak self] in
                guard let self else {
                    if let assertion {
                        SMNativeVisibilityInvalidate(assertion)
                    }
                    return
                }

                guard expectedGeneration == self.generation else {
                    if let assertion {
                        SMNativeVisibilityInvalidate(assertion)
                    }
                    return
                }

                if let error {
                    NSLog("SecretMenu: native hide failed: %@", error.localizedDescription)
                    completion(false)
                    return
                }

                if let old = self.activeAssertion {
                    SMNativeVisibilityInvalidate(old)
                }
                self.activeAssertion = assertion as AnyObject?
                completion(assertion != nil)
            }
        }
    }

    func showAllIcons() {
        generation &+= 1
        if let assertion = activeAssertion {
            activeAssertion = nil
            SMNativeVisibilityInvalidate(assertion)
        }
    }

    // MARK: - Accessibility Inventory

    /// Start with all running apps allowed (so system daemons and apps that opt out of
    /// Accessibility are never accidentally hidden), then remove only apps whose menu bar
    /// icons sit strictly to the left of SecretMenu's toggle icon.
    private func computeAllowedBundleIdentifiers(boundaryX: CGFloat) -> [String] {
        var allowed = Set<String>([
            "com.apple.MenuBarAgent",
            "com.apple.controlcenter",
            "com.apple.systemuiserver"
        ])

        let myPID = ProcessInfo.processInfo.processIdentifier
        if let myBundleID = Bundle.main.bundleIdentifier {
            allowed.insert(myBundleID)
        }

        let runningApps = NSWorkspace.shared.runningApplications
        for app in runningApps {
            if let bundleID = app.bundleIdentifier {
                allowed.insert(bundleID)
            }
        }

        for app in runningApps {
            guard app.processIdentifier != myPID,
                  let bundleID = app.bundleIdentifier else {
                continue
            }

            // Never hide core Apple menu bar hosts.
            if bundleID == "com.apple.MenuBarAgent"
                || bundleID == "com.apple.controlcenter"
                || bundleID == "com.apple.systemuiserver" {
                continue
            }

            let positions = menuBarItemPositions(for: app.processIdentifier)
            guard !positions.isEmpty else {
                continue
            }

            let hasVisibleItemRightOfBoundary = positions.contains { $0.x >= boundaryX - 2 }
            if !hasVisibleItemRightOfBoundary {
                allowed.remove(bundleID)
            }
        }

        return Array(allowed)
    }

    private func ownToggleAXMinX() -> CGFloat? {
        let positions = menuBarItemPositions(for: ProcessInfo.processInfo.processIdentifier)
        return positions.map(\.x).max()
    }

    private func menuBarItemPositions(for pid: pid_t) -> [CGPoint] {
        let appElement = AXUIElementCreateApplication(pid)
        var extrasBarRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            appElement,
            "AXExtrasMenuBar" as CFString,
            &extrasBarRef
        )
        guard status == .success, let extrasBar = extrasBarRef else {
            return []
        }

        let barElement = extrasBar as! AXUIElement
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            barElement,
            kAXChildrenAttribute as CFString,
            &childrenRef
        ) == .success,
        let children = childrenRef as? [AXUIElement] else {
            return []
        }

        return children.compactMap { axPosition(of: $0) }
    }

    private func axPosition(of element: AXUIElement) -> CGPoint? {
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXPositionAttribute as CFString,
            &valueRef
        ) == .success,
        let rawValue = valueRef,
        CFGetTypeID(rawValue) == AXValueGetTypeID() else {
            return nil
        }

        let axValue = rawValue as! AXValue
        var point = CGPoint.zero
        guard AXValueGetType(axValue) == .cgPoint,
              AXValueGetValue(axValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }
}
