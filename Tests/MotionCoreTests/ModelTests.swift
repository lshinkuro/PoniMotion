import XCTest
@testable import MotionCore

final class ModelTests: XCTestCase {
    func testEffectCatalog() {
        XCTAssertEqual(EffectKind.allCases.count, 25)
        for k in EffectKind.allCases {
            let e = Effect(kind: k)
            XCTAssertTrue(e.enabled)
            for p in k.params {
                XCTAssertTrue(p.range.contains(p.def), "\(k).\(p.id)")
                XCTAssertEqual(e.v(p.id, 0), p.def)
            }
            for c in k.colors { XCTAssertEqual(e.colors[c.id], c.def) }
        }
        XCTAssertEqual(Effect(kind: .gaussianBlur).v("radius", 0), 10)
    }

    func testRoundTripWithEffectsAndStyle() throws {
        var p = Project()
        var l = Project.newLayer(.star, in: p)
        l.effects = [Effect(kind: .glow), Effect(kind: .chromaKey)]
        l.effects[0].params["radius"]!.keys = [0: Key(value: 5), 1: Key(value: 40, easing: .custom, bezier: [0.1, 0.9, 0.2, 1])]
        l.blend = .screen
        l.fill = Fill(kind: .radial, color2: RGBA(1, 0, 0), angle: 30)
        l.stroke = Stroke(color: RGBA(0, 0, 1), width: 4)
        l.mask = true
        l.parent = UUID()
        l.fontName = "Avenir Next"; l.alignment = .leading; l.tracking = 2
        p.layers = [l]
        XCTAssertEqual(try Project(data: p.encoded()), p)
    }

    func testPhase1FileGetsDefaults() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        let l = try Project(data: Data(contentsOf: url)).layers[0]
        XCTAssertEqual(l.effects, [])
        XCTAssertEqual(l.blend, .normal)
        XCTAssertNil(l.parent)
        XCTAssertFalse(l.mask)
        XCTAssertEqual(l.fill.kind, .solid)
        XCTAssertEqual(l.stroke.width, 0)
    }

    func testChildFollowsParent() {
        var p = Project()
        var parent = Project.newLayer(.rectangle, in: p) // 300×300, anchor centre
        parent.tracks[.x] = Track(100); parent.tracks[.y] = Track(100)
        var child = Project.newLayer(.ellipse, in: p)
        child.parent = parent.id
        child.tracks[.x] = Track(200); child.tracks[.y] = Track(150) // 50 right of the parent's anchor
        p.layers = [parent, child]
        var c = p.anchorPoint(of: child.id, at: 0)
        XCTAssertEqual(c.x, 150, accuracy: 1e-6); XCTAssertEqual(c.y, 100, accuracy: 1e-6)
        p.layers[0].tracks[.rotation] = Track(90) // clockwise on screen
        c = p.anchorPoint(of: child.id, at: 0)
        XCTAssertEqual(c.x, 100, accuracy: 1e-6); XCTAssertEqual(c.y, 150, accuracy: 1e-6)
    }

    func testParentCycleIgnored() {
        var p = Project()
        var a = Project.newLayer(.rectangle, in: p), b = Project.newLayer(.rectangle, in: p)
        a.parent = b.id; b.parent = a.id
        p.layers = [a, b]
        _ = p.transform(of: a.id, at: 0) // must return, not loop
        var gone = Project.newLayer(.rectangle, in: p)
        gone.parent = UUID() // parent deleted
        p.layers.append(gone)
        let pt = p.anchorPoint(of: gone.id, at: 0)
        XCTAssertEqual(pt.x, 960, accuracy: 1e-6)
    }

    func testWiggle() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.effects = [Effect(kind: .wiggle)] // 30 px, 5°
        let a = l.wiggle(at: 0.37), b = l.wiggle(at: 0.37), c = l.wiggle(at: 1.21)
        XCTAssertEqual(a.dx, b.dx); XCTAssertEqual(a.rot, b.rot)
        XCTAssertNotEqual(a.dx, c.dx)
        for t in stride(from: 0.0, to: 5, by: 0.05) {
            let w = l.wiggle(at: t)
            XCTAssertLessThanOrEqual(abs(w.dx), 30); XCTAssertLessThanOrEqual(abs(w.rot), 5)
        }
        l.effects[0].enabled = false
        XCTAssertEqual(l.wiggle(at: 0.37).dx, 0)
    }

    func testTextIsMeasured() {
        var l = Project.newLayer(.text, in: Project())
        l.text = "Hi"; l.fontSize = 100
        let s = l.naturalSize
        XCTAssertTrue((50...200).contains(s.width), "\(s)")
        XCTAssertGreaterThan(s.height, 100)
        l.text = "Hi\nHi"
        XCTAssertGreaterThan(l.naturalSize.height, s.height * 1.8)
    }
}
