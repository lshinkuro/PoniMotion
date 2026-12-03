import XCTest
@testable import MotionCore

final class EditingTests: XCTestCase {
    private func clip() -> Layer {
        var l = Project.newLayer(.rectangle, in: Project())
        l.inPoint = 1; l.outPoint = 3
        return l
    }

    func testNoTransitionIsNeutral() {
        let s = clip().transitionState(at: 1.1, canvas: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(s.opacity, 1); XCTAssertEqual(s.dx, 0); XCTAssertEqual(s.scale, 1); XCTAssertEqual(s.blur, 0); XCTAssertNil(s.wipe)
    }

    func testFadeInAndOut() {
        var l = clip()
        l.transitionIn = Transition(kind: .fade, duration: 0.5)
        l.transitionOut = Transition(kind: .fade, duration: 0.5)
        let c = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(l.transitionState(at: 1.25, canvas: c).opacity, 0.5, accuracy: 1e-9) // easeInOut midpoint
        XCTAssertEqual(l.transitionState(at: 2, canvas: c).opacity, 1, accuracy: 1e-9)
        XCTAssertEqual(l.transitionState(at: 3, canvas: c).opacity, 0, accuracy: 1e-9)
    }

    func testRiseAndPopEnterFastThenSettle() {
        var l = clip()
        let c = CGSize(width: 1920, height: 1080)
        l.transitionIn = Transition(kind: .rise, duration: 1)
        l.transitionOut = Transition(kind: .rise, duration: 1)
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).dy, 1080 * 0.06, accuracy: 1e-9) // a short rise, not across the canvas
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(l.transitionState(at: 1.5, canvas: c).opacity, 0.875, accuracy: 1e-9) // ease-out: mostly there by halfway
        XCTAssertLessThan(l.transitionState(at: 3, canvas: c).dy, 0) // leaves upwards
        l.transitionIn = Transition(kind: .pop, duration: 1)
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).scale, 0.5, accuracy: 1e-9)
        XCTAssertGreaterThan(l.transitionState(at: 1.7, canvas: c).scale, 1) // overshoots, then settles
        XCTAssertEqual(l.transitionState(at: 2, canvas: c).scale, 1, accuracy: 1e-9)
    }

    func testSlideAndZoomAndWipe() {
        var l = clip()
        let c = CGSize(width: 1920, height: 1080)
        l.transitionIn = Transition(kind: .slideLeft, duration: 1)
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).dx, 1920, accuracy: 1e-9) // enters from the right, travelling left
        XCTAssertEqual(l.transitionState(at: 2, canvas: c).dx, 0, accuracy: 1e-9)
        l.transitionIn = Transition(kind: .zoomIn, duration: 1)
        XCTAssertLessThan(l.transitionState(at: 1, canvas: c).scale, 1)
        l.transitionIn = Transition(kind: .wipeRight, duration: 1)
        XCTAssertEqual(l.transitionState(at: 1.5, canvas: c).wipe?.progress ?? -1, 0.5, accuracy: 1e-9)
        l.transitionIn = Transition(kind: .dipBlack, duration: 1)
        XCTAssertEqual(l.transitionState(at: 1, canvas: c).brightness, -1, accuracy: 1e-9)
    }

    func testTransitionDurationCappedToHalfClip() {
        var l = clip() // 2 s long
        l.transitionIn = Transition(kind: .fade, duration: 5)
        XCTAssertEqual(l.transitionState(at: 2, canvas: .zero).opacity, 1, accuracy: 1e-9) // at most half the clip
    }

    func testFlipMirrorsContentAboutCentre() {
        var l = clip()
        let before = CGPoint(x: 0, y: 0).applying(l.localTransform(at: 2))
        l.flipX = true
        let after = CGPoint(x: 300, y: 0).applying(l.localTransform(at: 2)) // the right edge now sits where the left was
        XCTAssertEqual(before.x, after.x, accuracy: 1e-9)
    }

    func testRippleDelete() {
        var p = Project()
        var a = Project.newLayer(.rectangle, in: p), b = Project.newLayer(.rectangle, in: p), c = Project.newLayer(.rectangle, in: p)
        a.inPoint = 0; a.outPoint = 1; b.inPoint = 1; b.outPoint = 2.5; c.inPoint = 2.5; c.outPoint = 4
        c.tracks[.x]!.keys = [3: Key(value: 0)]
        p.layers = [a, b, c]
        p.rippleDelete(b.id)
        XCTAssertEqual(p.layers.count, 2)
        XCTAssertEqual(p.layers[1].inPoint, 1); XCTAssertEqual(p.layers[1].outPoint, 2.5)
        XCTAssertNotNil(p.layers[1].tracks[.x]!.keys[1.5])
        XCTAssertEqual(p.layers[0].outPoint, 1) // earlier clips untouched
    }

    func testOldLayersHaveNoTransitionsOrCrop() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        let l = try Project(data: Data(contentsOf: url)).layers[0]
        XCTAssertNil(l.transitionIn); XCTAssertFalse(l.flipX); XCTAssertFalse(l.blurFill)
        XCTAssertEqual(l.v(.cropLeft, 0), 0)
    }
}
