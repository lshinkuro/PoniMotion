import XCTest
@testable import MotionCore

final class EasingTests: XCTestCase {
    func testNewPresetsEndpoints() {
        for e in [Easing.easyEase, .back, .elastic] {
            XCTAssertEqual(e.apply(0), 0, accuracy: 1e-6, "\(e)")
            XCTAssertEqual(e.apply(1), 1, accuracy: 1e-6, "\(e)")
        }
        XCTAssertEqual(Easing.easyEase.apply(0.5), 0.5, accuracy: 1e-4)
        XCTAssertGreaterThan((0...100).map { Easing.back.apply(Double($0) / 100) }.max()!, 1) // overshoots
    }

    func testBezierSolverMatchesSamples() {
        // CSS "ease" = cubic-bezier(0.25, 0.1, 0.25, 1); reference values from the browser curve
        let ease = [0.25, 0.1, 0.25, 1.0]
        XCTAssertEqual(cubicBezier(ease, 0.25), 0.4085, accuracy: 1e-3)
        XCTAssertEqual(cubicBezier(ease, 0.5), 0.8024, accuracy: 1e-3)
        XCTAssertEqual(cubicBezier([0, 0, 1, 1], 0.3), 0.3, accuracy: 1e-6)
    }

    func testBezierOvershoot() {
        let b = [0.3, -0.5, 0.7, 1.5]
        let ys = (0...100).map { cubicBezier(b, Double($0) / 100) }
        XCTAssertLessThan(ys.min()!, 0)
        XCTAssertGreaterThan(ys.max()!, 1)
        XCTAssertEqual(ys.last!, 1, accuracy: 1e-9)
    }

    func testCustomKeyUsesBezier() {
        var t = Track(0)
        t.keys = [0: Key(value: 0, easing: .custom, bezier: [0, 0, 1, 1]), 2: Key(value: 100)]
        XCTAssertEqual(t.value(at: 0.5), 25, accuracy: 1e-6)
    }

    func testHandlesRoundTrip() {
        let a = (t: 1.0, v: 10.0), b = (t: 3.0, v: 50.0)
        let bez = [0.2, -0.1, 0.6, 1.2]
        let h = handles(bez, from: a, to: b)
        let back = bezierFromHandles(out: h.out, in: h.in, from: a, to: b, keeping: [0, 0, 1, 1])
        for (x, y) in zip(back, bez) { XCTAssertEqual(x, y, accuracy: 1e-9) }
        // flat segment: y can't be derived from handles, keep the old y
        let flat = bezierFromHandles(out: (1.5, 10), in: (2.5, 10), from: a, to: (3, 10), keeping: [0, 0.3, 1, 0.7])
        XCTAssertEqual(flat, [0.25, 0.3, 0.75, 0.7])
        // x is clamped to 0…1 so time never runs backwards
        XCTAssertEqual(bezierFromHandles(out: (0, 10), in: (9, 50), from: a, to: b, keeping: [0, 0, 1, 1])[0], 0)
    }

    func testDecodesPhase1File() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        let p = try Project(data: Data(contentsOf: url))
        XCTAssertEqual(p.layers.count, 3)
        XCTAssertEqual(p.aspect, .tall)
        XCTAssertEqual(p.layers[1].tracks[.y]?.keys[0]?.easing, .bounce)
        XCTAssertNil(p.layers[1].tracks[.y]?.keys[0]?.bezier)
    }
}

final class ReviewPhase2CoreTests: XCTestCase {
    // I-1: the graph handles of a preset must describe exactly the curve being drawn
    func testPresetHandlesMatchCurve() {
        for e in [Easing.linear, .easeIn, .easeOut, .easeInOut, .easyEase, .back] {
            for i in 0...20 {
                let p = Double(i) / 20
                XCTAssertEqual(cubicBezier(e.bezier!, p), e.apply(p), accuracy: 1e-4, "\(e) at \(p)")
            }
        }
    }

    // I-3: timeline diamonds and fps changes must move effect keys too
    func testMoveKeysAndSetFPSIncludeEffects() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.effects = [Effect(kind: .glow)]
        l.effects[0].params["radius"]!.keys = [1: Key(value: 5)]
        XCTAssertTrue(l.moveKeys(from: 1, to: 2))
        XCTAssertEqual(l.effects[0].params["radius"]!.keys[2]?.value, 5)
        l.effects[0].params["radius"]!.keys = [1.0 / 30: Key(value: 5)]
        var p = Project()
        p.layers = [l]
        p.setFPS(24)
        XCTAssertNotNil(p.layers[0].effects[0].params["radius"]!.keys[1.0 / 24])
    }
}
