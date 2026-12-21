import Foundation
import Testing
@testable import Rebar

// MARK: - Protocol

@Test func m10ControlReplyWireShape() {
    #expect(ControlReply.ok().wire == "ok\n\n")
    #expect(ControlReply.ok("git main").wire == "ok\ngit main\n")
    #expect(ControlReply.error("unknown id").wire == "error\nunknown id\n")
    #expect(ControlReply.error("bad\nline").wire == "error\nbad line\n")
}

@Test func m10ControlRequestRoundTrip() throws {
    #expect(ControlProtocol.encodeRequest(.get(id: "git")) == "get git\n")

    let color = try #require(CustomColor(raw: "#a1b2c3"))
    var patch = CustomValuePatch()
    patch.text = "hello world"
    patch.icon = "terminal.fill"
    patch.color = .set(color)
    patch.hidden = true
    let line = ControlProtocol.encodeRequest(.set(id: "git", patch: patch))
    #expect(line.hasSuffix("\n"))
    #expect(line.split(separator: "\n").count == 1)
    #expect(try ControlProtocol.parseRequest(String(line.dropLast())) == .set(id: "git", patch: patch))

    let clearLine = ControlProtocol.encodeRequest(.set(id: "git", patch: CustomValuePatch(color: .clear)))
    #expect(try ControlProtocol.parseRequest(String(clearLine.dropLast()))
        == .set(id: "git", patch: CustomValuePatch(color: .clear)))

    let emptySet = ControlProtocol.encodeRequest(.set(id: "git", patch: CustomValuePatch()))
    #expect(try ControlProtocol.parseRequest(String(emptySet.dropLast())) == .set(id: "git", patch: CustomValuePatch()))
}

@Test func m10ControlRequestRejectsBadInput() {
    let bad = [
        "",
        "   ",
        "bogus",
        "get",
        "get git extra",
        "set",
        "set git {\"bogus\":1}",
        "set git {\"text\":5}",
        "set git {\"icon\":true}",
        "set git {\"hidden\":\"true\"}",
        "set git {\"color\":\"blue\"}",
        "set git {\"color\":3}",
        "set git [1,2]",
        "set git not-json",
    ]
    for line in bad {
        #expect(throws: ControlProtocolError.self, "\(line)") {
            _ = try ControlProtocol.parseRequest(line)
        }
    }
}

@Test func m10ControlValueEncodingRoundTrips() throws {
    let color = try #require(CustomColor(raw: "warning"))
    let value = CustomModuleValue(text: "build ok", icon: "checkmark", color: color, hidden: true)
    let payload = ControlProtocol.encodeValue(value)
    #expect(!payload.contains("\n"))
    #expect(ControlProtocol.decodeValue(payload) == value)

    let empty = ControlProtocol.encodeValue(CustomModuleValue())
    #expect(ControlProtocol.decodeValue(empty) == CustomModuleValue())
    #expect(ControlProtocol.decodeValue("not json") == nil)
    #expect(ControlProtocol.decodeValue("{\"hidden\":\"no\"}") == nil)
    #expect(ControlProtocol.decodeValue("{\"color\":\"bogus\"}") == nil)
}

// MARK: - Server / client integration

@Test func m10ControlServerServesRequestsWithOwnerOnlySocket() async throws {
    let directory = FileManager.default.temporaryDirectory
    let socket = directory.appending(path: "r-\(UUID().uuidString.prefix(8)).sock")
    defer { try? FileManager.default.removeItem(at: socket) }
    let server = ControlSocketServer(socketPath: socket)
    defer { server.stop() }

    let handler: ControlSocketServer.Handler = { request in
        switch request {
        case .get(let id):
            guard id == "git" else { return .error("unknown custom module '\(id)'") }
            let value = CustomModuleValue(text: "main", icon: "git", color: .token(.accent), hidden: false)
            return .ok(ControlProtocol.encodeValue(value))
        case .set(let id, let patch):
            guard id == "git" else { return .error("unknown custom module '\(id)'") }
            let fields = [patch.text, patch.icon, patch.hidden.map(String.init)].compactMap { $0 }.joined(separator: ",")
            return .ok("set \(id) \(fields)")
        case .privacy, .settings, .settingsClose:
            return .error("read only")
        }
    }
    #expect(server.start(handler: handler))

    let attributes = try FileManager.default.attributesOfItem(atPath: socket.path)
    let permissions = attributes[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)

    let getReply = await Task.detached {
        ControlSocketClient.send(.get(id: "git"), socketPath: socket)
    }.value
    guard case .success(let reply) = getReply, reply.status == .ok else {
        Issue.record("expected ok get reply, got \(getReply)")
        return
    }
    let decoded = ControlProtocol.decodeValue(reply.payload)
    #expect(decoded?.text == "main")
    #expect(decoded?.icon == "git")
    #expect(decoded?.color == CustomColor.token(.accent))
    #expect(decoded?.hidden == false)

    let color = try #require(CustomColor(raw: "#112233"))
    let patch = CustomValuePatch(text: "dev", icon: nil, color: .set(color), hidden: true)
    let setReply = await Task.detached {
        ControlSocketClient.send(.set(id: "git", patch: patch), socketPath: socket)
    }.value
    guard case .success(let reply) = setReply else {
        Issue.record("expected ok set reply, got \(setReply)")
        return
    }
    #expect(reply.payload == "set git dev,true")

    let unknown = await Task.detached {
        ControlSocketClient.send(.get(id: "nope"), socketPath: socket)
    }.value
    guard case .failure(.server(let message)) = unknown else {
        Issue.record("expected server error, got \(unknown)")
        return
    }
    #expect(message == "unknown custom module 'nope'")

    let badRequest = await Task.detached {
        ControlSocketClient.sendRaw("bogus\n", socketPath: socket)
    }.value
    guard case .failure(.server(let badMessage)) = badRequest else {
        Issue.record("expected protocol error reply, got \(badRequest)")
        return
    }
    #expect(badMessage.contains("unknown request"))

    let missing = await Task.detached {
        ControlSocketClient.send(.get(id: "git"), socketPath: directory.appending(path: "r-\(UUID().uuidString.prefix(8)).sock"))
    }.value
    guard case .failure(.notRunning(let notRunning)) = missing else {
        Issue.record("expected notRunning, got \(missing)")
        return
    }
    #expect(notRunning.contains("bar is not running"))

    server.stop()
    #expect(!FileManager.default.fileExists(atPath: socket.path))
}

@Test func m10ControlServerRestartReplacesSocketAndHandlesMultipleClients() async throws {
    let directory = FileManager.default.temporaryDirectory
    let socket = directory.appending(path: "r-\(UUID().uuidString.prefix(8)).sock")
    defer { try? FileManager.default.removeItem(at: socket) }
    let server = ControlSocketServer(socketPath: socket)
    defer { server.stop() }
    #expect(server.start { request in
        switch request {
        case .get(let id): return .ok("first \(id)")
        case .set, .privacy, .settings, .settingsClose: return .error("read only")
        }
    })
    #expect(server.start { request in
        switch request {
        case .get(let id): return .ok("second \(id)")
        case .set, .privacy, .settings, .settingsClose: return .error("read only")
        }
    })

    let replies = await withTaskGroup(of: String.self) { group in
        for id in ["a", "b", "c"] {
            group.addTask {
                let result = await Task.detached {
                    ControlSocketClient.send(.get(id: id), socketPath: socket)
                }.value
                if case .success(let reply) = result { return reply.payload }
                return "failed"
            }
        }
        var values: [String] = []
        for await value in group { values.append(value) }
        return values.sorted()
    }
    #expect(replies == ["second a", "second b", "second c"])
}
