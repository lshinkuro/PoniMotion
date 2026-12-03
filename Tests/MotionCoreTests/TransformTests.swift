import XCTest
@testable import MotionCore

final class TransformTests: XCTestCase {
    func testScaleXYAndSkew() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.width = 100; l.height = 100
        l.tracks[.x] = Track(0); l.tracks[.y] = Track(0); l.tracks[.anchorX] = Track(0); l.tracks[.anchorY] = Track(0)
        l.tracks[.scaleX] = Track(2)
        XCTAssertEqual(CGPoint(x: 100, y: 100).applying(l.localTransform(at: 0)), CGPoint(x: 200, y: 100))
        l.tracks[.scaleX] = nil
        l.tracks[.skewX] = Track(45) // x shifts by y · tan 45°
        let p = CGPoint(x: 0, y: 100).applying(l.localTransform(at: 0))
        XCTAssertEqual(p.x, 100, accuracy: 1e-9); XCTAssertEqual(p.y, 100, accuracy: 1e-9)
        l.tracks[.skewX] = Track(90) // clamped, never infinite
        XCTAssertTrue(CGPoint(x: 0, y: 100).applying(l.localTransform(at: 0)).x.isFinite)
    }

    func testOldFilesGetNeutral3D() throws {
        let l = Project.newLayer(.text, in: Project())
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(l)) as! [String: Any]
        json["depth"] = nil
        let back = try JSONDecoder().decode(Layer.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(back.depth, Depth())
        XCTAssertEqual(back.v(.scaleX, 0), 1)
        XCTAssertEqual(back.v(.rotationY, 0), 0)
    }
}

final class TextStyleTests: XCTestCase {
    func testBoxAndLineSpacingGrowTheText() {
        var l = Project.newLayer(.text, in: Project()); l.text = "a\nb"
        let s = l.naturalSize
        l.textBox = TextBox(on: true, padding: 20)
        XCTAssertEqual(l.naturalSize.width, s.width + 40, accuracy: 0.5)
        XCTAssertEqual(l.naturalSize.height, s.height + 40, accuracy: 1)
        l.textBox.on = false; l.lineSpacing = 30
        XCTAssertEqual(l.naturalSize.height, s.height + 30, accuracy: 1)
    }
}

final class WorkAreaTests: XCTestCase {
    func testTrimmedToWorkArea() {
        var d = Project(); d.duration = 10
        var a = Project.newLayer(.rectangle, in: d); a.inPoint = 0; a.outPoint = 10
        a.tracks[.x] = Track(0); a.tracks[.x]!.keys[4] = Key(value: 100); a.tracks[.x]!.keys[6] = Key(value: 200)
        var gone = Project.newLayer(.ellipse, in: d); gone.inPoint = 8; gone.outPoint = 9
        d.layers = [a, gone]; d.markers = [1, 5]
        XCTAssertEqual(d.playRange, 0...10)
        d.workArea = 3...7
        XCTAssertEqual(d.playRange, 3...7)
        let t = d.trimmedToWorkArea()
        XCTAssertEqual(t.duration, 4); XCTAssertNil(t.workArea)
        XCTAssertEqual(t.layers.count, 1)
        XCTAssertEqual(t.layers[0].inPoint, -3)
        XCTAssertEqual(Set(t.layers[0].tracks[.x]!.keys.keys), [1, 3])
        XCTAssertEqual(t.markers, [2])
        XCTAssertEqual(t.layers[0].v(.x, 2), a.v(.x, 5), accuracy: 1e-9) // same picture at the same moment
    }
}

final class IdleTests: XCTestCase {
    func testIdleMotionsLoopFromLayerStart() {
        var l = Project.newLayer(.rectangle, in: Project())
        l.inPoint = 2
        l.effects = [Effect(kind: .hop)] // speed 1.5, height 40: on the ground at the start, airborne between steps
        XCTAssertEqual(l.wiggle(at: 2).dy, 0, accuracy: 1e-9)
        XCTAssertEqual(l.wiggle(at: 2 + 1 / 3).dy, -40, accuracy: 1e-9)
        XCTAssertEqual(l.wiggle(at: 2 + 2 / 3).dy, 0, accuracy: 1e-9)
        l.effects = [Effect(kind: .breathe)] // speed 0.5, amount 0.05: biggest a quarter period in
        XCTAssertEqual(l.wiggle(at: 2.5).scale, 1.05, accuracy: 1e-9)
        l.effects = [Effect(kind: .sway), Effect(kind: .walk)]
        XCTAssertNotEqual(l.wiggle(at: 2.3).rot, 0)
        var off = Effect(kind: .hop); off.enabled = false
        l.effects = [off, Effect(kind: .repeater)]
        XCTAssertEqual(l.wiggle(at: 2.3).dy, 0)
        XCTAssertEqual(l.wiggle(at: 2.3).scale, 1)
    }
}
