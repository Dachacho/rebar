import CoreFoundation
import Foundation

/// Turns spaceman's JSON documents into a `WorkspaceSnapshot`.
///
/// Shapes come from anomalyco/spaceman:
/// - `debug` reply (`v0.3.11 src/app/runtime/debug.rs:3-23,76-99`): `focused` is a
///   `PhysicalWindowId` (`src/model.rs:11-15`: `{app:{pid,launched_at}, window_id}`),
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
///   omit `window_id` or nest under `app`. The state file has no focus marker, so we match
///   `debug.focused` against these floating windows. If a debug reply has no `focused` key
///   (older spaceman/tests), any workspace with a floating window is shown as floating.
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
        let floatingWindows = floatingWindows(state: state, debug: debug)
        let candidates = Set(floatingWindows.map(\.workspace))
        let hasFocusInfo = debug.keys.contains("focused")
        let focusedWindow = parseWindowIdentity(debug["focused"] as? [String: Any])
        let floating: Set<String>
        if hasFocusInfo {
            if let focusedWindow {
                floating = Set(floatingWindows.filter { $0.window.matches(focusedWindow) }.map(\.workspace))
            } else {
                floating = []
            }
        } else {
            floating = candidates
        }
        return WorkspaceSnapshot(
            available: true,
            paused: status.paused,
            occupied: occupied,
            displays: displays,
            lastError: status.lastError,
            floating: floating,
            floatingCandidates: candidates,
            focusedWindow: focusedWindow,
            hasFocusInfo: hasFocusInfo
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
        let floatingWindows = parseStateFloating(state)
        let candidates = Set(floatingWindows.map(\.workspace))
        let activeChanged = !mappedDisplays.allSatisfy { next in
            previous.displays.contains { $0.displayUUID == next.displayUUID && $0.activeWorkspace == next.activeWorkspace }
        }
        let floating: Set<String>
        if previous.hasFocusInfo, !activeChanged {
            if let focused = previous.focusedWindow {
                floating = Set(floatingWindows.filter { $0.window.matches(focused) }.map(\.workspace))
            } else {
                floating = []
            }
        } else {
            // No focus signal in the state file: keep the raw set until the next socket refresh.
            floating = candidates
        }
        return WorkspaceSnapshot(
            available: true,
            paused: previous.paused,
            occupied: parseStateOccupied(state),
            displays: mappedDisplays,
            lastError: previous.lastError,
            floating: floating,
            floatingCandidates: candidates,
            focusedWindow: previous.focusedWindow,
            hasFocusInfo: previous.hasFocusInfo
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

    // MARK: - Floating windows

    private struct FloatingWindow {
        var window: WorkspaceWindowIdentity
        var workspace: String
    }

    /// Prefer `workspace-state.json`'s `floating` (SPEC §14.2); fall back to `debug.floating`
    /// when the state file has no usable floating list.
    private static func floatingWindows(state: [String: Any]?, debug: [String: Any]) -> [FloatingWindow] {
        if let state, state["floating"] is [Any] {
            return parseStateFloating(state)
        }
        var result: [FloatingWindow] = []
        for entry in array(debug["floating"]) {
            guard let workspace = workspaceID(entry["workspace"]),
                  let windowDict = entry["window"] as? [String: Any],
                  let window = parseWindowIdentity(windowDict) else { continue }
            result.append(FloatingWindow(window: window, workspace: workspace))
        }
        return result
    }

    private static func parseStateFloating(_ state: [String: Any]) -> [FloatingWindow] {
        var result: [FloatingWindow] = []
        for entry in state["floating"] as? [Any] ?? [] {
            guard let pair = entry as? [Any], pair.count >= 2,
                  let windowDict = pair[0] as? [String: Any],
                  let window = parseWindowIdentity(windowDict),
                  let workspace = workspaceID(pair[1]) else { continue }
            result.append(FloatingWindow(window: window, workspace: workspace))
        }
        return result
    }

    /// `PhysicalWindowId` shape (`src/model.rs:11-15`): nested `app` object plus `window_id`,
    /// with tolerance for the bare app object used by older fixtures.
    private static func parseWindowIdentity(_ dict: [String: Any]?) -> WorkspaceWindowIdentity? {
        guard let dict else { return nil }
        let appDict = dict["app"] as? [String: Any] ?? dict
        guard let processID = pid(appDict["pid"]) else { return nil }
        return WorkspaceWindowIdentity(
            pid: processID,
            launchedAt: int64(appDict["launched_at"]),
            windowID: int(dict["window_id"])
        )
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
            let id = String(index + 1)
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
