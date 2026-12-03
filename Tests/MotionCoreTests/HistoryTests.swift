import XCTest
@testable import MotionCore

final class HistoryTests: XCTestCase {
    func testUndoRedo() {
        var h = History<Int>()
        h.record(1); h.record(2) // current is now 3
        XCTAssertEqual(h.undo(3), 2)
        XCTAssertEqual(h.undo(2), 1)
        XCTAssertNil(h.undo(1))
        XCTAssertEqual(h.redo(1), 2)
    }

    func testCoalescedEdits() {
        var h = History<Int>()
        let t0 = Date()
        h.record(1, coalesce: "x", now: t0)
        h.record(2, coalesce: "x", now: t0 + 0.1)
        h.record(3, coalesce: "x", now: t0 + 0.2)
        XCTAssertEqual(h.undo(4), 1)
        XCTAssertFalse(h.canUndo)
    }

    func testNewEditClearsRedo() {
        var h = History<Int>()
        h.record(1)
        _ = h.undo(2)
        XCTAssertTrue(h.canRedo)
        h.record(1)
        XCTAssertFalse(h.canRedo)
    }

    func testLimit() {
        var h = History<Int>()
        for i in 0..<250 { h.record(i) }
        var cur = 250, n = 0
        while let p = h.undo(cur) { cur = p; n += 1 }
        XCTAssertEqual(n, 200)
    }
}

final class HistoryGroupTests: XCTestCase {
    func testGroupSpansPause() {
        var h = History<Int>()
        let t0 = Date()
        h.beginGroup()
        h.record(1, coalesce: "x", now: t0)
        h.record(2, coalesce: "x", now: t0 + 2) // user paused mid-drag
        h.endGroup()
        XCTAssertEqual(h.undo(3), 1)
        XCTAssertFalse(h.canUndo)
    }

    func testGroupEndStopsMerge() {
        var h = History<Int>()
        let t0 = Date()
        h.beginGroup(); h.record(1, coalesce: "x", now: t0); h.endGroup()
        h.record(2, coalesce: "x", now: t0 + 0.1) // a second, separate drag right after
        XCTAssertEqual(h.undo(3), 2)
        XCTAssertEqual(h.undo(2), 1)
    }
}
