import Darwin
import Foundation
import Testing
@testable import Rebar

// A second bar must be refused while the first holds the lock (flock is per open file
// description, so a second open+flock in the same process models a second process).
@Test func singleInstanceLockIsExclusive() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appending(path: "rebar-lock-\(UUID().uuidString)/bar.lock")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    #expect(SingleInstance.acquire(at: url))

    let other = open(url.path, O_RDWR)
    #expect(other >= 0)
    defer { close(other) }
    #expect(flock(other, LOCK_EX | LOCK_NB) != 0) // held: a second bar would exit
}
