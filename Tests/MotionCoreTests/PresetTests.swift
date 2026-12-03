import XCTest
@testable import MotionCore

final class PresetTests: XCTestCase {
    private func layer(_ kind: LayerKind = .rectangle) -> Layer {
        var l = Project.newLayer(kind, in: Project())
        l.inPoint = 1; l.outPoint = 4
        return l
    }

    func testFadeIn() {
        var l = layer()
        l.apply(.fade, out: false, canvas: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(l.tracks[.opacity]!.keys[1]?.value, 0)
        XCTAssertEqual(l.tracks[.opacity]!.keys[1.5]?.value, 1)
    }

    func testSlideOutLeavesToTheRight() {
        var l = layer()
        l.apply(.slideRight, out: true, canvas: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(l.tracks[.x]!.keys[3.5]?.value, 960)
        XCTAssertGreaterThan(l.tracks[.x]!.keys[4]!.value, 1920) // fully off screen
    }

    func testPopUsesBack() {
        var l = layer()
        l.apply(.pop, out: false, canvas: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(l.tracks[.scale]!.keys[1]?.value, 0)
        XCTAssertEqual(l.tracks[.scale]!.keys[1]?.easing, .back)
        XCTAssertEqual(l.tracks[.scale]!.keys[1.5]?.value, 1)
    }

    func testTypewriter() {
        var l = layer(.text)
        l.text = "Halo dunia" // 10 chars → 0.05 s each, at least 0.5 s
        l.apply(.typewriter, out: false, canvas: .zero)
        XCTAssertEqual(l.tracks[.reveal]!.keys[1]?.value, 0)
        XCTAssertEqual(l.tracks[.reveal]!.keys[1.5]?.value, 1)
        XCTAssertEqual(l.tracks[.reveal]!.keys[1]?.easing, .linear)
        XCTAssertEqual(l.visibleText(at: 1.25), "Halo ")
    }

    func testRevealDefaultsToFullText() {
        var l = layer(.text)
        l.tracks[.reveal] = nil // older files have no reveal track
        XCTAssertEqual(l.v(.reveal, 2), 1)
        XCTAssertEqual(l.visibleText(at: 2), l.text)
    }

    func testSplit() {
        var l = layer()
        l.tracks[.x]!.keys = [1: Key(value: 0), 3: Key(value: 100)]
        let parts = l.split(at: 2)
        XCTAssertEqual(parts?.0.outPoint, 2)
        XCTAssertEqual(parts?.1.inPoint, 2)
        XCTAssertNotEqual(parts?.0.id, parts?.1.id)
        XCTAssertEqual(parts?.1.v(.x, 2.5), l.v(.x, 2.5)) // animation continues unchanged
        XCTAssertNil(l.split(at: 1))                      // not strictly inside
    }
}
