import XCTest
@testable import MotionCore

final class StoryTests: XCTestCase {
    func testCounterText() {
        var l = Project.newLayer(.text, in: Project())
        l.text = "{n} korban"
        l.tracks[.counter] = Track(0)
        l.tracks[.counter]!.keys[0] = Key(value: 0, easing: .linear)
        l.tracks[.counter]!.keys[2] = Key(value: 230000, easing: .linear)
        let id = Locale(identifier: "id_ID")
        XCTAssertEqual(l.displayText(at: 0, locale: id), "0 korban")
        XCTAssertEqual(l.displayText(at: 2, locale: id), "230.000 korban")
        XCTAssertEqual(l.displayText(at: 1, locale: id), "115.000 korban")
        l.text = "M {n1}"
        l.tracks[.counter] = Track(9.1)
        XCTAssertEqual(l.displayText(at: 0, locale: id), "M 9,1")
        l.text = "tanpa angka"
        XCTAssertEqual(l.displayText(at: 0, locale: id), "tanpa angka")
    }

    func testRevealUsesCounterText() {
        var l = Project.newLayer(.text, in: Project())
        l.text = "{n}"; l.tracks[.counter] = Track(12345); l.tracks[.reveal] = Track(1)
        XCTAssertEqual(l.visibleText(at: 0, locale: Locale(identifier: "en_US")), "12,345")
    }
}
