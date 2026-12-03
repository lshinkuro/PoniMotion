import XCTest
@testable import MotionCore

final class GroupTests: XCTestCase {
    private func setup() -> (Project, UUID, UUID, UUID) {
        var p = Project()
        var g = Project.newLayer(.group, in: p)
        let a = Project.newLayer(.rectangle, in: p), b = Project.newLayer(.ellipse, in: p)
        var ma = a, mb = b
        ma.group = g.id; mb.group = g.id
        g.name = "Grup"
        p.layers = [ma, mb, g]
        return (p, g.id, a.id, b.id)
    }

    func testGroupIsCanvasSizedAndNeutral() {
        let p = Project()
        let g = Project.newLayer(.group, in: p)
        XCTAssertEqual(g.naturalSize, CGSize(width: 1920, height: 1080))
        XCTAssertTrue(g.localTransform(at: 0).isIdentity)
    }

    func testMembersFollowGroupTransform() {
        var (p, g, a, _) = setup()
        let before = p.anchorPoint(of: a, at: 0)
        p.layers[2].tracks[.x] = Track(1060) // group moves 100 right
        let after = p.anchorPoint(of: a, at: 0)
        XCTAssertEqual(after.x - before.x, 100, accuracy: 1e-6)
        _ = g
    }

    func testMembersHiddenWithGroupAndTopLevel() {
        var (p, g, a, b) = setup()
        XCTAssertEqual(p.topLevel.map(\.id), [g])
        XCTAssertEqual(p.members(of: g).map(\.id), [a, b])
        p.layers[2].hidden = true
        XCTAssertFalse(p.isShown(p.layers[0], at: 0))
        p.layers[2].hidden = false
        p.layers[2].outPoint = 1
        XCTAssertFalse(p.isShown(p.layers[0], at: 2)) // outside the group's time range
    }

    func testSoloMemberShowsItsGroup() {
        var (p, g, a, _) = setup()
        var other = Project.newLayer(.star, in: p)
        other.name = "lain"
        p.layers.append(other)
        p.layers[0].solo = true
        let shown = Set(p.visibleLayers(at: 0).map(\.id))
        XCTAssertTrue(shown.contains(a) && shown.contains(g))
        XCTAssertFalse(shown.contains(other.id))
    }

    func testDisplayOrderNestsMembers() {
        let (p, g, a, b) = setup()
        let order = p.displayOrder.map { ($0.layer.id, $0.depth) }
        XCTAssertEqual(order.map(\.0), [g, b, a]) // top first; members under their group
        XCTAssertEqual(order.map(\.1), [0, 1, 1])
    }

    func testPhase1LayersHaveNoGroup() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/phase1.ponimotion")
        XCTAssertNil(try Project(data: Data(contentsOf: url)).layers[0].group)
    }
}

final class PathAndRepeaterTests: XCTestCase {
    func testPathLayerFromCanvasPoints() {
        let pts = [PathPoint(x: 100, y: 100), PathPoint(x: 300, y: 100), PathPoint(x: 200, y: 300)]
        let l = Project.pathLayer(pts, closed: true, in: Project())
        XCTAssertEqual(l.kind, .path)
        XCTAssertEqual(l.width, 200); XCTAssertEqual(l.height, 200)
        XCTAssertEqual(l.v(.x, 0), 200); XCTAssertEqual(l.v(.y, 0), 200)
        XCTAssertEqual(l.points[0], PathPoint(x: 0, y: 0))
        XCTAssertTrue(l.closed)
    }

    func testPathBoundsIncludeHandles() {
        var p = PathPoint(x: 0, y: 0)
        p.outX = 0; p.outY = -50 // handle pulls the curve above the points
        let l = Project.pathLayer([p, PathPoint(x: 100, y: 0)], closed: false, in: Project())
        XCTAssertEqual(l.height, 50)
        XCTAssertEqual(l.points[0].y, 50)
    }

    func testRepeaterCopies() {
        var l = Project.newLayer(.rectangle, in: Project())
        XCTAssertEqual(l.repeats(at: 0).count, 1)
        var e = Effect(kind: .repeater)
        e.params["copies"] = Track(4); e.params["offsetX"] = Track(50); e.params["opacityStep"] = Track(0.2)
        l.effects = [e]
        let r = l.repeats(at: 0)
        XCTAssertEqual(r.count, 4)
        XCTAssertEqual(r[2].opacity, 0.6, accuracy: 1e-9)
        XCTAssertEqual(CGPoint.zero.applying(r[3].transform).x, 150, accuracy: 1e-9)
    }
}
