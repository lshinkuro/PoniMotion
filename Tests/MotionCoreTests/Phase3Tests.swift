import XCTest
@testable import MotionCore

final class Phase3Tests: XCTestCase {
    func testPhase1FileGetsPhase3Defaults() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        let p = try Project(data: Data(contentsOf: url))
        XCTAssertEqual(p.markers, [])
        XCTAssertFalse(p.layers[0].locked)
        XCTAssertFalse(p.layers[0].solo)
        XCTAssertEqual(p.layers[0].label, 0)
    }

    func testShiftMovesRangeAndAllKeys() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.inPoint = 1; l.outPoint = 3
        l.tracks[.x]!.keys = [1: Key(value: 0), 2: Key(value: 10)]
        l.effects = [Effect(kind: .glow)]
        l.effects[0].params["radius"]!.keys = [1.5: Key(value: 3)]
        l.shift(by: 0.5)
        XCTAssertEqual(l.inPoint, 1.5); XCTAssertEqual(l.outPoint, 3.5)
        XCTAssertEqual(Set(l.tracks[.x]!.keys.keys), [1.5, 2.5])
        XCTAssertNotNil(l.effects[0].params["radius"]!.keys[2])
    }

    func testSnapTime() {
        XCTAssertEqual(snapTime(1.03, to: [0, 1, 2], within: 0.05), 1)
        XCTAssertEqual(snapTime(1.2, to: [0, 1, 2], within: 0.05), 1.2)
        XCTAssertEqual(snapTime(1.04, to: [1.05, 1], within: 0.05), 1.05) // nearest wins
        XCTAssertEqual(snapTime(1.2, to: [], within: 0.05), 1.2)
    }

    func testSoloLimitsVisibleLayers() {
        var p = Project()
        p.layers = [Project.newLayer(.rectangle, in: p), Project.newLayer(.ellipse, in: p), Project.newLayer(.star, in: p)]
        XCTAssertEqual(p.visibleLayers(at: 0).count, 3)
        p.layers[1].solo = true
        XCTAssertEqual(p.visibleLayers(at: 0).map(\.id), [p.layers[1].id])
        p.layers[1].hidden = true // a hidden solo layer still hides the others
        XCTAssertEqual(p.visibleLayers(at: 0).count, 0)
    }
}
