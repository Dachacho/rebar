import Foundation
import os

/// Observable state behind the settings window. Owns the raw `config.toml`
/// text, validates every edit, debounces writes through the format-preserving
/// editor (150 ms), and reloads when the file is edited by hand while open.
@MainActor
final class SettingsConfigModel {
    let path: URL
    private(set) var source: String = "version = 1\n"
    private(set) var config: Config = Config()
    private(set) var resolved: ResolvedConfig = Config().resolve()
    private(set) var error: ConfigError?
    private(set) var rules: [ConfigRule] = []
    private(set) var root: TOMLValue?

    /// Called after any change to source/config/error/rules.
    var onChange: (@MainActor () -> Void)?

    private let writeDelay: TimeInterval
    private let watchingEnabled: Bool
    private var writeWorkItem: DispatchWorkItem?
    private var watcher: ConfigFileWatcher?
    /// The text the model last saved (nothing to write while `source` equals it).
    private var lastWrittenSource: String?
    /// Exactly what is on disk as far as the model knows: last read or written
    /// (`nil` = no file). Writes are refused when the file no longer matches it, so a
    /// hand edit made while the window is open is never overwritten.
    private var diskBaseline: String?

    init(path: URL = RebarPaths.configURL, writeDelay: TimeInterval = 0.15, watchingEnabled: Bool = true) {
        self.path = path
        self.writeDelay = writeDelay
        self.watchingEnabled = watchingEnabled
        loadInitial()
        lastWrittenSource = source
    }

    private enum DiskRead: Equatable { case missing, text(String), unreadable }

    private func readDisk() -> DiskRead {
        guard FileManager.default.fileExists(atPath: path.path) else { return .missing }
        guard let text = try? String(contentsOf: path, encoding: .utf8) else { return .unreadable }
        return .text(text)
    }

    var isEditingEnabled: Bool { error == nil }

    // MARK: - Lifecycle

    func start() {
        guard watchingEnabled, watcher == nil else { return }
        let watcher = ConfigFileWatcher(path: path) { [weak self] in
            self?.reloadFromDisk()
        }
        self.watcher = watcher
        watcher.start()
    }

    /// Flushes any debounced write and stops watching; called when the window closes.
    func stop() {
        flush()
        watcher?.stop()
        watcher = nil
        writeWorkItem?.cancel()
        writeWorkItem = nil
    }

    // MARK: - Loading

    private func loadInitial() {
        switch readDisk() {
        case .missing:
            diskBaseline = nil
            apply("version = 1\n")
        case .text(let text):
            diskBaseline = text
            apply(text)
        case .unreadable:
            diskBaseline = nil
            source = ""
            config = Config()
            resolved = config.resolve()
            root = nil
            error = ConfigError(kind: .io, message: "cannot read config", path: path.path)
        }
    }

    /// Decodes `text` into the model; an invalid file disables editing (banner).
    private func apply(_ text: String) {
        source = text
        do {
            let decoded = try ConfigLoader.decode(text, path: path.path)
            let root = try TOMLParser.parse(text)
            config = decoded
            resolved = decoded.resolve()
            rules = ConfigRules.parse(root)
            self.root = root
            error = nil
        } catch let configError as ConfigError {
            root = nil
            error = configError
            Log.settings.error("invalid config in settings: \(configError.description, privacy: .public)")
        } catch {
            root = nil
            self.error = ConfigError(kind: .io, message: error.localizedDescription, path: path.path)
        }
    }

    /// Watcher callback: pick up hand edits made while the window is open. A hand edit
    /// always wins: a pending (not yet written) settings change is dropped, never written
    /// over it.
    func reloadFromDisk() {
        let onDisk: String?
        switch readDisk() {
        case .unreadable: return
        case .missing: onDisk = nil
        case .text(let text): onDisk = text
        }
        guard onDisk != diskBaseline else { return } // our own write, or no change
        if writeWorkItem != nil {
            Log.settings.info("config changed on disk; dropping the pending settings change")
        }
        writeWorkItem?.cancel()
        writeWorkItem = nil
        diskBaseline = onDisk
        let text = onDisk ?? "version = 1\n"
        lastWrittenSource = text
        apply(text)
        onChange?()
    }

    // MARK: - Editing

    private func mutate(_ body: (inout FormatPreservingEditor) throws -> Void) {
        guard isEditingEnabled else { return }
        var editor = FormatPreservingEditor(source: source)
        do {
            try body(&editor)
        } catch {
            Log.settings.error("settings edit failed: \(String(describing: error), privacy: .public)")
            return
        }
        let next = editor.source
        guard next != source else { return }
        do {
            let decoded = try ConfigLoader.decode(next, path: path.path)
            let root = try TOMLParser.parse(next)
            source = next
            config = decoded
            resolved = decoded.resolve()
            rules = ConfigRules.parse(root)
            self.root = root
            error = nil
            scheduleWrite()
            onChange?()
        } catch {
            // Never keep an edit that would make the file invalid.
            Log.settings.error("settings edit rejected by validation")
        }
    }

    private func scheduleWrite() {
        writeWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
        writeWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + writeDelay, execute: item)
    }

    /// Writes the current source now (if it differs from the last write).
    func flush() {
        writeWorkItem?.cancel()
        writeWorkItem = nil
        guard source != lastWrittenSource else { return }
        // Compare-and-swap: never write over a file that changed since we last saw it.
        let current: String?
        switch readDisk() {
        case .unreadable:
            Log.settings.error("settings write skipped: config is unreadable")
            return
        case .missing: current = nil
        case .text(let text): current = text
        }
        guard current == diskBaseline else {
            reloadFromDisk()
            return
        }
        do {
            try ConfigFileWriter.write(source, to: path)
            lastWrittenSource = source
            diskBaseline = source
        } catch {
            Log.settings.error("settings write failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Typed edits

    func setSchema(_ path: [String], value: SchemaValue) {
        let raw = TOMLScalar.rawValue(value)
        let schemaKey = ConfigSchema.key(at: path)
        mutate { editor in
            try editor.set(
                path: path,
                rawValue: raw,
                comment: schemaKey?.doc,
                tableComment: ConfigSchema.tableDoc(schemaKey?.tablePath ?? Array(path.dropLast()))
            )
        }
    }

    func setString(_ path: [String], value: String) {
        let raw = TOMLScalar.string(value)
        let schemaKey = ConfigSchema.key(at: path)
        mutate { editor in
            try editor.set(
                path: path, rawValue: raw,
                comment: schemaKey?.doc,
                tableComment: ConfigSchema.tableDoc(schemaKey?.tablePath ?? Array(path.dropLast()))
            )
        }
    }

    func setDouble(_ path: [String], value: Double) {
        setSchema(path, value: .double(value))
    }

    func setInt(_ path: [String], value: Int) {
        setSchema(path, value: .int(value))
    }

    func setBool(_ path: [String], value: Bool) {
        setSchema(path, value: .bool(value))
    }

    func setStringArray(_ path: [String], values: [String]) {
        setSchema(path, value: .stringArray(values))
    }

    func removeKey(_ path: [String]) {
        mutate { editor in
            try editor.remove(path: path)
        }
    }

    func setLayout(section: String, slots: [LayoutSlot]) {
        let raw = TOMLScalar.layout(slots)
        let schemaKey = ConfigSchema.key(at: ["layout", section])
        mutate { editor in
            try editor.set(
                path: ["layout", section], rawValue: raw,
                comment: schemaKey?.doc,
                tableComment: ConfigSchema.tableDoc(["layout"])
            )
        }
    }

    func setLayoutAll(left: [LayoutSlot], center: [LayoutSlot], right: [LayoutSlot]) {
        let sections: [(String, [LayoutSlot])] = [("left", left), ("center", center), ("right", right)]
        mutate { editor in
            for (section, slots) in sections {
                let schemaKey = ConfigSchema.key(at: ["layout", section])
                try editor.set(
                    path: ["layout", section], rawValue: TOMLScalar.layout(slots),
                    comment: schemaKey?.doc,
                    tableComment: ConfigSchema.tableDoc(["layout"])
                )
            }
        }
    }

    // MARK: - Theme colors

    func themePair(for token: String) -> ColorPair? {
        resolved.theme.tokens.pair(forToken: token)
    }

    func setThemeToken(_ token: String, pair: ColorPair) {
        let name = config.theme
        let path = ["themes", name, token]
        let raw = TOMLScalar.colorPair(pair)
        mutate { editor in
            try editor.set(
                path: path, rawValue: raw,
                comment: "Override the \(token) token for theme \(name).",
                tableComment: ConfigSchema.tableDoc(["themes"])
            )
        }
    }

    func resetThemeToken(_ token: String) {
        let name = config.theme
        removeKey(["themes", name, token])
    }

    // MARK: - Rules and privacy

    func value(for key: ConfigKeySchema) -> SchemaValue? {
        guard let root, let value = FormatPreservingEditor.lookup(root, path: key.path) else {
            return key.defaultValue
        }
        switch value.kind {
        case .boolean(let flag): return .bool(flag)
        case .integer(let number): return .int(number)
        case .float(let number): return .double(number)
        case .string(let text): return .string(text)
        case .array(let items):
            let strings = items.compactMap { item -> String? in
                if case .string(let text) = item.kind { return text }
                return nil
            }
            return .stringArray(strings)
        case .table:
            return key.defaultValue
        }
    }

    /// Raw token text of an existing value (for color/form fields that accept TOML syntax).
    func rawValueText(for path: [String]) -> String? {
        guard let root, let value = FormatPreservingEditor.lookup(root, path: path) else { return nil }
        let view = EditorText(source)
        guard let start = view.offset(line: value.position.line, column: value.position.column) else { return nil }
        let end = view.valueEnd(from: start)
        return view.string(in: start..<end)
    }

    func setRaw(_ path: [String], rawValue: String) {
        let schemaKey = ConfigSchema.key(at: path)
        mutate { editor in
            try editor.set(
                path: path, rawValue: rawValue,
                comment: schemaKey?.doc,
                tableComment: ConfigSchema.tableDoc(schemaKey?.tablePath ?? Array(path.dropLast()))
            )
        }
    }

    static let defaultRule = ConfigRule(
        when: RuleWhen(power: "battery"),
        hide: ["cpu", "ram"]
    )

    func addRule(_ rule: ConfigRule = defaultRule) {
        mutate { editor in
            try editor.appendArrayTable(
                name: "rules",
                fields: ConfigRules.fields(for: rule),
                tableComment: ConfigSchema.tableDoc(["rules"])
            )
        }
    }

    func updateRule(at index: Int, _ rule: ConfigRule) {
        guard index >= 0, index < rules.count else { return }
        let whenPath = ["rules", String(index), "when"]
        mutate { editor in
            try editor.set(
                path: whenPath, rawValue: ConfigRules.inlineWhen(rule.when),
                comment: "all keys must match", tableComment: nil
            )
            if rule.hide.isEmpty {
                try editor.remove(path: ["rules", String(index), "hide"])
            } else {
                try editor.set(
                    path: ["rules", String(index), "hide"],
                    rawValue: TOMLScalar.stringArray(rule.hide),
                    comment: "modules to hide", tableComment: nil
                )
            }
            if rule.show.isEmpty {
                try editor.remove(path: ["rules", String(index), "show"])
            } else {
                try editor.set(
                    path: ["rules", String(index), "show"],
                    rawValue: TOMLScalar.stringArray(rule.show),
                    comment: "modules to show", tableComment: nil
                )
            }
        }
    }

    func removeRule(at index: Int) {
        mutate { editor in
            try editor.removeArrayTableElement(name: "rules", index: index)
        }
    }
}
