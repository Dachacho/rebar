import Foundation

enum ControlProtocolError: Error, Equatable, Sendable, CustomStringConvertible {
    case message(String)

    var description: String {
        switch self {
        case .message(let text): text
        }
    }
}

/// One request line from `rebar set` / `rebar get` (decision 43).
enum ControlRequest: Sendable, Equatable {
    case get(id: String)
    case set(id: String, patch: CustomValuePatch)
    case privacy(PrivacyAction)
    case settings
    case settingsClose

    /// Parses a request line, returning nil for malformed input (compatibility helper).
    static func parse(_ rawLine: String) -> ControlRequest? {
        try? ControlProtocol.parseRequest(rawLine)
    }

    var wire: String {
        var line = ControlProtocol.encodeRequest(self)
        if line.hasSuffix("\n") { line.removeLast() }
        return line
    }
}

/// Reply in the same shape as spaceman's control socket (SPEC §5, §14.7):
/// `ok\n<payload>\n` or `error\n<message>\n`, then close.
struct ControlReply: Sendable, Equatable {
    enum Status: Sendable, Equatable {
        case ok
        case error
    }

    var status: Status
    var payload: String

    static func ok(_ payload: String = "") -> ControlReply {
        ControlReply(status: .ok, payload: payload)
    }

    static func error(_ message: String) -> ControlReply {
        ControlReply(status: .error, payload: Self.singleLine(message))
    }

    var wire: String {
        switch status {
        case .ok: "ok\n\(payload)\n"
        case .error: "error\n\(Self.singleLine(payload))\n"
        }
    }

    private static func singleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}

enum ControlProtocol {
    static let maxRequestBytes = 64 * 1024

    // MARK: - Requests

    static func encodeRequest(_ request: ControlRequest) -> String {
        switch request {
        case .get(let id):
            return "get \(id)\n"
        case .set(let id, let patch):
            var fields: [String: Any] = [:]
            if let text = patch.text { fields["text"] = text }
            if let icon = patch.icon { fields["icon"] = icon }
            if let hidden = patch.hidden { fields["hidden"] = hidden }
            if let color = patch.color {
                switch color {
                case .set(let parsed): fields["color"] = parsed.rawValue
                case .clear: fields["color"] = ""
                }
            }
            let data = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])) ?? Data("{}".utf8)
            let json = String(data: data, encoding: .utf8) ?? "{}"
            return "set \(id) \(json)\n"
        case .privacy(let action):
            return "privacy \(action.rawValue)\n"
        case .settings:
            return "settings\n"
        case .settingsClose:
            return "settings close\n"
        }
    }

    static func parseRequest(_ rawLine: String) throws -> ControlRequest {
        let line = rawLine.trimmingCharacters(in: .newlines)
        guard !line.isEmpty else { throw ControlProtocolError.message("empty request") }
        let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true).map(String.init)
        guard let operation = parts.first else { throw ControlProtocolError.message("empty request") }
        switch operation {
        case "get":
            guard parts.count == 2, isValidIDToken(parts[1]) else {
                throw ControlProtocolError.message("usage: get <id>")
            }
            return .get(id: parts[1])
        case "set":
            guard parts.count >= 2, isValidIDToken(parts[1]) else {
                throw ControlProtocolError.message("usage: set <id> <json>")
            }
            let patch = parts.count == 3 ? try parseSetPayload(parts[2]) : CustomValuePatch()
            return .set(id: parts[1], patch: patch)
        case "privacy":
            guard parts.count == 2, let action = PrivacyAction(rawValue: parts[1]) else {
                throw ControlProtocolError.message("usage: privacy on|off|toggle|status")
            }
            return .privacy(action)
        case "settings":
            if parts.count == 2, parts[1] == "close" { return .settingsClose }
            guard parts.count == 1 else { throw ControlProtocolError.message("unknown request '\(line)'") }
            return .settings
        default:
            throw ControlProtocolError.message("unknown request '\(operation)'")
        }
    }

    /// Ids may contain letters/digits/`_`/`-`/`.`; the server checks declaration.
    private static func isValidIDToken(_ token: String) -> Bool {
        !token.isEmpty && token.count <= 128 && !token.contains(where: { $0.isWhitespace || $0.isNewline })
    }

    private static func parseSetPayload(_ json: String) throws -> CustomValuePatch {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw ControlProtocolError.message("invalid set payload (expected a JSON object)")
        }
        var patch = CustomValuePatch()
        for key in dictionary.keys.sorted() {
            guard let value = dictionary[key] else { continue }
            switch key {
            case "text":
                guard let text = value as? String else { throw ControlProtocolError.message("text must be a string") }
                patch.text = text
            case "icon":
                guard let icon = value as? String else { throw ControlProtocolError.message("icon must be a string") }
                patch.icon = icon
            case "color":
                guard let raw = value as? String else { throw ControlProtocolError.message("color must be a string") }
                if raw.isEmpty {
                    patch.color = .clear
                } else {
                    guard let parsed = CustomColor(raw: raw) else {
                        throw ControlProtocolError.message("invalid color '\(raw)' (expected \(CustomColor.expected))")
                    }
                    patch.color = .set(parsed)
                }
            case "hidden":
                guard let hidden = jsonBool(value) else { throw ControlProtocolError.message("hidden must be true or false") }
                patch.hidden = hidden
            default:
                throw ControlProtocolError.message("unknown field '\(key)' (expected text, icon, color, hidden)")
            }
        }
        return patch
    }

    private static func jsonBool(_ value: Any) -> Bool? {
        if let number = value as? NSNumber {
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? number.boolValue : nil
        }
        return value as? Bool
    }

    // MARK: - Values

    static func encodeValue(_ value: CustomModuleValue) -> String {
        var fields: [String: Any] = ["hidden": value.hidden]
        if let text = value.text { fields["text"] = text }
        if let icon = value.icon { fields["icon"] = icon }
        if let color = value.color { fields["color"] = color.rawValue }
        let data = (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func decodeValue(_ payload: String) -> CustomModuleValue? {
        guard let data = payload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else { return nil }
        var value = CustomModuleValue()
        if let text = dictionary["text"] {
            guard let string = text as? String else { return nil }
            value.text = string
        }
        if let icon = dictionary["icon"] {
            guard let string = icon as? String else { return nil }
            value.icon = string
        }
        if let color = dictionary["color"] {
            guard let raw = color as? String else { return nil }
            if !raw.isEmpty {
                guard let parsed = CustomColor(raw: raw) else { return nil }
                value.color = parsed
            }
        }
        if let hidden = dictionary["hidden"] {
            guard let flag = jsonBool(hidden) else { return nil }
            value.hidden = flag
        }
        return value
    }
}
