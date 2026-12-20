import Foundation
import Testing
@testable import Rebar

private func makeStoreDirectory() throws -> URL {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "rebar-config-store-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
private func waitForMainQueue(_ seconds: TimeInterval) async throws {
    try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}

@MainActor
@Test func configStoreMissingFileUsesDefaults() throws {
    let dir = try makeStoreDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ConfigStore(path: dir.appending(path: "config.toml"))

    #expect(store.config == Config())
    #expect(store.resolved == Config().resolve())
    #expect(store.error == nil)
    #expect(store.reload() == false)
}

@MainActor
@Test func configStoreInvalidInitUsesDefaultsAndKeepsError() throws {
    let dir = try makeStoreDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    try "version = 1\nnot_a_real_key = true\n".write(to: url, atomically: true, encoding: .utf8)

    let store = ConfigStore(path: url)
    #expect(store.config == Config())
    #expect(store.resolved == Config().resolve())
    #expect(store.error != nil)
}

@MainActor
@Test func configStoreReloadKeepsLastValidConfigOnError() throws {
    let dir = try makeStoreDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let store = ConfigStore(path: url)
    var changeCount = 0
    store.onChange = { changeCount += 1 }

    try "version = 1\n[modules.clock]\nformat = \"%H.%M\"\n".write(to: url, atomically: true, encoding: .utf8)
    #expect(store.reload() == true)
    #expect(store.error == nil)
    #expect(store.config.modules.clock.format == "%H.%M")
    #expect(changeCount == 1)
    let valid = store.config

    // Same content again: no change, no callback.
    #expect(store.reload() == false)
    #expect(changeCount == 1)

    // Invalid content: last valid config stays live, error published, callback fires.
    try "version = 1\nbogus = 1\n".write(to: url, atomically: true, encoding: .utf8)
    #expect(store.reload() == false)
    #expect(store.config == valid)
    #expect(store.resolved == valid.resolve())
    #expect(store.error != nil)
    #expect(changeCount == 2)

    // Same invalid content: error unchanged, no callback.
    #expect(store.reload() == false)
    #expect(changeCount == 2)

    // Valid but unchanged content: clears the error, reports no config change.
    try "version = 1\n[modules.clock]\nformat = \"%H.%M\"\n".write(to: url, atomically: true, encoding: .utf8)
    #expect(store.reload() == false)
    #expect(store.error == nil)
    #expect(store.config == valid)
    #expect(changeCount == 3)

    // Valid new content: updates config and resolved.
    try "version = 1\n[modules.clock]\nformat = \"%H.%M:%S\"\n".write(to: url, atomically: true, encoding: .utf8)
    #expect(store.reload() == true)
    #expect(store.error == nil)
    #expect(store.config.modules.clock.format == "%H.%M:%S")
    #expect(changeCount == 4)

    // Missing file: falls back to defaults.
    try FileManager.default.removeItem(at: url)
    #expect(store.reload() == true)
    #expect(store.config == Config())
    #expect(store.error == nil)
    #expect(changeCount == 5)
}

@MainActor
@Test func configStoreWatchingReloadsOnSave() async throws {
    let dir = try makeStoreDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appending(path: "config.toml")
    let store = ConfigStore(path: url)
    store.startWatching()
    defer { store.stopWatching() }
    try await waitForMainQueue(0.1)

    try "version = 1\n[modules.clock]\nformat = \"%H.%M\"\n".write(to: url, atomically: true, encoding: .utf8)
    try await waitForMainQueue(0.6)
    #expect(store.config.modules.clock.format == "%H.%M")
    #expect(store.error == nil)

    try "version = 1\nbogus = 1\n".write(to: url, atomically: true, encoding: .utf8)
    try await waitForMainQueue(0.6)
    #expect(store.config.modules.clock.format == "%H.%M")
    #expect(store.error != nil)
}
