import Foundation
import Testing
@testable import Rebar

private func initTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "rebar-init-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func readFile(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

@Test func initRenderIsValidDefaultConfigWithDocs() throws {
    let text = ConfigInit.render()
    #expect(try ConfigLoader.decode(text) == Config())
    #expect(text.hasPrefix("# rebar config"))
    for key in ConfigSchema.keys where !key.legacy {
        if key.section == .themeToken || key.defaultValue == nil {
            #expect(text.contains(key.name), "init missing key \(key.path)")
            #expect(text.contains(key.doc), "init missing doc for \(key.path)")
        } else if let value = key.defaultValue {
            let line = "\(key.name) = \(ConfigTOML.value(value))"
            #expect(text.contains(line), "init missing default for \(key.path)")
            #expect(text.contains(key.doc), "init missing doc for \(key.path)")
        }
    }
    #expect(!text.contains("pill_bg_hover"))
}

@Test func initMissingConfigUsesDefaultsAndWritesNothing() throws {
    let dir = try initTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "nested/config.toml")
    #expect(try ConfigLoader.load(path: url) == Config())
    #expect(!FileManager.default.fileExists(atPath: url.path))
    #expect(!FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
}

@Test func initWritesConfigAndCreatesParentDirectories() throws {
    let dir = try initTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "nested/rebar/config.toml")
    let outcome = try ConfigInit.install(at: url, force: false)
    #expect(outcome == .created)
    #expect(try readFile(url) == ConfigInit.render())
    #expect(try ConfigLoader.load(path: url) == Config())
}

@Test func initRefusesExistingFileWithoutForce() throws {
    let dir = try initTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let original = "version = 1\n[bar]\nheight = 30\n"
    try original.write(to: url, atomically: true, encoding: .utf8)

    do {
        _ = try ConfigInit.install(at: url, force: false)
        Issue.record("expected init to refuse an existing config")
    } catch {
        #expect(error as? ConfigInitError == .exists(url.path))
    }
    #expect(try readFile(url) == original)
    #expect(!FileManager.default.fileExists(atPath: url.path + ".bak"))
}

@Test func initForceBacksUpExistingFile() throws {
    let dir = try initTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let backup = URL(fileURLWithPath: url.path + ".bak")
    let original = "version = 1\n[bar]\nheight = 30\n"
    try original.write(to: url, atomically: true, encoding: .utf8)
    try "stale backup".write(to: backup, atomically: true, encoding: .utf8)

    let outcome = try ConfigInit.install(at: url, force: true)
    #expect(outcome == .replaced(backup: backup))
    #expect(try readFile(backup) == original)
    #expect(try readFile(url) == ConfigInit.render())
}

@Test func initCommandHandlesForceHelpAndArguments() throws {
    let dir = try initTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let backup = URL(fileURLWithPath: url.path + ".bak")

    #expect(InitCommand.run([], configURL: url, displayPath: url.path) == 0)
    let generated = try readFile(url)
    #expect(generated == ConfigInit.render())

    // Second run refuses and leaves the file untouched.
    #expect(InitCommand.run([], configURL: url, displayPath: url.path) == 1)
    #expect(try readFile(url) == generated)

    let edited = "version = 1\n[bar]\nheight = 31\n"
    try edited.write(to: url, atomically: true, encoding: .utf8)
    #expect(InitCommand.run(["--force"], configURL: url, displayPath: url.path) == 0)
    #expect(try readFile(url) == ConfigInit.render())
    #expect(try readFile(backup) == edited)

    #expect(InitCommand.run(["--bogus"], configURL: url, displayPath: url.path) == 2)
    #expect(InitCommand.run(["--help"], configURL: url, displayPath: url.path) == 0)
}
