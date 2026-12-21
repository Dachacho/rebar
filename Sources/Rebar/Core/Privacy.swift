import Foundation

/// Manual privacy mode state and actions (SPEC §14.8).
enum PrivacyAction: String, Sendable, Equatable, CaseIterable {
    case on
    case off
    case toggle
    /// Reads the state without changing it.
    case status
}

struct PrivacyState: Sendable, Equatable {
    private(set) var isEnabled = false

    @discardableResult
    mutating func apply(_ action: PrivacyAction) -> Bool {
        switch action {
        case .on: isEnabled = true
        case .off: isEnabled = false
        case .toggle: isEnabled.toggle()
        case .status: break
        }
        return isEnabled
    }
}
