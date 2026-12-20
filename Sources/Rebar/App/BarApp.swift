import AppKit
import Darwin
import Foundation

/// Runs the bar until the process terminates (SPEC §8: `rebar` with no arguments).
@MainActor
func runBar() -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = BarAppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.finishLaunching()
        app.run()
    }
    exit(0)
}

/// Small AppKit delegate: owns the controller for the lifetime of the app.
@MainActor
final class BarAppDelegate: NSObject, NSApplicationDelegate {
    private var controller: BarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = BarController()
        self.controller = controller
        controller.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
        controller = nil
    }
}
