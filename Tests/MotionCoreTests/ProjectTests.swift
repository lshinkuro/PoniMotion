import XCTest
@testable import MotionCore

final class ProjectTests: XCTestCase {
    func testRoundTrip() throws {
        var doc = Project()
        for k in [LayerKind.rectangle, .ellipse, .text, .image] { doc.layers.append(Project.newLayer(k, in: doc)) }
        doc.layers[3].imageData = Data([1, 2, 3])
        doc.layers[0].tracks[.x]!.toggleKey(at: 0)
        doc.layers[0].tracks[.x]!.toggleKey(at: 1)
        XCTAssertEqual(try Project(data: doc.encoded()), doc)
    }

    func testDecodeGarbageThrows() {
        XCTAssertThrowsError(try Project(data: Data("hello".utf8)))
    }

    func testSnapAndFrames() {
        var doc = Project()
        doc.fps = 24; doc.duration = 2.5
        XCTAssertEqual(doc.frameCount, 60)
        XCTAssertEqual(doc.snap(1.01), 1.0)
        XCTAssertEqual(doc.snap(-1), 0)
        XCTAssertEqual(doc.snap(9), 2.5)
    }

    func testVisibility() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.inPoint = 1; l.outPoint = 2
        XCTAssertTrue(l.isVisible(at: 1))
        XCTAssertFalse(l.isVisible(at: 2))
        XCTAssertFalse(l.isVisible(at: 0.5))
        l.hidden = true
        XCTAssertFalse(l.isVisible(at: 1.5))
    }
}

final class ReviewFixTests: XCTestCase {
    private func json(fps: Double, duration: Double) -> Data {
        Data(#"{"aspect":"wide","fps":\#(fps),"duration":\#(duration),"background":{"r":0,"g":0,"b":0,"a":1},"layers":[]}"#.utf8)
    }

    func testDecodeRejectsBadValues() {
        XCTAssertThrowsError(try Project(data: json(fps: 0, duration: 5)))
        XCTAssertThrowsError(try Project(data: json(fps: 0.5, duration: 5)))
        XCTAssertThrowsError(try Project(data: json(fps: 30, duration: -1)))
        XCTAssertThrowsError(try Project(data: json(fps: 30, duration: 0)))
        XCTAssertNoThrow(try Project(data: json(fps: 24, duration: 2.5)))
    }

    func testSetFPSResnapsKeysAndTrim() {
        var p = Project()
        var l = Project.newLayer(.rectangle, in: p)
        l.tracks[.x]!.keys = [1.0 / 30: Key(value: 5), 2: Key(value: 9)]
        l.inPoint = 1.0 / 30
        p.layers = [l]
        p.setFPS(24)
        XCTAssertEqual(p.fps, 24)
        XCTAssertEqual(Set(p.layers[0].tracks[.x]!.keys.keys), [1.0 / 24, 2])
        XCTAssertEqual(p.layers[0].inPoint, 1.0 / 24)
    }

    func testMoveKeysRefusesOccupiedTime() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.tracks[.x]!.keys = [1: Key(value: 1), 2: Key(value: 2)]
        l.tracks[.y]!.keys = [1: Key(value: 3)]
        XCTAssertFalse(l.moveKeys(from: 1, to: 2))            // x already has a key at 2
        XCTAssertEqual(l.tracks[.x]!.keys[1]?.value, 1)
        XCTAssertTrue(l.moveKeys(from: 1, to: 1.5))
        XCTAssertEqual(l.tracks[.x]!.keys[1.5]?.value, 1)
        XCTAssertEqual(l.tracks[.y]!.keys[1.5]?.value, 3)
    }
}
