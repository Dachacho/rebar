import AppKit
import Foundation
import Testing
@testable import Rebar

private func makeWindowConfig() throws -> (dir: URL, url: URL) {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "rebar-window-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appending(path: "config.toml")
    try "version = 1\n\n# keep\n[bar]\nheight = 28\n".write(to: url, atomically: true, encoding: .utf8)
    return (dir, url)
}

@MainActor
private func checkWindowProperties(_ window: NSWindow) {
    #expect(!(window is NSPanel))
    #expect(window.styleMask.contains(.titled))
    #expect(window.styleMask.contains(.closable))
    #expect(window.title.contains("rebar"))
    #expect(window.frame.width == 720)
    #expect(window.contentView?.bounds.size == NSSize(width: 720, height: 520))
}

@MainActor
@Test func settingsWindowIsNormalTitled720x520AndReleasesOnClose() async throws {
    _ = NSApplication.shared
    let (dir, url) = try makeWindowConfig()
    defer { try? FileManager.default.removeItem(at: dir) }

    var closed = false
    var controller: SettingsWindowController? = SettingsWindowController(
        path: url, watchingEnabled: false, writeDelay: 10
    )
    weak var weakController = controller
    weak var weakWindow = controller?.window
    try checkWindowProperties(try #require(controller?.window))
    #expect(SettingsWindowController.sectionNames == ["Look", "Layout", "Modules", "Theme colors", "Rules & privacy", "General"])
    controller?.onClose = { closed = true }
    controller?.close()
    #expect(closed)
    controller = nil
    try await Task.sleep(for: .milliseconds(200))
    #expect(weakController == nil)
    #expect(weakWindow == nil)

    // Closing without edits must not rewrite the file.
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text == "version = 1\n\n# keep\n[bar]\nheight = 28\n")
}
