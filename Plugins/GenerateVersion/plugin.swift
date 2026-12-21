import Foundation
import PackagePlugin

/// Generates `RebarVersion.swift` from the checked-out git tag. Reads `.git` directly
/// (loose refs + packed-refs) so the build never spawns `git`; falls back to the
/// release version when the checkout has no reachable tag.
@main
struct GenerateVersionPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        let tag = GitTag.current(in: context.package.directory)
        let generated = context.pluginWorkDirectory.appending("RebarVersion.swift")
        let source = """
        enum RebarBuildVersion {
            static let tag: String? = \(tag.map(quoted) ?? "nil")
        }
        """
        let script = context.pluginWorkDirectory.appending("write-version.sh")
        try Data(("printf '%s' " + shellQuoted(source) + " > " + shellQuoted(generated.string) + "\n").utf8)
            .write(to: URL(fileURLWithPath: script.string))
        return [
            .prebuildCommand(
                displayName: "Generate version from git tag",
                executable: Path("/bin/sh"),
                arguments: [script.string],
                outputFilesDirectory: context.pluginWorkDirectory
            ),
        ]
    }

    private func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private enum GitTag {
    static func current(in packageDirectory: Path) -> String? {
        guard let gitDir = resolveGitDir(packageDirectory) else { return nil }
        guard let head = read(gitDir.appending("HEAD"))?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let headRef: String?
        let headSHA: String?
        if head.hasPrefix("ref: ") {
            let ref = String(head.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
            headRef = ref
            headSHA = resolveRef(ref, in: gitDir)
        } else {
            headRef = nil
            headSHA = head
        }
        if let headRef, headRef.hasPrefix("refs/tags/") {
            return String(headRef.dropFirst("refs/tags/".count))
        }
        let packed = packedRefs(in: gitDir)
        var tags: [String: String] = [:]
        for (name, sha) in packed where name.hasPrefix("refs/tags/") && !name.hasSuffix("^{}") {
            tags[String(name.dropFirst("refs/tags/".count))] = sha
        }
        for (name, sha) in packed where name.hasPrefix("refs/tags/") && name.hasSuffix("^{}") {
            tags[String(name.dropFirst("refs/tags/".count).dropLast(3))] = sha
        }
        let tagsDir = gitDir.appending("refs").appending("tags")
        if let enumerator = FileManager.default.enumerator(atPath: tagsDir.string) {
            for case let relative as String in enumerator {
                var isDir: ObjCBool = false
                let full = tagsDir.appending(relative).string
                guard FileManager.default.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue else { continue }
                guard let sha = read(Path(full))?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
                let tagName = relative
                let peeled = peelTag(sha, in: gitDir) ?? sha
                tags[tagName] = peeled
            }
        }
        guard let headSHA else { return nil }
        let matches = tags.filter { $0.value == headSHA }.map(\.key).sorted()
        return matches.last
    }

    private static func resolveGitDir(_ packageDirectory: Path) -> Path? {
        let dotGit = packageDirectory.appending(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.string, isDirectory: &isDir) else { return nil }
        if isDir.boolValue { return dotGit }
        guard let text = read(dotGit)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.hasPrefix("gitdir:") else { return nil }
        let raw = String(text.dropFirst("gitdir:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.hasPrefix("/") ? Path(raw) : packageDirectory.appending(raw)
    }

    private static func resolveRef(_ ref: String, in gitDir: Path) -> String? {
        if let value = read(gitDir.appending(ref))?.trimmingCharacters(in: .whitespacesAndNewlines) {
            return peelTag(value, in: gitDir) ?? value
        }
        return packedRefs(in: gitDir)[ref].map { peelTag($0, in: gitDir) ?? $0 }
    }

    private static func peelTag(_ object: String, in gitDir: Path) -> String? {
        let tagFile = gitDir.appending("objects").appending(String(object.prefix(2))).appending(String(object.dropFirst(2)))
        guard let text = read(tagFile) else { return nil }
        // Loose annotated tag object: first line is `object <sha>`.
        guard let first = text.split(separator: "\n").first, first.hasPrefix("object ") else { return nil }
        return String(first.dropFirst("object ".count)).trimmingCharacters(in: .whitespaces)
    }

    private static func packedRefs(in gitDir: Path) -> [String: String] {
        guard let text = read(gitDir.appending("packed-refs")) else { return [:] }
        var result: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard !line.hasPrefix("#"), !line.hasPrefix("^") else { continue }
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2 { result[parts[1]] = parts[0] }
        }
        return result
    }

    private static func read(_ path: Path) -> String? {
        try? String(contentsOfFile: path.string, encoding: .utf8)
    }
}
