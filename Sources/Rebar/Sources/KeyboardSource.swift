import Carbon
import Foundation

/// Keyboard input source monitor (SPEC §14.6).
///
/// Uses Carbon's public `TISCopyCurrentKeyboardInputSource` and the distributed
/// notifications `kTISNotifySelectedKeyboardInputSourceChanged` /
/// `kTISNotifyEnabledKeyboardInputSourcesChanged` (`Carbon/HIToolbox/TextInputSources.h`,
/// lines 787–799 and 1078–1104). Reads happen on a utility queue.
@MainActor
final class KeyboardSource {
    private let queue = DispatchQueue(label: "com.rebar.keyboard.read", qos: .utility)
    private var onChange: (@MainActor (KeyboardInfo?) -> Void)?
    private var isStarted = false
    private var notificationTokens: [NSObjectProtocol] = []
    private var hasPublished = false
    private var lastPublished: KeyboardInfo?

    init() {}

    func start(onChange: @escaping @MainActor (KeyboardInfo?) -> Void) {
        stop()
        self.onChange = onChange
        isStarted = true
        hasPublished = false
        lastPublished = nil
        registerNotifications()
        refresh()
    }

    func stop() {
        isStarted = false
        let center = DistributedNotificationCenter.default()
        for token in notificationTokens {
            center.removeObserver(token)
        }
        notificationTokens.removeAll()
        onChange = nil
    }

    private func registerNotifications() {
        let center = DistributedNotificationCenter.default()
        let names = [
            kTISNotifySelectedKeyboardInputSourceChanged as String,
            kTISNotifyEnabledKeyboardInputSourcesChanged as String,
        ]
        for name in names {
            let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refresh()
                }
            }
            notificationTokens.append(token)
        }
    }

    private func refresh() {
        guard isStarted else { return }
        queue.async { [weak self] in
            let info = KeyboardSource.readCurrent()
            Task { @MainActor [weak self] in
                self?.publish(info)
            }
        }
    }

    private func publish(_ info: KeyboardInfo?) {
        guard isStarted else { return }
        if hasPublished && lastPublished == info { return }
        hasPublished = true
        lastPublished = info
        onChange?(info)
    }

    // MARK: - Reading TIS

    nonisolated static func readCurrent() -> KeyboardInfo? {
        guard let raw = TISCopyCurrentKeyboardInputSource() else { return nil }
        let source = raw.takeRetainedValue()
        let id = propertyString(source, kTISPropertyInputSourceID) ?? ""
        let name = propertyString(source, kTISPropertyLocalizedName) ?? ""
        let languages = propertyArray(source, kTISPropertyInputSourceLanguages) ?? []
        guard !name.isEmpty || !id.isEmpty else { return nil }
        let short = shortName(name: name, sourceID: id, languages: languages)
        let enabled = enabledSourceCount() ?? 1
        return KeyboardInfo(shortName: short, name: name, enabledCount: max(enabled, 1))
    }

    private nonisolated static func propertyString(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        let value = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue()
        return value as String
    }

    private nonisolated static func propertyArray(_ source: TISInputSource, _ key: CFString) -> [String]? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        let value = Unmanaged<CFArray>.fromOpaque(pointer).takeUnretainedValue()
        return value as? [String]
    }

    private nonisolated static func enabledSourceCount() -> Int? {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsEnabled as String: true,
        ]
        guard let raw = TISCreateInputSourceList(filter as CFDictionary, false) else { return nil }
        let list = raw.takeRetainedValue()
        return CFArrayGetCount(list)
    }

    /// `US`, `ABC`, `RU`: short display name, then an uppercase layout-id suffix,
    /// then the first language code, then a 3-letter fallback (decision 42).
    nonisolated static func shortName(name: String, sourceID: String, languages: [String]) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = trimmed.uppercased()
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: " ", with: "")
        if compact.count >= 2, compact.count <= 3,
           compact.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return compact
        }
        if let suffix = sourceID.split(separator: ".").last.map(String.init),
           suffix.count >= 2, suffix.count <= 4,
           suffix.allSatisfy({ $0.isASCII && $0.isLetter && $0.isUppercase }) {
            return suffix
        }
        if let language = languages.first {
            let code = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? language
            let upper = code.uppercased()
            if upper.count >= 2, upper.count <= 3,
               upper.allSatisfy({ $0.isASCII && $0.isLetter }) {
                return upper
            }
        }
        let upper = trimmed.uppercased()
        return upper.isEmpty ? "" : String(upper.prefix(3))
    }
}
