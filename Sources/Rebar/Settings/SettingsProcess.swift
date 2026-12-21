import AppKit
import Darwin
import Foundation

/// The settings window runs in its own short-lived `rebar settings` process (SPEC decision
/// 56). AppKit keeps several MB of one-time window state (CoreUI control images, malloc
/// arenas) after a full window opens; in the bar's process that would stay for its whole
/// life. In a separate process it disappears when the window closes, and the bar picks up
/// edits through its normal config live reload. One launch per user action, never on a
/// timer (AGENTS.md).
enum SettingsProcess {
    static var lockURL: URL { RebarPaths.pidFileURL.deletingLastPathComponent().appending(path: "settings.lock") }
    static var pidURL: URL { RebarPaths.pidFileURL.deletingLastPathComponent().appending(path: "settings.pid") }

    /// pid of the process showing the settings window, if one is open.
    static func runningPID() -> pid_t? {
        switch SingleInstance.lock(lockURL) {
        case .acquired(let fd):
            Darwin.close(fd)
            return nil
        case .unavailable:
            return nil
        case .held:
            guard let text = try? String(contentsOf: pidURL, encoding: .utf8),
                  let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0
            else { return nil }
            return pid
        }
    }

    // MARK: - Bar side

    /// Brings an open settings window forward, or starts `rebar settings`.
    /// `posix_spawn`, not Foundation's `Process`: no monitoring machinery stays in the bar.
    /// The bar ignores SIGCHLD (`ignoreChildExits`), so the kernel reaps the child and no
    /// zombie is left when the window closes.
    @MainActor static func open() {
        if let pid = runningPID() {
            NSRunningApplication(processIdentifier: pid)?.activate()
            return
        }
        guard let executable = Bundle.main.executablePath else {
            Log.settings.error("cannot locate the rebar executable to open settings")
            return
        }
        var pid: pid_t = 0
        let argv: [UnsafeMutablePointer<CChar>?] = [strdup(executable), strdup("settings"), nil]
        defer { argv.forEach { free($0) } }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for fd in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
            posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", fd == STDIN_FILENO ? O_RDONLY : O_WRONLY, 0)
        }
        // Only the three descriptors opened above reach the child: never the control socket,
        // its open connections or the bar lock (POSIX_SPAWN_CLOEXEC_DEFAULT is Apple's flag).
        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSID))
        let status = posix_spawn(&pid, executable, &actions, &attributes, argv, environ)
        if status != 0 {
            Log.settings.error("cannot launch settings: \(String(cString: strerror(status)), privacy: .public)")
        }
    }

    /// Called once when the bar starts: its only children (`rebar settings`) are reaped by the kernel.
    static func ignoreChildExits() {
        signal(SIGCHLD, SIG_IGN)
    }

    /// Closes an open settings window; its SIGTERM handler flushes pending edits first.
    static func close() {
        guard let pid = runningPID() else { return }
        kill(pid, SIGTERM)
    }

    // MARK: - Settings process side

    @MainActor private static var lockFD: Int32 = -1
    @MainActor private static var controller: SettingsWindowController?
    @MainActor private static var termSource: DispatchSourceSignal?

    /// `rebar settings`: shows the window and runs until it closes, then exits.
    @MainActor static func runWindow() -> Never {
        switch SingleInstance.lock(lockURL) {
        case .held:
            if let pid = runningPID() { NSRunningApplication(processIdentifier: pid)?.activate() }
            CLIOutput.out("settings already open")
            exit(0)
        case .unavailable:
            Log.settings.error("cannot open \(lockURL.path, privacy: .public); running without the settings lock")
        case .acquired(let fd):
            lockFD = fd
        }
        try? String(getpid()).write(to: pidURL, atomically: true, encoding: .utf8)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.mainMenu = makeMainMenu()
        let window = SettingsWindowController()
        window.onClose = {
            try? FileManager.default.removeItem(at: pidURL)
            exit(0)
        }
        controller = window

        // `rebar bench --settings` and the bar close the window with SIGTERM: close it
        // properly so a debounced edit is written, instead of dying mid-write.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { controller?.close() } }
        source.resume()
        termSource = source

        window.show()
        app.run()
        exit(0)
    }

    /// Minimal menu so Cmd-C/V/X/A/Z work in text fields and Cmd-W/Q close the window
    /// (Quit closes the window too, so pending edits are flushed).
    @MainActor private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit rebar Settings", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        return main
    }
}
