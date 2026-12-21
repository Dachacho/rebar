import Foundation
import Testing
@testable import Rebar

@Test func fastSnapshotUpdatesActiveAndOccupiedFromStateFile() {
    let main = DisplayInfo(uuid: "MAIN-UUID", name: "Built-in", isMain: true)
    let secondary = DisplayInfo(uuid: "SEC-UUID", name: "External", isMain: false)
    let previous = WorkspaceSnapshot(
        available: true,
        paused: true,
        occupied: [],
        displays: [
            DisplayWorkspaceStatus(displayUUID: main.uuid, activeWorkspace: "1"),
            DisplayWorkspaceStatus(displayUUID: secondary.uuid, activeWorkspace: "2")
        ]
    )
    let state = Data(#"""
    {
      "active": [["Main", 4], ["Secondary", 7]],
      "slots": [[{"binding": {"app": {"pid": 100, "launched_at": 1}}}], []],
      "floating": []
    }
    """#.utf8)
    let fast = SpacemanParser.fastSnapshot(stateJSON: state, previous: previous, displays: [main, secondary])
    #expect(fast?.available == true)
    #expect(fast?.paused == true)
    #expect(fast?.displays == [
        DisplayWorkspaceStatus(displayUUID: main.uuid, activeWorkspace: "4"),
        DisplayWorkspaceStatus(displayUUID: secondary.uuid, activeWorkspace: "7")
    ])
    #expect(fast?.occupied.map(\.id) == ["1"])

    // Unavailable previous or 3+ displays safely fall back to nil.
    #expect(SpacemanParser.fastSnapshot(stateJSON: state, previous: .unavailable, displays: [main]) == nil)
    let third = DisplayInfo(uuid: "THIRD-UUID", name: "Third", isMain: false)
    #expect(SpacemanParser.fastSnapshot(stateJSON: state, previous: previous, displays: [main, secondary, third]) == nil)
}
