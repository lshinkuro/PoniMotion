import XCTest
@testable import MotionCore

final class Phase3bTests: XCTestCase {
    func testWorldBoundsOfGroupIsUnionOfMembers() {
        var p = Project()
        var g = Project.newLayer(.group, in: p)
        var a = Project.newLayer(.rectangle, in: p), b = Project.newLayer(.rectangle, in: p)
        a.tracks[.x] = Track(400); b.tracks[.x] = Track(1000) // 300 wide each, y centre 540
        a.group = g.id; b.group = g.id
        g.name = "g"
        p.layers = [a, b, g]
        let r = p.worldBounds(of: g.id, at: 0)!
        XCTAssertEqual(r.minX, 250, accuracy: 1e-6); XCTAssertEqual(r.maxX, 1150, accuracy: 1e-6)
        XCTAssertEqual(r.minY, 390, accuracy: 1e-6); XCTAssertEqual(r.maxY, 690, accuracy: 1e-6)
    }

    func testNormalizePathKeepsWorldPositions() {
        var p = Project()
        var l = Project.pathLayer([PathPoint(x: 100, y: 100), PathPoint(x: 300, y: 100), PathPoint(x: 200, y: 300)], closed: true, in: p)
        l.tracks[.rotation] = Track(30); l.tracks[.scale] = Track(1.5)
        p.layers = [l]
        func world(_ q: Project, _ i: Int) -> CGPoint {
            CGPoint(x: q.layers[0].points[i].x, y: q.layers[0].points[i].y).applying(q.transform(of: q.layers[0].id, at: 0))
        }
        p.layers[0].points[0].x -= 80 // drag the first point left, past the old bounds
        p.layers[0].points[0].y -= 40
        let before = (0..<3).map { world(p, $0) }
        p.layers[0].normalizePath()
        XCTAssertEqual(p.layers[0].points.map(\.x).min(), 0)
        XCTAssertEqual(p.layers[0].points.map(\.y).min(), 0)
        for i in 0..<3 {
            let w = world(p, i)
            XCTAssertEqual(w.x, before[i].x, accuracy: 1e-6); XCTAssertEqual(w.y, before[i].y, accuracy: 1e-6)
        }
    }

    func testShapesConvertToPaths() {
        let d = Project()
        var r = Project.newLayer(.rectangle, in: d)
        XCTAssertEqual(r.pathPoints()?.count, 4)
        r.cornerRadius = 40
        XCTAssertEqual(r.pathPoints()?.count, 8)
        XCTAssertEqual(Project.newLayer(.ellipse, in: d).pathPoints()?.count, 4)
        var star = Project.newLayer(.star, in: d)
        star.sides = 5
        XCTAssertEqual(star.pathPoints()?.count, 10)
        XCTAssertEqual(Project.newLayer(.triangle, in: d).pathPoints()?.count, 3)
        XCTAssertNil(Project.newLayer(.text, in: d).pathPoints())
        // ellipse points sit on the frame's edge midpoints
        let e = Project.newLayer(.ellipse, in: d).pathPoints()!
        XCTAssertEqual(e[0].x, 150, accuracy: 1e-9); XCTAssertEqual(e[0].y, 0, accuracy: 1e-9)
    }

    func testConvertKeepsLook() {
        var l = Project.newLayer(.star, in: Project())
        l.effects = [Effect(kind: .glow)]
        l.convertToPath()
        XCTAssertEqual(l.kind, .path)
        XCTAssertTrue(l.closed)
        XCTAssertEqual(l.effects.count, 1)
        XCTAssertEqual(l.width, 300)
    }
}
