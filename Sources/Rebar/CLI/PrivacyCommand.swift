import Foundation

/// `rebar privacy on|off|toggle|status`: sends `privacy <action>` to the running bar's control socket.
enum PrivacyCommand {
    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count == 1 else {
            return CLIUsage.error("privacy requires one action: on | off | toggle | status")
        }
        let raw = arguments[0]
        guard let action = PrivacyAction(rawValue: raw) else {
            return CLIUsage.error("invalid privacy action '\(raw)' (expected on | off | toggle | status)")
        }
        switch ControlSocketClient.send(.privacy(action)) {
        case .success(let reply):
            CLIOutput.out("privacy \(reply.payload.isEmpty ? (action == .on ? "on" : action == .off ? "off" : "toggled") : reply.payload)")
            return 0
        case .failure(let failure):
            CLIOutput.err("rebar: \(failure.message)")
            return 1
        }
    }
}
