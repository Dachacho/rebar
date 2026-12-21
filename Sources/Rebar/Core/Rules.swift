import Foundation

/// Facts a rule's `when` table is matched against for one display frame (SPEC §14.8).
struct RuleFacts: Sendable, Equatable {
    var power: PowerCondition?
    var display: DisplayCondition?
    var app: String?
    var privacy: Bool
}

extension RuleCondition {
    /// Every key that is set in `when` must match; unset keys are wildcards.
    func matches(_ facts: RuleFacts) -> Bool {
        if let power, facts.power != power { return false }
        if let display, facts.display != display { return false }
        if let app, facts.app != app { return false }
        if let privacy, facts.privacy != privacy { return false }
        return true
    }
}

/// Rule evaluation: rules run in declaration order, and each matching rule's `hide` / `show`
/// overwrites earlier visibility decisions for those module names. Modules not mentioned
/// remain visible. Nothing here polls: it is called only when the bar renders a new state.
enum RuleEngine {
    static func visibility(rules: [Rule], facts: RuleFacts) -> [String: Bool] {
        var overrides: [String: Bool] = [:]
        for rule in rules where rule.when.matches(facts) {
            for name in rule.hide { overrides[name] = false }
            for name in rule.show { overrides[name] = true }
        }
        return overrides
    }

    static func facts(for context: ModuleContext) -> RuleFacts {
        let power: PowerCondition?
        if let battery = context.state.battery {
            power = battery.isOnAC ? .ac : .battery
        } else {
            power = nil
        }
        return RuleFacts(
            power: power,
            display: context.display.isBuiltin ? .builtin : .external,
            app: context.state.frontApp?.bundleID,
            privacy: context.state.privacyMode
        )
    }
}
