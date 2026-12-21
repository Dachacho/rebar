import AppKit
import Foundation
import os

/// Opens `on_click = "open <target>"` targets with `NSWorkspace`, never a shell (SPEC §14.1).
@MainActor
enum SystemOpener {
    static func open(_ target: String) {
        guard let kind = OpenTarget.classify(target) else {
            Log.app.error("on_click open target is empty")
            return
        }
        switch kind {
        case .url(let raw):
            guard let url = URL(string: raw) else {
                Log.app.error("invalid open URL: \(raw, privacy: .public)")
                return
            }
            NSWorkspace.shared.open(url)
        case .file(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .bundleID(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                Log.app.error("no application for bundle id \(bundleID, privacy: .public)")
                return
            }
            NSWorkspace.shared.openApplication(
                at: url,
                configuration: NSWorkspace.OpenConfiguration(),
                completionHandler: nil
            )
        }
    }

    static func openConfigFile() {
        let file = RebarPaths.configURL
        if FileManager.default.fileExists(atPath: file.path) {
            NSWorkspace.shared.open(file)
            return
        }
        let directory = file.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: directory.path) {
            NSWorkspace.shared.open(directory)
        } else {
            NSWorkspace.shared.open(RebarPaths.homeDirectory)
        }
    }
}

/// In-process notification hooks for features that arrive in later milestones.
enum RebarActions {
    static func postOpenSettings() {
        let name = Notification.Name(RebarPaths.openSettingsNotificationName)
        NotificationCenter.default.post(name: name, object: nil)
        DistributedNotificationCenter.default().postNotificationName(
            name, object: nil, userInfo: nil, deliverImmediately: true
        )
    }

    static func postPrivacyMode(enabled: Bool) {
        let name = Notification.Name(RebarPaths.privacyModeNotificationName)
        let info: [String: Any] = ["enabled": enabled]
        NotificationCenter.default.post(name: name, object: nil, userInfo: info)
        DistributedNotificationCenter.default().postNotificationName(
            name, object: nil, userInfo: info, deliverImmediately: true
        )
    }
}
