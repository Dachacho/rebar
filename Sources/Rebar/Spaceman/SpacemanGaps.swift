import Foundation

/// Read-only view of spaceman's `[settings.gaps]` (SPEC §14.2 settings sync, decision 11).
///
/// Path resolution and defaults come from anomalyco/spaceman `src/config/paths.rs:38-42`
/// (`SPACEMAN_CONFIG` else `~/Library/Application Support/Spaceman/config.toml`) and
/// `docs/configuration.md:60-66` / `src/config.rs:204-226` (`top`/`outer` default to 0;
/// `top` overrides `outer` per edge). rebar only ever reads this file.
struct SpacemanGaps: Sendable, Equatable {
    var inner: Double?
    var outer: Double?
    var top: Double?

    /// Effective top edge: explicit `top`, else `outer`, else spaceman's default 0.
    var resolvedTop: Double { top ?? outer ?? 0 }
}

enum SpacemanGapsReader {
    /// Parses a spaceman config source. Returns nil for invalid TOML, otherwise the gaps
    /// table (missing keys stay nil; `resolvedTop` applies the defaults).
    static func parse(_ source: String) -> SpacemanGaps? {
        guard let root = try? TOMLParser.parse(source) else { return nil }
        let gaps = root["settings"]?["gaps"]
        return SpacemanGaps(
            inner: number(gaps?["inner"]),
            outer: number(gaps?["outer"]),
            top: number(gaps?["top"])
        )
    }

    /// Reads and parses spaceman's config without writing it. Missing/unreadable → nil.
    static func read(at url: URL) -> SpacemanGaps? {
        guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parse(source)
    }

    /// The one-line bar error badge warning when `gaps.top < bar.height`; nil when clear.
    /// The key lets the bar show the same condition once per (gap, height) pair.
    static func warning(gaps: SpacemanGaps?, barHeight: Double) -> (key: String, text: String)? {
        guard let gaps, barHeight.isFinite, barHeight > 0, gaps.resolvedTop < barHeight else { return nil }
        let top = CLIConstants.compact(gaps.resolvedTop)
        let height = CLIConstants.compact(barHeight)
        return (
            key: "\(top)/\(height)",
            text: "spaceman gaps.top \(top) < bar \(height)"
        )
    }

    private static func number(_ value: TOMLValue?) -> Double? {
        guard let value else { return nil }
        switch value.kind {
        case .integer(let number): return Double(number)
        case .float(let number): return number.isFinite ? number : nil
        default: return nil
        }
    }
}
