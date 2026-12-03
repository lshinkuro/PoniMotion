import XCTest
@testable import MotionCore

final class MediaTests: XCTestCase {
    private func clip() -> Layer {
        var l = Project.newLayer(.video, in: Project())
        l.inPoint = 1; l.outPoint = 3; l.sourceIn = 2; l.speed = 2; l.mediaDuration = 10
        return l
    }

    func testSourceTime() {
        var l = clip()
        XCTAssertEqual(l.sourceTime(at: 1.5), 3)       // 2 + 0.5 × 2
        l.reversed = true
        XCTAssertEqual(l.sourceTime(at: 1.5), 5)       // plays from the clip's end backwards
        XCTAssertEqual(l.sourceTime(at: 3), 2)
    }

    func testSourceTimeClampedToMedia() {
        var l = clip()
        l.outPoint = 9
        XCTAssertEqual(l.sourceTime(at: 8.9), 10)      // never past the media's end
    }

    func testMaxOutPoint() {
        XCTAssertEqual(clip().maxOutPoint, 5)          // 1 + (10 − 2) / 2
    }

    func testVolumeFallbackAndDefaults() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        let l = try Project(data: Data(contentsOf: url)).layers[0]
        XCTAssertEqual(l.v(.volume, 0), 1)
        XCTAssertNil(l.media); XCTAssertEqual(l.speed, 1); XCTAssertFalse(l.reversed); XCTAssertFalse(l.muted)
    }

    func testMediaRoundTrip() throws {
        var p = Project()
        var l = clip(); l.media = "abc.mov"; l.muted = true; l.hasAudio = true
        p.layers = [l]
        XCTAssertEqual(try Project(data: p.encoded()), p)
    }
}

final class MediaReviewTests: XCTestCase {
    private func clip(reversed: Bool = false) -> Layer {
        var l = Project.newLayer(.video, in: Project())
        l.inPoint = 0; l.outPoint = 4; l.mediaDuration = 4; l.reversed = reversed
        return l
    }

    // C1: both halves of a split keep showing the same footage they showed before
    func testSplitKeepsSourceTime() {
        for rev in [false, true] {
            let l = clip(reversed: rev)
            let (a, b) = l.split(at: 2)!
            for t in [0.5, 1.9] { XCTAssertEqual(a.sourceTime(at: t), l.sourceTime(at: t), accuracy: 1e-9, "rev \(rev) a@\(t)") }
            for t in [2.0, 3.5] { XCTAssertEqual(b.sourceTime(at: t), l.sourceTime(at: t), accuracy: 1e-9, "rev \(rev) b@\(t)") }
        }
    }

    // I3: trimming the left edge keeps the footage under the playhead (reversed included)
    func testTrimInKeepsFootage() {
        for rev in [false, true] {
            var l = clip(reversed: rev)
            let before = l.sourceTime(at: 3)
            l.trimIn(to: 1)
            XCTAssertEqual(l.inPoint, 1)
            XCTAssertEqual(l.sourceTime(at: 3), before, accuracy: 1e-9, "rev \(rev)")
        }
        var l = clip()
        l.sourceIn = 0.5
        l.trimIn(to: -3) // can't trim before the media starts
        XCTAssertEqual(l.sourceIn, 0, accuracy: 1e-9)
        XCTAssertEqual(l.inPoint, -0.5, accuracy: 1e-9)
    }
}
