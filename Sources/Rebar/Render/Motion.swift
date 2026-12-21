import QuartzCore

/// rebar's only motion (SPEC decision 31): newly appearing pills fade in once over 0.15 s.
/// State changes are instant; nothing loops, so idle CPU stays at zero.
extension BarRenderer {
    static let appearFade: CABasicAnimation = {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.15
        return fade
    }()
}
