import Darwin
import Foundation

/// Thin wrapper around `/bin/launchctl` for `rebar service`.
/// CLI-only: the bar itself never spawns processes (AGENTS.md hard limits).
enum LaunchCtl {
    static let executablePath = "/bin/launchctl"

    struct Result: Sendable, Equatable {
        var status: Int32
        var output: String
    }

    static var domainTarget: String {
        "gui/\(getuid())"
    }

    /// Job target. Always address the single job (`gui/<uid>/<label>`), never the whole
    /// `gui/<uid>` domain: `launchctl bootout gui/<uid>` would tear down every agent in the
    /// user's GUI session.
    static var serviceTarget: String {
        "gui/\(getuid())/\(ServiceCommand.label)"
    }

    /// Runs launchctl synchronously with stdout+stderr captured (not echoed).
    static func run(_ arguments: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return Result(status: -1, output: error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Result(status: process.terminationStatus, output: text)
    }
}
