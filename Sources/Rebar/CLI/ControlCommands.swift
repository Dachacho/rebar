import Foundation

/// `rebar set <id> ...` / `rebar get <id>` (SPEC §14.7). Blocking socket I/O is
/// dispatched off the main thread via a detached task.
enum ControlCommands {
    static func runSet(_ arguments: [String]) async -> Int32 {
        guard let id = arguments.first else {
            return CLIUsage.error("set requires a custom module id: rebar set <id> [text=…] [icon=…] [color=…] [hidden=true|false]")
        }
        guard !id.isEmpty, !id.contains(where: { $0.isWhitespace }) else {
            return CLIUsage.error("invalid custom module id '\(id)'")
        }
        var patch = CustomValuePatch()
        for argument in arguments.dropFirst() {
            guard let equals = argument.firstIndex(of: "=") else {
                return CLIUsage.error("set expects key=value, got '\(argument)'")
            }
            let key = String(argument[..<equals])
            let value = String(argument[argument.index(after: equals)...])
            switch key {
            case "text":
                patch.text = value
            case "icon":
                patch.icon = value
            case "color":
                if value.isEmpty {
                    patch.color = .clear
                } else if let parsed = CustomColor(raw: value) {
                    patch.color = .set(parsed)
                } else {
                    return CLIUsage.error("invalid color '\(value)' (expected \(CustomColor.expected))")
                }
            case "hidden":
                switch value {
                case "true": patch.hidden = true
                case "false": patch.hidden = false
                default: return CLIUsage.error("hidden must be true or false, got '\(value)'")
                }
            default:
                return CLIUsage.error("unknown field '\(key)' (expected text, icon, color, hidden)")
            }
        }
        let response = await send(.set(id: id, patch: patch))
        switch response {
        case .success(let reply):
            CLIOutput.out(reply.payload.isEmpty ? "ok" : reply.payload)
            return 0
        case .failure(let error):
            CLIOutput.err("rebar: \(error.message)")
            return 1
        }
    }

    static func runGet(_ arguments: [String]) async -> Int32 {
        guard arguments.count == 1 else {
            return CLIUsage.error("get takes exactly one custom module id: rebar get <id>")
        }
        let id = arguments[0]
        guard !id.isEmpty, !id.contains(where: { $0.isWhitespace }) else {
            return CLIUsage.error("invalid custom module id '\(id)'")
        }
        let response = await send(.get(id: id))
        switch response {
        case .success(let reply):
            guard let value = ControlProtocol.decodeValue(reply.payload) else {
                CLIOutput.err("rebar: invalid reply from bar")
                return 1
            }
            CLIOutput.out("text=\(value.text ?? "")")
            CLIOutput.out("icon=\(value.icon ?? "")")
            CLIOutput.out("color=\(value.color?.rawValue ?? "")")
            CLIOutput.out("hidden=\(value.hidden ? "true" : "false")")
            return 0
        case .failure(let error):
            CLIOutput.err("rebar: \(error.message)")
            return 1
        }
    }

    private static func send(_ request: ControlRequest) async -> Result<ControlReply, ControlClientError> {
        await Task.detached(priority: .userInitiated) {
            ControlSocketClient.send(request)
        }.value
    }
}
