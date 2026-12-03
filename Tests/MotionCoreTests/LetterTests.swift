import XCTest
@testable import MotionCore

final class LetterTests: XCTestCase {
    func text(_ s: String) -> Layer {
        var l = Project.newLayer(.text, in: Project()); l.text = s; l.inPoint = 1; l.outPoint = 5; return l
    }

    func testPlaces() {
        var l = text("ab c\nde")
        let p = l.letterPlaces(l.text)
        XCTAssertEqual(p.map(\.char), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(p.map(\.index), [0, 1, 3, 5, 6])          // spaces skipped, the newline counted
        XCTAssertLessThan(p[0].x, p[1].x); XCTAssertLessThan(p[1].x, p[2].x)
        XCTAssertGreaterThan(p[3].y, p[0].y)
        l.alignment = .leading
        XCTAssertEqual(l.letterPlaces(l.text)[3].x, 0, accuracy: 0.01)
        l.alignment = .center
        XCTAssertGreaterThan(l.letterPlaces(l.text)[3].x, 1)     // the shorter line is centred
    }

    func testStaggeredEntranceAndExit() {
        var l = text("abc")
        XCTAssertEqual(l.letterStates(3, at: 1), Array(repeating: LetterState(), count: 3)) // none = untouched
        l.letterAnim = LetterAnimation(kind: .rise, stagger: 0.1, duration: 0.5)
        let start = l.letterStates(3, at: 1)
        XCTAssertEqual(start[0].opacity, 0); XCTAssertGreaterThan(start[0].dy, 0)
        let mid = l.letterStates(3, at: 1.3)
        XCTAssertGreaterThan(mid[0].opacity, mid[1].opacity); XCTAssertGreaterThan(mid[1].opacity, mid[2].opacity)
        let done = l.letterStates(3, at: 2)
        XCTAssertEqual(done, Array(repeating: LetterState(opacity: 1), count: 3))
        l.letterAnim.order = .backward
        let back = l.letterStates(3, at: 1.3)
        XCTAssertLessThan(back[0].opacity, back[2].opacity)
        l.letterAnim.exit = true
        XCTAssertEqual(l.letterStates(3, at: 5).map(\.opacity), [0, 0, 0])
        XCTAssertEqual(l.letterStates(3, at: 3).map(\.opacity), [1, 1, 1])
    }

    func testOrdersAndWave() {
        var l = text("abcdefg")
        l.letterAnim = LetterAnimation(kind: .fade, stagger: 0.1, duration: 0.05, order: .random)
        // random is a permutation: at each step exactly one more letter has fully appeared
        let shown = (0..<7).map { k in l.letterStates(7, at: 1 + 0.1 * Double(k) + 0.06).filter { $0.opacity == 1 }.count }
        XCTAssertEqual(shown, [1, 2, 3, 4, 5, 6, 7])
        l.letterAnim.order = .center
        let c = l.letterStates(7, at: 1.01)
        XCTAssertGreaterThan(c[3].opacity, c[0].opacity); XCTAssertEqual(c[0].opacity, c[6].opacity)
        l.letterAnim = LetterAnimation(kind: .wave)
        XCTAssertTrue(l.letterStates(7, at: 3).contains { abs($0.dy) > 1 })
    }

    func testOldFilesHaveNoLetterAnimation() throws {
        let l = text("x")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(l)) as! [String: Any]
        json["letterAnim"] = nil
        let back = try JSONDecoder().decode(Layer.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(back.letterAnim, LetterAnimation())
    }
}
