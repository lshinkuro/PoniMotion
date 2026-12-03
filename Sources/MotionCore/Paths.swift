import Foundation
import CoreGraphics

private let kappa = 0.5522847498 // bezier handle length for a quarter circle

extension Project {
    /// Axis-aligned canvas bounds of a layer, or of all a group's drawn members.
    public func worldBounds(of id: UUID, at t: Double) -> CGRect? {
        guard let l = layers.first(where: { $0.id == id }) else { return nil }
        let drawn = l.kind == .group ? descendants(of: id).filter { $0.kind != .group } : [l]
        let pts = drawn.flatMap { d -> [CGPoint] in
            let s = d.naturalSize, m = transform(of: d.id, at: t)
            return [CGPoint.zero, CGPoint(x: s.width, y: 0), CGPoint(x: s.width, y: s.height), CGPoint(x: 0, y: s.height)].map { $0.applying(m) }
        }
        guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(), let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

extension Layer {
    /// After editing points: shift them so the bounds start at 0 and resize the layer, adjusting the anchor
    /// so every point stays exactly where it was on screen.
    public mutating func normalizePath() {
        guard kind == .path, !points.isEmpty else { return }
        let xs = points.flatMap { [$0.x, $0.x + $0.inX, $0.x + $0.outX] }
        let ys = points.flatMap { [$0.y, $0.y + $0.inY, $0.y + $0.outY] }
        let dx = xs.min()!, dy = ys.min()!
        let w = max(xs.max()! - dx, 1), h = max(ys.max()! - dy, 1)
        for i in points.indices { points[i].x -= dx; points[i].y -= dy }
        func fix(_ p: Prop, old: Double, d: Double, new: Double) {
            guard var t = tracks[p] else { return }
            t.base = (t.base * old - d) / new // anchor in pixels stays put
            for k in t.keys.keys { t.keys[k]!.value = (t.keys[k]!.value * old - d) / new }
            tracks[p] = t
        }
        fix(.anchorX, old: width, d: dx, new: w)
        fix(.anchorY, old: height, d: dy, new: h)
        width = w; height = h
    }

    /// The shape as bezier points in content space, or nil when it isn't a vector shape.
    public func pathPoints() -> [PathPoint]? {
        let w = width, h = height
        func pt(_ x: Double, _ y: Double, inn: (Double, Double) = (0, 0), out: (Double, Double) = (0, 0)) -> PathPoint {
            var p = PathPoint(x: x, y: y)
            (p.inX, p.inY) = inn; (p.outX, p.outY) = out
            return p
        }
        func rounded(_ r0: Double) -> [PathPoint] {
            let r = min(r0, w / 2, h / 2), k = kappa * r
            guard r > 0 else { return [pt(0, 0), pt(w, 0), pt(w, h), pt(0, h)] }
            return [pt(r, 0, inn: (-k, 0)), pt(w - r, 0, out: (k, 0)), pt(w, r, inn: (0, -k)), pt(w, h - r, out: (0, k)),
                    pt(w - r, h, inn: (k, 0)), pt(r, h, out: (-k, 0)), pt(0, h - r, inn: (0, k)), pt(0, r, out: (0, -k))]
        }
        func star(_ n: Int, _ inner: Double?) -> [PathPoint] {
            let steps = inner == nil ? max(n, 3) : max(n, 3) * 2
            return (0..<steps).map { i in
                let a = Double(i) / Double(steps) * 2 * .pi - .pi / 2
                let k = inner != nil && i % 2 == 1 ? inner! : 1
                return pt(w / 2 + cos(a) * w / 2 * k, h / 2 + sin(a) * h / 2 * k)
            }
        }
        switch kind {
        case .rectangle: return rounded(cornerRadius)
        case .line: return rounded(h / 2)
        case .ellipse:
            let kx = kappa * w / 2, ky = kappa * h / 2
            return [pt(w / 2, 0, inn: (-kx, 0), out: (kx, 0)), pt(w, h / 2, inn: (0, -ky), out: (0, ky)),
                    pt(w / 2, h, inn: (kx, 0), out: (-kx, 0)), pt(0, h / 2, inn: (0, ky), out: (0, -ky))]
        case .star: return star(sides, innerRadius)
        case .polygon: return star(sides, nil)
        case .triangle: return star(3, nil)
        default: return nil
        }
    }

    /// Turns a vector shape into an editable bezier path with the same look, animation and effects.
    public mutating func convertToPath() {
        guard let pts = pathPoints() else { return }
        kind = .path; points = pts; closed = true
    }
}
