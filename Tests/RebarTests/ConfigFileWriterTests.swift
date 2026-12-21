import Darwin
import Foundation
import Testing
@testable import Rebar

private func makeWriterDirectory() throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "rebar-writer-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func fileMode(_ url: URL) throws -> mode_t {
    var info = stat()
    guard stat(url.path, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
    return info.st_mode & 0o7777
}

@Test func configWriterFollowsSymlinkTargetAndKeepsPermissions() throws {
    let dir = try makeWriterDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let target = dir.appending(path: "config.toml")
    let link = dir.appending(path: "config-link.toml")
    try "version = 1\n# old\n".write(to: target, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

    try ConfigFileWriter.write("version = 1\n# new\n", to: link)

    let destination = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
    #expect(destination == target.path)
    #expect(try String(contentsOf: target, encoding: .utf8) == "version = 1\n# new\n")
    #expect(try String(contentsOf: link, encoding: .utf8) == "version = 1\n# new\n")
    #expect(try fileMode(target) == 0o600)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter {
        $0.hasPrefix(".rebar-config-")
    }
    #expect(leftovers.isEmpty)
}

@Test func configWriterResolvesRelativeSymlinkAndPreservesMode() throws {
    let dir = try makeWriterDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let nested = dir.appendingPathComponent("dotfiles", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    let target = nested.appending(path: "rebar.toml")
    try "version = 1\n".write(to: target, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
    let link = dir.appending(path: "config.toml")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "dotfiles/rebar.toml")

    try ConfigFileWriter.write("version = 1\n[bar]\nheight = 30\n", to: link)
    #expect(try String(contentsOf: target, encoding: .utf8) == "version = 1\n[bar]\nheight = 30\n")
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == "dotfiles/rebar.toml")
    #expect(try fileMode(target) == 0o640)
}

@Test func configWriterCreatesMissingFileAndDirectories() throws {
    let dir = try makeWriterDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let target = dir.appending(path: "nested/rebar/config.toml")
    try ConfigFileWriter.write("version = 1\n", to: target)
    #expect(try String(contentsOf: target, encoding: .utf8) == "version = 1\n")
    #expect(try fileMode(target) == 0o644)
}

@Test func editorWriteRoundTripThroughSymlinkKeepsComments() throws {
    let dir = try makeWriterDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let target = dir.appending(path: "dotfiles.toml")
    let link = dir.appending(path: "config.toml")
    let original = "version = 1\n\n# keep this\n[bar]\nheight = 28  # note\n"
    try original.write(to: target, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

    var editor = FormatPreservingEditor(source: original)
    try editor.set(path: ["bar", "height"], rawValue: "32")
    try ConfigFileWriter.write(editor.source, to: link)

    #expect(try String(contentsOf: target, encoding: .utf8)
        == "version = 1\n\n# keep this\n[bar]\nheight = 32  # note\n")
    #expect(try ConfigLoader.load(path: link).bar.height == 32)
}
