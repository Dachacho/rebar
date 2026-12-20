import Foundation

/// `rebar reload`: posts the distributed notification the running bar listens for.
enum ReloadCommand {
    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.isEmpty else {
            return CLIUsage.error("reload takes no arguments")
        }
        // BarApp observes Notification.Name(RebarPaths.reloadNotificationName) on
        // DistributedNotificationCenter.default(); deliver immediately so the CLI can exit.
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(RebarPaths.reloadNotificationName),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        CLIOutput.out("reload requested")
        return 0
    }
}
