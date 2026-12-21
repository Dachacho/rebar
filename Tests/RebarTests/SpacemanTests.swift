import Darwin
import Foundation
import Testing

@testable import Rebar

// MARK: - Fixtures

private let spacemanStateFixture = """
{
  "active": [["Main", 3]],
  "slots": [
    [{"id": 168, "weight": 50000, "binding": {"state": "bound", "app": {"pid": 100, "launched_at": 1000}, "window_id": 1}}],
    [{"id": 169, "binding": {"state": "unbound"}}],
    [],
    [
      {"id": 170, "binding": {"state": "bound", "app": {"pid": 200, "launched_at": 2000}, "window_id": 2}},
      {"id": 171, "binding": {"state": "bound", "app": {"pid": 201, "launched_at": 2001}, "window_id": 3}}
    ],
    [], [], [], [], [],
    [{"id": 172, "binding": {"state": "bound", "app": {"pid": 300, "launched_at": 3000}, "window_id": 4}}]
  ],
  "floating": [
    [{"app": {"pid": 500, "launched_at": 5000}, "window_id": 9}, 2],
    [{"app": {"pid": 501, "launched_at": 5001}, "window_id": 10}, 3],
    [{"pid": 502, "launched_at": 5002}, "4"]
  ]
}
"""

private let spacemanDebugFixture = """
{
  "active_workspaces": [3],
  "frontmost": {"app": {"pid": 96674, "launched_at": 1797800099489}},
  "displays": [
    {"id": "11111111-2222-3333-4444-555555555555", "name": "Built-in Retina Display", "workspace": 3},
    {"id": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", "name": "External", "workspace": "10"}
  ],
  "tiles": [
    {"workspace": 3, "window": {"app": {"pid": 96674, "launched_at": 1797800099489}, "window_id": 8564}},
    {"workspace": 1, "window": {"app": {"pid": 111, "launched_at": 1111}, "window_id": 1}},
    {"workspace": 1, "window": {"app": {"pid": 112, "launched_at": 1112}, "window_id": 2}},
    {"workspace": 1, "window": {"app": {"pid": 111, "launched_at": 1111}, "window_id": 3}},
    {"workspace": "B", "window": {"app": {"pid": 113, "launched_at": 1113}, "window_id": 4}}
  ],
  "floating": [
    {"workspace": 2, "window": {"app": {"pid": 3080, "launched_at": 1797611847183}, "window_id": 5555}},
    {"workspace": 2, "window": {"app": {"pid": 3080, "launched_at": 1797611847183}, "window_id": 5556}}
  ],
  "targets": {}
}
"""

private let spacemanStatusAutomatic = #"{"active_workspaces":[3],"busy":false,"last_error":null,"mode":"automatic"}"#

private func spacemanData(_ text: String) -> Data {
    Data(text.utf8)
}

private func spacemanTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "sm-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

// MARK: - Parser

@Test func snapshotParsesStateSlotsFloatingDisplaysAndStatus() throws {
    let snapshot = SpacemanParser.snapshot(
        stateJSON: spacemanData(spacemanStateFixture),
        debugJSON: spacemanData(spacemanDebugFixture),
        statusJSON: spacemanData(spacemanStatusAutomatic)
    )
    #expect(snapshot.available)
    #expect(!snapshot.paused)
    #expect(snapshot.occupied.map(\.id) == ["1", "2", "3", "4", "10"])
    #expect(snapshot.occupied.first?.apps == [WorkspaceApp(pid: 100, launchedAt: 1000)])
    #expect(snapshot.occupied[1].apps == [WorkspaceApp(pid: 500, launchedAt: 5000)])
    #expect(snapshot.occupied[2].apps == [WorkspaceApp(pid: 501, launchedAt: 5001)])
    #expect(snapshot.occupied[3].apps == [
        WorkspaceApp(pid: 200, launchedAt: 2000),
        WorkspaceApp(pid: 201, launchedAt: 2001),
        WorkspaceApp(pid: 502, launchedAt: 5002)
    ])
    #expect(snapshot.occupied[4].apps == [WorkspaceApp(pid: 300, launchedAt: 3000)])
    #expect(snapshot.displays == [
        DisplayWorkspaceStatus(displayUUID: "11111111-2222-3333-4444-555555555555", activeWorkspace: "3"),
        DisplayWorkspaceStatus(displayUUID: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE", activeWorkspace: "10")
    ])
    // State slots win over debug tiles (which also contain workspace "B").
    #expect(!snapshot.occupied.contains { $0.id == "B" })
}

@Test func snapshotPausedOnlyWhenStatusModeIsNotAutomatic() {
    let debug = spacemanData(spacemanDebugFixture)
    let paused = SpacemanParser.snapshot(
        stateJSON: nil,
        debugJSON: debug,
        statusJSON: spacemanData(#"{"active_workspaces":[2],"busy":false,"last_error":null,"mode":"paused"}"#)
    )
    #expect(paused.paused)
    let manual = SpacemanParser.snapshot(stateJSON: nil, debugJSON: debug, statusJSON: spacemanData(#"{"mode":"manual"}"#))
    #expect(manual.paused)
    let automatic = SpacemanParser.snapshot(stateJSON: nil, debugJSON: debug, statusJSON: spacemanData(spacemanStatusAutomatic))
    #expect(!automatic.paused)
    let missing = SpacemanParser.snapshot(stateJSON: nil, debugJSON: debug, statusJSON: nil)
    #expect(!missing.paused)
    #expect(missing.available)
    let malformed = SpacemanParser.snapshot(stateJSON: nil, debugJSON: debug, statusJSON: spacemanData("not json"))
    #expect(!malformed.paused)
}

@Test func snapshotUnavailableWhenDebugIsMissingOrInvalid() {
    let state = spacemanData(spacemanStateFixture)
    let status = spacemanData(spacemanStatusAutomatic)
    #expect(SpacemanParser.snapshot(stateJSON: state, debugJSON: nil, statusJSON: status) == .unavailable)
    #expect(SpacemanParser.snapshot(stateJSON: state, debugJSON: spacemanData("not json"), statusJSON: status) == .unavailable)
    #expect(SpacemanParser.snapshot(stateJSON: state, debugJSON: spacemanData("[]"), statusJSON: status) == .unavailable)
    #expect(SpacemanParser.snapshot(stateJSON: state, debugJSON: spacemanData(""), statusJSON: status) == .unavailable)
}

@Test func snapshotFallsBackToDebugTilesWhenStateIsMissingOrInvalid() throws {
    let debug = spacemanData(spacemanDebugFixture)
    let status = spacemanData(spacemanStatusAutomatic)
    let fallbacks: [Data?] = [nil, spacemanData("not json"), spacemanData("{}"), spacemanData(#"{"slots":"bad"}"#)]
    for state in fallbacks {
        let snapshot = SpacemanParser.snapshot(stateJSON: state, debugJSON: debug, statusJSON: status)
        #expect(snapshot.available)
        #expect(!snapshot.paused)
        // Natural order: numeric ids first, then named workspaces; duplicate pids collapse.
        #expect(snapshot.occupied.map(\.id) == ["1", "2", "3", "B"])
        #expect(snapshot.occupied.first?.apps == [
            WorkspaceApp(pid: 111, launchedAt: 1111),
            WorkspaceApp(pid: 112, launchedAt: 1112)
        ])
        #expect(snapshot.occupied[1].apps == [WorkspaceApp(pid: 3080, launchedAt: 1797611847183)])
        #expect(snapshot.occupied[2].apps == [WorkspaceApp(pid: 96674, launchedAt: 1797800099489)])
        #expect(snapshot.occupied[3].apps == [WorkspaceApp(pid: 113, launchedAt: 1113)])
        #expect(snapshot.displays.count == 2)
    }
    let noDisplays = SpacemanParser.snapshot(stateJSON: nil, debugJSON: spacemanData(#"{"displays":[{"id":"U","workspace":null}]}"#), statusJSON: nil)
    #expect(noDisplays.available)
    #expect(noDisplays.displays == [DisplayWorkspaceStatus(displayUUID: "U", activeWorkspace: nil)])
}

// MARK: - Client

@Test func clientReturnsPayloadAfterOkPrefix() throws {
    let dir = try spacemanTempDirectory()
    let server = try SpacemanTestServer(directory: dir) { request in
        switch request {
        case "status\n": return "ok\n{\"mode\":\"automatic\"}\n"
        case "ping\n": return "ok\npong"
        default: return "error\nunexpected request\n"
        }
    }
    defer {
        server.stop()
        try? FileManager.default.removeItem(at: dir)
    }
    #expect(SpacemanClient.send("status\n", supportDirectory: dir, timeout: 1.0) == #"{"mode":"automatic"}"#)
    #expect(SpacemanClient.send("  ping  ", supportDirectory: dir, timeout: 1.0) == "pong")
    #expect(server.recordedRequests() == ["status\n", "ping\n"])
}

@Test func clientReturnsNilOnErrorMalformedAndEmptyReplies() throws {
    let dir = try spacemanTempDirectory()
    let server = try SpacemanTestServer(directory: dir) { request in
        switch request {
        case "fail\n": return "error\nboom\n"
        case "weird\n": return "garbage"
        case "empty\n": return ""
        default: return "ok\nfine\n"
        }
    }
    defer {
        server.stop()
        try? FileManager.default.removeItem(at: dir)
    }
    #expect(SpacemanClient.send("fail", supportDirectory: dir, timeout: 1.0) == nil)
    #expect(SpacemanClient.send("weird", supportDirectory: dir, timeout: 1.0) == nil)
    #expect(SpacemanClient.send("empty", supportDirectory: dir, timeout: 1.0) == nil)
    #expect(server.recordedRequests() == ["fail\n", "weird\n", "empty\n"])
}

@Test func clientReturnsNilWhenSocketIsMissing() throws {
    let dir = try spacemanTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    #expect(SpacemanClient.send("status", supportDirectory: dir, timeout: 0.2) == nil)
}

@Test func clientTimesOutAgainstSilentServer() throws {
    let dir = try spacemanTempDirectory()
    let server = try SpacemanTestServer(directory: dir) { _ in
        Thread.sleep(forTimeInterval: 0.25)
        return "ok\nlate\n"
    }
    defer {
        server.stop()
        try? FileManager.default.removeItem(at: dir)
    }
    #expect(SpacemanClient.send("status", supportDirectory: dir, timeout: 0.05) == nil)
}

// MARK: - Provider

@Test func providerSnapshotAndCommandsUseSocketAndStateFile() async throws {
    let dir = try spacemanTempDirectory()
    let server = try SpacemanTestServer(directory: dir) { request in
        switch request {
        case "debug\n": return "ok\n\(spacemanDebugFixture)\n"
        case "status\n": return "ok\n\(spacemanStatusAutomatic)\n"
        default: return "ok\n\n"
        }
    }
    defer {
        server.stop()
        try? FileManager.default.removeItem(at: dir)
    }
    try spacemanStateFixture.write(
        to: dir.appending(path: "workspace-state.json"),
        atomically: true,
        encoding: .utf8
    )
    let provider = SpacemanProvider(supportDirectory: dir)
    let snapshot = await provider.snapshot()
    #expect(snapshot.available)
    #expect(snapshot.occupied.map(\.id) == ["1", "2", "3", "4", "10"])
    #expect(snapshot.displays.map(\.activeWorkspace) == ["3", "10"])

    await provider.switchTo("3")
    await provider.step(.next)
    await provider.step(.prev)
    let recorded = server.recordedRequests()
    #expect(Set(recorded.prefix(2)) == ["debug\n", "status\n"])
    #expect(Array(recorded.dropFirst(2)) == ["switch 3\n", "switch next\n", "switch prev\n"])
}

@Test func providerSnapshotIsUnavailableWithoutSpaceman() async throws {
    let dir = try spacemanTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let provider = SpacemanProvider(supportDirectory: dir)
    let snapshot = await provider.snapshot()
    #expect(snapshot == .unavailable)
}

@Test func providerSignalsChangesWhenSupportDirectoryChanges() async throws {
    let dir = try spacemanTempDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let provider = SpacemanProvider(supportDirectory: dir)
    let stream = provider.changes
    let signaled = await withTaskGroup(of: Bool.self) { group in
        group.addTask {
            for await _ in stream { return true }
            return false
        }
        group.addTask {
            try? await Task.sleep(nanoseconds: 150_000_000)
            let url = dir.appending(path: "workspace-state.json")
            try? spacemanData(#"{"slots":[]}"#).write(to: url, options: .atomic)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            return false
        }
        let first = await group.next() ?? false
        group.cancelAll()
        return first
    }
    #expect(signaled)
}

// MARK: - Test unix socket server

private struct SpacemanTestServerError: Error {}

/// Minimal blocking unix-socket server for `SpacemanClient`/`SpacemanProvider` tests. Accepts
/// requests sequentially until `stop()`, records every request line, and replies from `handler`.
private final class SpacemanTestServer: @unchecked Sendable {
    private let listenFD: Int32
    private let lock = NSLock()
    private var requests: [String] = []
    private var stopped = false
    private let handler: @Sendable (String) -> String?
    private let finished = DispatchSemaphore(value: 0)

    init(directory: URL, handler: @escaping @Sendable (String) -> String?) throws {
        self.handler = handler
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appending(path: "control.sock").path(percentEncoded: false)
        let pathBytes = Array(path.utf8)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SpacemanTestServerError() }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        guard pathBytes.count + 1 <= MemoryLayout.size(ofValue: address.sun_path) else {
            Darwin.close(fd)
            throw SpacemanTestServerError()
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: pathBytes)
            raw[pathBytes.count] = 0
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                Darwin.bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 8) == 0 else {
            Darwin.close(fd)
            throw SpacemanTestServerError()
        }
        self.listenFD = fd
        Thread { [weak self] in self?.run() }.start()
    }

    func recordedRequests() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    func stop() {
        lock.lock()
        let wasStopped = stopped
        stopped = true
        lock.unlock()
        if !wasStopped {
            _ = finished.wait(timeout: .now() + 3)
        }
    }

    private func isStopped() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    private func run() {
        defer {
            Darwin.close(listenFD)
            finished.signal()
        }
        while !isStopped() {
            var descriptor = pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 20) > 0 else { continue }
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else { continue }
            handle(client)
        }
    }

    private func handle(_ client: Int32) {
        defer { Darwin.close(client) }
        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        _ = setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        _ = setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

        var received: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 1024)
        while received.count < 8192 && !received.contains(0x0A) {
            let count = chunk.withUnsafeMutableBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.read(client, base, buffer.count)
            }
            if count > 0 {
                received.append(contentsOf: chunk[0..<count])
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
        let request = String(decoding: received, as: UTF8.self)
        guard !request.isEmpty else { return }
        lock.lock()
        requests.append(request)
        lock.unlock()
        guard let reply = handler(request) else { return }

        let bytes = Array(reply.utf8)
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                return Darwin.write(client, base.advanced(by: offset), bytes.count - offset)
            }
            if written > 0 {
                offset += written
            } else if written < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
    }
}
