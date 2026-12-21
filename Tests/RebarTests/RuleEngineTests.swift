import Foundation
import Testing
@testable import Rebar

private let builtinDisplay = DisplayInfo(uuid: "D1", name: "Built-in", isMain: true, isBuiltin: true)
private let externalDisplay = DisplayInfo(uuid: "D2", name: "External", isMain: false, isBuiltin: false)
private let ruleDate = Date(timeIntervalSince1970: 1_700_000_000)

@MainActor
private func ruleContext(
    config: Config = Config(),
    state: BarState = BarState(),
    display: DisplayInfo = builtinDisplay
) -> ModuleContext {
    ModuleContext(
        config: config,
        resolved: config.resolve(),
        state: state,
        now: ruleDate,
        appearance: .dark,
        display: display
    )
}

private let sampleFacts = RuleFacts(
    power: .battery,
    display: .builtin,
    app: "com.apple.Safari",
    privacy: false
)

@Test func ruleConditionRequiresEverySetKeyToMatch() {
    #expect(RuleCondition(power: .battery).matches(sampleFacts))
    #expect(!RuleCondition(power: .ac).matches(sampleFacts))
    #expect(RuleCondition(display: .builtin).matches(sampleFacts))
    #expect(!RuleCondition(display: .external).matches(sampleFacts))
    #expect(RuleCondition(app: "com.apple.Safari").matches(sampleFacts))
    #expect(!RuleCondition(app: "com.apple.Mail").matches(sampleFacts))
    #expect(RuleCondition(privacy: false).matches(sampleFacts))
    #expect(!RuleCondition(privacy: true).matches(sampleFacts))

    let all = RuleCondition(power: .battery, display: .builtin, app: "com.apple.Safari", privacy: false)
    #expect(all.matches(sampleFacts))
    var mismatched = sampleFacts
    mismatched.display = .external
    #expect(!all.matches(mismatched))

    // An empty `when` table matches everything.
    #expect(RuleCondition().matches(sampleFacts))
    #expect(RuleCondition().matches(RuleFacts(power: nil, display: nil, app: nil, privacy: true)))
}

@Test func ruleEngineEvaluatesInOrderAndLastMatchWins() {
    let rules = [
        Rule(when: RuleCondition(power: .battery), hide: ["cpu", "ram"]),
        Rule(when: RuleCondition(display: .builtin), hide: ["clock"], show: ["ram"]),
        Rule(when: RuleCondition(app: "com.apple.Safari"), hide: ["custom.agent"]),
        Rule(when: RuleCondition(privacy: true), hide: ["now_playing"]),
    ]
    let visibility = RuleEngine.visibility(rules: rules, facts: sampleFacts)
    #expect(visibility == ["cpu": false, "ram": true, "clock": false, "custom.agent": false])

    // A later rule can hide something an earlier rule showed, and vice versa.
    let overrides = [
        Rule(when: RuleCondition(), show: ["cpu"]),
        Rule(when: RuleCondition(power: .battery), hide: ["cpu"]),
        Rule(when: RuleCondition(display: .builtin), show: ["cpu"]),
    ]
    #expect(RuleEngine.visibility(rules: overrides, facts: sampleFacts) == ["cpu": true])

    // Non-matching rules leave everything untouched.
    let notMatching = [
        Rule(when: RuleCondition(power: .battery), hide: ["cpu"]),
        Rule(when: RuleCondition(power: .ac), show: ["cpu"]),
    ]
    #expect(RuleEngine.visibility(rules: notMatching, facts: sampleFacts) == ["cpu": false])
    #expect(RuleEngine.visibility(rules: [], facts: sampleFacts).isEmpty)
}

@Test @MainActor func ruleFactsUsePowerDisplayFrontAppAndPrivacyState() {
    var state = BarState()
    #expect(RuleEngine.facts(for: ruleContext(state: state)) == RuleFacts(
        power: nil, display: .builtin, app: nil, privacy: false
    ))
    state.battery = BatteryInfo(percent: 50, isPresent: true, isCharging: false, isOnAC: false)
    state.frontApp = FrontAppInfo(name: "Safari", bundleID: "com.apple.Safari", pid: 42)
    state.privacyMode = true
    let facts = RuleEngine.facts(for: ruleContext(state: state, display: externalDisplay))
    #expect(facts == RuleFacts(
        power: .battery, display: .external, app: "com.apple.Safari", privacy: true
    ))
    state.battery?.isOnAC = true
    #expect(RuleEngine.facts(for: ruleContext(state: state)).power == .ac)
}

@Test @MainActor func sectionBuilderAppliesRulesPerDisplayAndKeepsOrder() throws {
    var config = Config()
    config.rules = [
        Rule(when: RuleCondition(power: .battery), hide: ["cpu"]),
        Rule(when: RuleCondition(display: .builtin), hide: ["clock"]),
        Rule(when: RuleCondition(app: "com.apple.Safari"), hide: ["front_app"]),
    ]
    config.layout = LayoutConfig(
        left: [.module("cpu"), .module("clock"), .module("separator")],
        center: [],
        right: [.module("front_app"), .module("spacer")]
    )
    var state = BarState()
    state.battery = BatteryInfo(percent: 50, isPresent: true, isCharging: false, isOnAC: false)
    state.cpuPercent = 12
    state.frontApp = FrontAppInfo(name: "Safari", bundleID: "com.apple.Safari", pid: 42)

    let builtin = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state, display: builtinDisplay))
    #expect(builtin.left.map(\.key) == ["separator"])
    #expect(builtin.right.map(\.key) == ["spacer"])

    // Same state on an external display: the `display = "builtin"` rule does not match,
    // so clock returns; cpu and front_app stay hidden by the power/app rules.
    let external = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state, display: externalDisplay))
    #expect(external.left.map(\.key) == ["clock", "separator"])
    #expect(external.right.map(\.key) == ["spacer"])

    // Charging on AC restores cpu; left order still follows the layout.
    state.battery?.isOnAC = true
    let charging = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state, display: externalDisplay))
    #expect(charging.left.map(\.key) == ["cpu", "clock", "separator"])
}

@Test @MainActor func sectionBuilderFiltersGroupedPillsAndCustomNames() throws {
    var config = Config()
    config.layout = LayoutConfig(left: [.group(["cpu", "ram"]), .module("custom.agent")], center: [], right: [])
    config.modules.custom["agent"] = CustomModuleConfig()
    config.rules = [Rule(when: RuleCondition(), hide: ["cpu", "custom.agent"])]
    var state = BarState()
    state.cpuPercent = 12
    state.ramPercent = 34
    state.customModules["agent"] = CustomModuleValue(text: "3 jobs")

    let sections = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state))
    try #require(sections.left.count == 1)
    #expect(sections.left[0].key == "cpu|ram")
    try #require(sections.left[0].elements.count == 1)
    guard case .text(let text, _, _) = sections.left[0].elements[0].content else {
        Issue.record("expected ram text")
        return
    }
    #expect(text.contains("RAM"))

    // Without the rule, both the grouped pill and the custom module render in order.
    config.rules = []
    let visible = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state))
    #expect(visible.left.map(\.key) == ["cpu|ram", "custom.agent"])
}

@Test @MainActor func sectionBuilderAddsPrivacyIndicatorAtStartOfRightSection() throws {
    var config = Config()
    config.layout = LayoutConfig(left: [.module("separator")], center: [], right: [.module("spacer")])
    var state = BarState()
    state.privacyMode = true
    let context = ruleContext(config: config, state: state)
    let sections = SectionBuilder.build(layout: config.layout, context: context)
    #expect(sections.right.map(\.key) == [SectionBuilder.privacyIndicatorKey, "spacer"])
    let indicator = try #require(sections.right.first)
    #expect(indicator.elements == [
        RenderElement(.symbol("eye.slash", size: context.bar.iconSize, color: context.tokens.textFaint)),
    ])

    state.privacyMode = false
    let off = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state))
    #expect(!off.right.contains { $0.key == SectionBuilder.privacyIndicatorKey })
}

@Test @MainActor func privacyRuleMatchesOnlyWhenPrivacyModeIsOn() throws {
    var config = Config()
    config.layout = LayoutConfig(left: [.module("separator")], center: [], right: [.module("spacer")])
    config.rules = [Rule(when: RuleCondition(privacy: true), hide: ["separator"])]
    var state = BarState()
    #expect(SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state)).left.count == 1)
    state.privacyMode = true
    let sections = SectionBuilder.build(layout: config.layout, context: ruleContext(config: config, state: state))
    #expect(sections.left.isEmpty)
    #expect(sections.right.first?.key == SectionBuilder.privacyIndicatorKey)
}

@Test @MainActor func hiddenModulesPreserveBarEdgesAndGaps() throws {
    var config = Config()
    config.rules = [Rule(when: RuleCondition(), hide: ["cpu"])]
    config.layout = LayoutConfig(
        left: [.module("cpu"), .module("separator")],
        center: [],
        right: [.module("spacer")]
    )
    var state = BarState()
    state.cpuPercent = 10
    let context = ruleContext(config: config, state: state)
    let sections = SectionBuilder.build(layout: config.layout, context: context)
    let text = TextRenderer()
    let laidOut = BarLayout.layoutBar(
        sections: sections,
        errorBadge: nil,
        bar: context.bar,
        pill: context.resolved.pill,
        resolved: context.resolved,
        geometry: BarScreenGeometry(width: 800, auxTopLeftMaxX: nil, auxTopRightMinX: nil),
        text: text
    )
    let left = try #require(laidOut.first { $0.model.key == "separator" })
    let right = try #require(laidOut.first { $0.model.key == "spacer" })
    #expect(abs(Double(left.frame.minX) - context.bar.padding) < 0.001)
    #expect(abs(Double(right.frame.maxX) - (800 - context.bar.padding)) < 0.001)
}
