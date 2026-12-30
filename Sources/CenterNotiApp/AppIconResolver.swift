import AppKit
import Foundation

@MainActor
final class AppIconResolver {
    static let shared = AppIconResolver()
    private var nameCache: [String: String] = [:]
    private var iconCache: [String: NSImage] = [:]

    func appName(for bundleID: String) -> String {
        guard !bundleID.isEmpty else { return "시스템" }
        if let cached = nameCache[bundleID] {
            return cached
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            nameCache[bundleID] = name
            return name
        }
        let fallback = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
        nameCache[bundleID] = fallback
        return fallback
    }

    func appIcon(for bundleID: String) -> NSImage {
        if let cached = iconCache[bundleID] {
            return cached
        }
        let icon: NSImage
        if !bundleID.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            icon = NSImage(systemSymbolName: "bell.badge.fill", accessibilityDescription: "알림")
                ?? NSApp.applicationIconImage
        }
        icon.size = NSSize(width: 40, height: 40)
        iconCache[bundleID] = icon
        return icon
    }

    func openApp(bundleID: String) {
        guard !bundleID.isEmpty else { return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            running.activate(options: [.activateAllWindows])
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }
}
