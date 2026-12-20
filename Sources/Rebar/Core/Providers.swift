import Foundation

/// Workspace-manager adapter (SPEC §5). Implemented by `SpacemanProvider`.
protocol WorkspaceProvider: Sendable {
    /// Immutable current state. Returns `.unavailable` when spaceman is not reachable.
    func snapshot() async -> WorkspaceSnapshot
    func switchTo(_ ws: WorkspaceID) async
    func step(_ dir: Direction) async
    /// Yields whenever something may have changed (file signal, socket events).
    var changes: AsyncStream<Void> { get }
}
