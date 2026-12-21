import Foundation

/// Version shown by `rebar --version` and `--help`. `RebarBuildVersion` is generated at
/// build time from the git tag (see `Plugins/GenerateVersion`); the fallback keeps local
/// untagged builds working.
enum BuildVersion {
    static let fallback = "0.1.0"
    static var tag: String? { RebarBuildVersion.tag }
    static var display: String { tag ?? fallback }
    static var line: String { "rebar \(display)" }
}
