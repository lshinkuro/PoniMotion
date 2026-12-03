import XCTest
@testable import MotionCore

final class TrackTests: XCTestCase {
    func testStaticValue() {
        var t = Track(5)
        t.set(7, at: 1)
        XCTAssertEqual(t.value(at: 3), 7)
        XCTAssertTrue(t.keys.isEmpty)
    }

    func testInterpolationAndClamp() {
        var t = Track(0)
        t.toggleKey(at: 0)
        t.toggleKey(at: 2)
        t.set(100, at: 2)
        XCTAssertEqual(t.value(at: -1), 0)
        XCTAssertEqual(t.value(at: 1), 50, accuracy: 0.001) // easeInOut is symmetric at midpoint
        XCTAssertLessThan(t.value(at: 0.5), 25)             // eased, not linear
        XCTAssertEqual(t.value(at: 9), 100)
    }

    func testRemovingLastKeyKeepsValue() {
        var t = Track(0)
        t.toggleKey(at: 1)
        t.set(42, at: 1)
        t.toggleKey(at: 1)
        XCTAssertTrue(t.keys.isEmpty)
        XCTAssertEqual(t.value(at: 0), 42)
    }

    func testEasingCurves() {
        for e in Easing.allCases {
            XCTAssertEqual(e.apply(0), 0, accuracy: 1e-9, "\(e)")
            XCTAssertEqual(e.apply(1), 1, accuracy: 1e-9, "\(e)")
        }
        XCTAssertEqual(Easing.linear.apply(0.25), 0.25)
        XCTAssertLessThan(Easing.easeIn.apply(0.5), 0.5)
        XCTAssertGreaterThan(Easing.easeOut.apply(0.5), 0.5)
        XCTAssertEqual(Easing.hold.apply(0.99), 0)
        XCTAssertTrue((0...1).contains(Easing.bounce.apply(0.9)))
    }

    func testSegmentUsesStartKeyEasing() {
        var t = Track(0)
        t.keys = [0: Key(value: 0, easing: .linear), 2: Key(value: 100)]
        XCTAssertEqual(t.value(at: 0.5), 25, accuracy: 1e-9)
    }

    func testMoveKey() {
        var t = Track(0)
        t.keys = [1: Key(value: 10), 2: Key(value: 20)]
        t.moveKey(from: 1, to: 2)
        XCTAssertNil(t.keys[1])
        XCTAssertEqual(t.keys[2]?.value, 10)
        XCTAssertEqual(t.keys.count, 1)
    }
}
