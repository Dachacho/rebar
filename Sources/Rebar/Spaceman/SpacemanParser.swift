import CoreFoundation
import Foundation

/// Turns spaceman's JSON documents into a `WorkspaceSnapshot`.
///
/// Shapes come from anomalyco/spaceman:
/// - `debug` reply (`v0.3.11 src/app/runtime/debug.rs:3-23,76-99`):
///   `displays[].{id, workspace}`, `tiles[].{workspace, window.app.{pid, launched_at}}`,
///   `floating[].{workspace, window.app.{pid, launched_at}, parked_original_frame}`.
/// - `status` reply (`v0.3.11 src/app/app_loop/controls.rs:56-70`):
///   `{"mode": "automatic" | "paused" | ..., "busy": bool, "last_error": string|null,
///   "active_workspaces": [...]}`. Paused means `mode != "automatic"`. PR #695 makes
///   `last_error` carry failed window-operation text until a clean cycle/pause
///   (`src/app/app_loop/status_text.rs:100-119`).
/// - `workspace-state.json` (`v0.3.11 src/workspace/state.rs:63-92`): `slots[i]` is workspace
///   `String(i + 1)`; each slot item's `binding.app.{pid, launched_at}` marks a bound window.
///   `floating` is `[(PhysicalWindowId, WorkspaceId)]`, serialized as
///   `[{"app":{"pid":...,"launched_at":...},"window_id":...}, workspace]`; older fixtures may
///   omit `window_id` or nest under `app`. Floating windows count as occupying their workspace.
enum SpacemanParser {
    /// Builds a snapshot. A missing or invalid `debug` reply is `.unavailable`; occupied
    /// workspaces come from `workspace-state.json` when usable, else from `debug` tiles/floats.
    static func snapshot(stateJSON: Data?, debugJSON: Data?, statusJSON: Data?) -> WorkspaceSnapshot {
        guard let debug = object(from: debugJSON) else { return .unavailable }
        let displays = parseDisplays(debug)
        let status = parseStatus(statusJSON)
        let state = object(from: stateJSON)
        let occupied: [WorkspaceEntry]
        if let state, state["slots"] is [Any] {
            occupied = parseStateOccupied(state)
        } else {
            occupied = parseDebugOccupied(debug)
        }
        return WorkspaceSnapshot(
            available: true,
            paused: status.paused,
            occupied: occupied,
            displays: displays,
            lastError: status.lastError
        )
    }

    /// Fast-path update from `workspace-state.json` alone (< 1 ms, no socket round-trip).
    /// Applies `slots`/`floating` and `active` (`[["Main", n], ["Secondary", m]]`) onto an
    /// existing available snapshot when display roles map unambiguously (1–2 displays).
    /// Returns `nil` when a full socket `debug` refresh is needed.
    static func fastSnapshot(
        stateJSON: Data?,
        previous: WorkspaceSnapshot,
        displays: [DisplayInfo]
    ) -> WorkspaceSnapshot? {
        guard previous.available, !displays.isEmpty, displays.count <= 2 else { return nil }
        guard let state = object(from: stateJSON), state["slots"] is [Any] else { return nil }
        let activeByRole = parseStateActive(state)
        guard !activeByRole.isEmpty else { return nil }

        var mappedDisplays: [DisplayWorkspaceStatus] = []
        mappedDisplays.reserveCapacity(displays.count)
        for display in displays {
            let role = display.isMain ? "Main" : "Secondary"
            if let active = activeByRole[role] {
                mappedDisplays.append(DisplayWorkspaceStatus(displayUUID: display.uuid, activeWorkspace: active))
            } else if let existing = previous.displays.first(where: { $0.displayUUID == display.uuid }) {
                mappedDisplays.append(existing)
            } else {
                return nil
            }
        }
        return WorkspaceSnapshot(
            available: true,
            paused: previous.paused,
            occupied: parseStateOccupied(state),
            displays: mappedDisplays,
            lastError: previous.lastError
        )
    }

    // MARK: - Displays and paused

    private static func parseDisplays(_ debug: [String: Any]) -> [DisplayWorkspaceStatus] {
        array(debug["displays"]).compactMap { display in
            guard let id = display["id"] as? String, !id.isEmpty else { return nil }
            return DisplayWorkspaceStatus(
                displayUUID: id,
                activeWorkspace: workspaceID(display["workspace"])
            )
        }
    }

    private static func parseStatus(_ statusJSON: Data?) -> (paused: Bool, lastError: String?) {
        guard let status = object(from: statusJSON) else { return (false, nil) }
        let paused = (status["mode"] as? String).map { $0 != "automatic" } ?? false
        let lastError: String?
        if let raw = status["last_error"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            lastError = trimmed.isEmpty ? nil : trimmed
        } else {
            lastError = nil
        }
        return (paused, lastError)
    }

    // MARK: - Workspace-state.json

    private static func parseStateActive(_ state: [String: Any]) -> [String: String] {
        guard let active = state["active"] as? [Any] else { return [:] }
        var byRole: [String: String] = [:]
        for entry in active {
            guard let pair = entry as? [Any], pair.count >= 2,
                  let role = pair[0] as? String, !role.isEmpty,
                  let id = workspaceID(pair[1]) else { continue }
            byRole[role] = id
        }
        return byRole
    }

    private static func parseStateOccupied(_ state: [String: Any]) -> [WorkspaceEntry] {
        var table: [String: [WorkspaceApp]] = [:]
        let slots = state["slots"] as? [Any] ?? []
        for (index, slot) in slots.enumerated() {
            let id = slotWorkspace(index)
            for item in array(slot) {
                guard let binding = item["binding"] as? [String: Any],
                      let appDict = binding["app"] as? [String: Any],
                      let app = parseApp(appDict) else { continue }
                append(app, to: id, in: &table)
            }
        }
        if let floating = state["floating"] as? [Any] {
            for entry in floating {
                guard let pair = entry as? [Any], pair.count >= 2,
                      let appObject = pair[0] as? [String: Any],
                      let app = parseWrappedApp(appObject),
                      let id = workspaceID(pair[1]) else { continue }
                append(app, to: id, in: &table)
            }
        }
        return sortedEntries(table)
    }

    /// Slots `0..<10` are `1`-`10`, then `A`-`Z` (v0.3.11 `src/workspace/id.rs:10,129-150`).
    private static func slotWorkspace(_ index: Int) -> String {
        guard index >= 10, let letter = UnicodeScalar(UInt32(65 + index - 10)) else { return String(index + 1) }
        return String(Character(letter))
    }

    // MARK: - Debug fallback

    private static func parseDebugOccupied(_ debug: [String: Any]) -> [WorkspaceEntry] {
        var table: [String: [WorkspaceApp]] = [:]
        for tile in array(debug["tiles"]) {
            guard let id = workspaceID(tile["workspace"]),
                  let window = tile["window"] as? [String: Any],
                  let app = parseWrappedApp(window) else { continue }
            append(app, to: id, in: &table)
        }
        for floating in array(debug["floating"]) {
            guard let id = workspaceID(floating["workspace"]),
                  let window = floating["window"] as? [String: Any],
                  let app = parseWrappedApp(window) else { continue }
            append(app, to: id, in: &table)
        }
        return sortedEntries(table)
    }

    // MARK: - Entries

    /// Appends one app per pid; multiple windows of the same app collapse to one icon.
    private static func append(_ app: WorkspaceApp, to id: String, in table: inout [String: [WorkspaceApp]]) {
        var apps = table[id] ?? []
        if !apps.contains(where: { $0.pid == app.pid }) {
            apps.append(app)
        }
        table[id] = apps
    }

    private static func sortedEntries(_ table: [String: [WorkspaceApp]]) -> [WorkspaceEntry] {
        table.keys.sorted(by: workspacePrecedes).compactMap { id in
            guard let apps = table[id], !apps.isEmpty else { return nil }
            return WorkspaceEntry(id: id, apps: apps)
        }
    }

    /// Natural order: numeric ids by value (`1`…`10`), then named ids (`A`…`Z`).
    private static func workspacePrecedes(_ lhs: String, _ rhs: String) -> Bool {
        switch (Int(lhs), Int(rhs)) {
        case let (left?, right?): return left < right
        case (_?, nil): return true
        case (nil, _?): return false
        case (nil, nil): return lhs < rhs
        }
    }

    // MARK: - JSON helpers

    private static func object(from data: Data?) -> [String: Any]? {
        guard let data, !data.isEmpty,
              let raw = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return raw as? [String: Any]
    }

    private static func array(_ value: Any?) -> [[String: Any]] {
        guard let items = value as? [Any] else { return [] }
        return items.compactMap { $0 as? [String: Any] }
    }

    private static func parseApp(_ dict: [String: Any]) -> WorkspaceApp? {
        guard let processID = pid(dict["pid"]) else { return nil }
        return WorkspaceApp(pid: processID, launchedAt: int64(dict["launched_at"]))
    }

    /// Accepts either an app object directly or one nested under `app`.
    private static func parseWrappedApp(_ dict: [String: Any]) -> WorkspaceApp? {
        if let nested = dict["app"] as? [String: Any], let app = parseApp(nested) {
            return app
        }
        return parseApp(dict)
    }

    private static func int64(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        if CFNumberIsFloatType(number) {
            let double = number.doubleValue
            let limit = 9_007_199_254_740_992.0
            guard double.isFinite, double == double.rounded(),
                  double >= -limit, double <= limit else { return nil }
            return Int64(double)
        }
        return number.int64Value
    }

    private static func int(_ value: Any?) -> Int? {
        guard let raw = int64(value) else { return nil }
        return Int(exactly: raw)
    }

    private static func pid(_ value: Any?) -> Int32? {
        guard let raw = int64(value) else { return nil }
        return Int32(exactly: raw)
    }

    private static func workspaceID(_ value: Any?) -> String? {
        if let text = value as? String {
            return text.isEmpty ? nil : text
        }
        guard let number = int(value) else { return nil }
        return String(number)
    }
}
