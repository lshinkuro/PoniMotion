import SwiftUI
import MotionCore

extension Color {
    init(_ c: RGBA) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }
}

/// Renders the composition at one point in time. Used by both preview and export.
/// Equatable on its inputs (comparing projects is far cheaper than drawing them); async web/3D frames still
/// refresh it through `WebFrames.tick`, which its body observes.
struct SceneView: View, Equatable {
    let doc: Project
    let time: Double
    var mediaRoot: URL? = nil
    var exact = false // export: decode the exact video frame
    var transparent = false // alpha exports: no background

    var body: some View {
        let shown = Set(doc.visibleLayers(at: time).map(\.id)) // hidden, out of range, solo, hidden groups
        ZStack(alignment: .topLeading) {
            if !transparent { Color(doc.background) }
            stack(doc.topLevel, shown)
        }
        .frame(width: doc.width, height: doc.height, alignment: .topLeading)
        .clipped()
    }

    /// Siblings bottom-first, with clipping masks against the layer below.
    private func stack(_ siblings: [Layer], _ shown: Set<UUID>) -> AnyView {
        AnyView(ZStack(alignment: .topLeading) {
            ForEach(Array(siblings.enumerated()), id: \.element.id) { i, l in
                if shown.contains(l.id) {
                    let below = i > 0 ? siblings[i - 1] : nil
                    if l.mask {
                        if let below, shown.contains(below.id) { // nothing to clip to: hidden, as in other editors
                            placed(l, shown).mask { placed(below, shown) }.blendMode(l.blend.swiftUI)
                        }
                    } else {
                        placed(l, shown).blendMode(l.blend.swiftUI)
                    }
                }
            }
        })
    }

    /// One layer drawn in canvas space, inside a canvas-sized frame so masks line up.
    private func placed(_ l: Layer, _ shown: Set<UUID>) -> AnyView {
        var l = l
        if l.kind == .text { l.text = l.displayText(at: time) } // counters
        let canvas = CGSize(width: doc.width, height: doc.height)
        let ts = l.transitionState(at: time, canvas: canvas)
        if l.kind == .group {
            // members already carry the group's transform; group effects run on their composite
            let content = stack(doc.members(of: l.id), shown).frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            if EffectRenderer.hasPixelEffects(l), let fx = EffectRenderer.renderComposite(content, size: canvas, effects: l.effects, at: time) {
                return finish(l, ts, AnyView(Image(decorative: fx.image, scale: 1)
                    .frame(width: Double(fx.image.width), height: Double(fx.image.height))
                    .offset(x: -fx.pad, y: -fx.pad)
                    .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)))
            }
            return finish(l, ts, AnyView(content))
        }
        // the transition moves/scales/turns the layer about its anchor on top of its own animation
        let a = doc.anchorPoint(of: l.id, at: time)
        let tm = CGAffineTransform(translationX: -a.x, y: -a.y)
            .concatenating(CGAffineTransform(scaleX: ts.scale, y: ts.scale))
            .concatenating(CGAffineTransform(rotationAngle: ts.rotation * .pi / 180))
            .concatenating(CGAffineTransform(translationX: a.x + ts.dx, y: a.y + ts.dy))
        let m = doc.transform(of: l.id, at: time).concatenating(tm)
        let reveal = l.kind == .text ? l.visibleText(at: time).count : nil
        let frame = l.kind == .video ? mediaRoot.flatMap { root in l.media.flatMap { VideoFrames.frame(root.appendingPathComponent($0), at: l.sourceTime(at: time), exact: exact) } }
            : l.kind == .three || l.kind == .html ? WebFrames.frame(l, doc: doc, at: time) : nil
        let fx = EffectRenderer.hasPixelEffects(l) ? EffectRenderer.render(l, reveal: reveal, frame: frame, at: time) : nil
        let copies = l.repeats(at: time)
        let s = l.naturalSize
        let crop = [l.v(.cropLeft, time), l.v(.cropRight, time), l.v(.cropTop, time), l.v(.cropBottom, time)].map { min(max($0, 0), 0.95) }
        let cropped = crop.contains { $0 > 0 }
        let keep = CGRect(x: s.width * crop[0], y: s.height * crop[2],
                          width: max(s.width * (1 - crop[0] - crop[1]), 0), height: max(s.height * (1 - crop[2] - crop[3]), 0))
        let still: NSImage? = l.kind == .image ? l.imageData.flatMap(DecodedImages.image) : frame.map { NSImage(cgImage: $0, size: .zero) }
        return finish(l, ts, AnyView(ZStack(alignment: .topLeading) {
            if l.blurFill, let still { // CapCut "background blur": the clip itself, blurred, filling the canvas
                Image(nsImage: still).resizable().scaledToFill()
                    .frame(width: canvas.width, height: canvas.height).clipped().blur(radius: 50)
            }
            ForEach(Array(copies.enumerated().reversed()), id: \.offset) { _, c in // the original ends up on top
                let cm = c.transform.concatenating(m)
                let face = { (cm: CGAffineTransform) in AnyView(Group {
                    if let fx {
                        Image(decorative: fx.image, scale: 1)
                            .frame(width: Double(fx.image.width), height: Double(fx.image.height))
                            .mask(alignment: .topLeading) {
                                if cropped { Rectangle().frame(width: keep.width, height: keep.height).offset(x: keep.minX + fx.pad, y: keep.minY + fx.pad) }
                                else { Color.white }
                            }
                            .transformEffect(CGAffineTransform(translationX: -fx.pad, y: -fx.pad).concatenating(cm))
                    } else {
                        LayerView(layer: l, reveal: reveal, frame: frame, time: time)
                            .frame(width: s.width, height: s.height)
                            .mask(alignment: .topLeading) { Rectangle().frame(width: keep.width, height: keep.height).offset(x: keep.minX, y: keep.minY) }
                            .transformEffect(cm)
                    }
                }) }
                ZStack(alignment: .topLeading) {
                    ForEach(Array(l.depthSteps.enumerated().reversed()), id: \.offset) { _, d in // far end first
                        Color(d.color).frame(width: canvas.width, height: canvas.height)
                            .mask(alignment: .topLeading) { face(cm.concatenating(CGAffineTransform(translationX: d.dx, y: d.dy))) }
                    }
                    face(cm)
                }
                .opacity(c.opacity)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)))
    }

    /// Layer opacity plus the transition's fade, brightness (dip/flash), blur and reveal mask.
    private func finish(_ l: Layer, _ ts: TransitionState, _ v: AnyView) -> AnyView {
        let canvas = CGSize(width: doc.width, height: doc.height)
        let box = doc.worldBounds(of: l.id, at: time) ?? CGRect(origin: .zero, size: canvas)
        let a = doc.anchorPoint(of: l.id, at: time)
        let pivot = UnitPoint(x: a.x / canvas.width, y: a.y / canvas.height)
        // shortcut: 3D tilt is drawn only (clicks and the selection box use the flat shape), fine for small tilts
        return AnyView(v
            .rotation3DEffect(.degrees(l.v(.rotationX, time)), axis: (1, 0, 0), anchor: pivot, perspective: 0.6)
            .rotation3DEffect(.degrees(l.v(.rotationY, time)), axis: (0, 1, 0), anchor: pivot, perspective: 0.6)
            .brightness(ts.brightness)
            .blur(radius: ts.blur)
            .opacity(l.v(.opacity, time) * ts.opacity)
            .mask(alignment: .topLeading) {
                if let w = ts.wipe {
                    switch w.kind {
                    case .wipeLeft: Rectangle().frame(width: box.width * w.progress, height: canvas.height).offset(x: box.maxX - box.width * w.progress)
                    case .circle:
                        let r = hypot(box.width, box.height) / 2 * w.progress
                        Circle().frame(width: r * 2, height: r * 2).offset(x: box.midX - r, y: box.midY - r)
                    default: Rectangle().frame(width: box.width * w.progress, height: canvas.height).offset(x: box.minX)
                    }
                } else { Color.white }
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading))
    }

}

extension Layer {
    /// Offsets and colours of the extrude / long-shadow copies, nearest first (about 1 px apart, at most 120).
    var depthSteps: [(dx: Double, dy: Double, color: RGBA)] {
        guard depth.amount >= 1 else { return [] }
        let n = min(Int(depth.amount), 120), step = depth.amount / Double(n), r = depth.angle * .pi / 180
        return (1...n).map { i in
            var c = depth.color
            if depth.fade { c.a *= 1 - Double(i - 1) / Double(n) }
            return (cos(r) * step * Double(i), sin(r) * step * Double(i), c)
        }
    }
}

struct LayerView: View {
    let layer: Layer
    /// Typewriter: characters shown; the rest is laid out but transparent so nothing moves.
    var reveal: Int?
    var frame: CGImage? = nil // video layers
    var time = 0.0 // per-letter text animation

    var body: some View {
        switch layer.kind {
        case .rectangle: styled(RoundedRectangle(cornerRadius: layer.cornerRadius))
        case .ellipse: styled(Ellipse())
        case .star: styled(StarShape(points: layer.sides, inner: layer.innerRadius))
        case .polygon: styled(StarShape(points: layer.sides, inner: nil))
        case .triangle: styled(StarShape(points: 3, inner: nil))
        case .line: styled(Capsule())
        case .path where layer.closed: closedPath(PathShape(points: layer.points, closed: true))
        case .path: styled(PathShape(points: layer.points, closed: false))
        case .group, .audio: Color.clear
        case .video:
            if let frame { Image(decorative: frame, scale: 1).resizable() }
            else { ZStack { Color.black.opacity(0.6); Image(systemName: "film.slash").font(.system(size: 40)).foregroundStyle(.white.opacity(0.5)) } } // media missing
        case .three, .html: if let frame { Image(decorative: frame, scale: 1).resizable() }
        case .text: text
        case .image where layer.symbol != nil:
            Image(systemName: layer.symbol!).resizable().scaledToFit().foregroundStyle(fill)
        case .image:
            if let d = layer.imageData, let img = DecodedImages.image(d) { Image(nsImage: img).resizable().scaledToFit() }
        }
    }

    private var fill: AnyShapeStyle {
        let a = Color(layer.color), b = Color(layer.fill.color2)
        switch layer.fill.kind {
        case .solid: return AnyShapeStyle(a)
        case .linear:
            let r = layer.fill.angle * .pi / 180, dx = cos(r) / 2, dy = sin(r) / 2
            return AnyShapeStyle(LinearGradient(colors: [a, b], startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy), endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy)))
        case .radial:
            return AnyShapeStyle(EllipticalGradient(colors: [a, b], center: .center))
        }
    }

    /// Fill plus a stroke kept inside the frame (so rasterized effects don't cut it in half).
    private func styled<S: InsettableShape>(_ shape: S) -> some View {
        shape.fill(fill).overlay {
            if layer.stroke.width > 0 { shape.strokeBorder(Color(layer.stroke.color), lineWidth: layer.stroke.width) }
        }
    }

    /// A closed path's stroke sits inside its outline, like `strokeBorder` on the built-in shapes.
    private func closedPath(_ shape: PathShape) -> some View {
        shape.fill(fill).overlay {
            if layer.stroke.width > 0 { shape.stroke(Color(layer.stroke.color), lineWidth: layer.stroke.width * 2).clipShape(shape) }
        }
    }

    private var text: some View {
        let font = layer.fontName.map { Font.custom($0, size: layer.fontSize) } ?? .system(size: layer.fontSize, weight: .bold)
        let align: (TextAlignment, Alignment) = switch layer.alignment {
        case .leading: (.leading, .leading)
        case .center: (.center, .center)
        case .trailing: (.trailing, .trailing)
        }
        var attr = AttributedString(layer.text)
        if let reveal, reveal < layer.text.count {
            let cut = attr.index(attr.startIndex, offsetByCharacters: max(reveal, 0))
            attr[cut...].foregroundColor = .clear
        }
        let w = layer.stroke.width
        func glyphs<V: View>(_ t: V) -> some View {
            ZStack {
                // shortcut: stroke = 8 offset copies; fine up to ~10% of the font size, real outlines need Core Text paths
                if w > 0 {
                    ForEach(0..<8, id: \.self) { i in
                        let a = Double(i) / 8 * 2 * .pi
                        t.foregroundStyle(Color(layer.stroke.color)).offset(x: cos(a) * w, y: sin(a) * w)
                    }
                }
                t.foregroundStyle(fill)
            }
        }
        let content: AnyView
        if layer.letterAnim.kind == .none {
            content = AnyView(glyphs(Text(attr).font(font).tracking(layer.tracking).lineSpacing(layer.lineSpacing))
                .multilineTextAlignment(align.0).fixedSize()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align.1))
        } else { // each letter on its own, at its resting place, moved by the animator
            let places = layer.letterPlaces(layer.text), states = layer.letterStates(places.count, at: time)
            content = AnyView(ZStack(alignment: .topLeading) {
                ForEach(places.indices, id: \.self) { i in
                    let p = places[i], st = states[i]
                    glyphs(Text(p.char).font(font)).fixedSize()
                        .scaleEffect(st.scale).rotationEffect(.degrees(st.rotation)).blur(radius: st.blur)
                        .opacity(reveal.map { p.index < $0 ? st.opacity : 0 } ?? st.opacity)
                        .offset(x: p.x + st.dx, y: p.y + st.dy)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
        }
        return content
        .padding(.horizontal, w)
        .padding(layer.textBox.on ? layer.textBox.padding : 0)
        .background {
            if layer.textBox.on { RoundedRectangle(cornerRadius: layer.textBox.radius, style: .continuous).fill(Color(layer.textBox.color)) }
        }
    }
}

/// Regular polygon (inner == nil) or star with `points` tips, fitted to the frame, first tip up.
struct StarShape: InsettableShape {
    let points: Int
    let inner: Double?
    var inset = 0.0

    func inset(by amount: CGFloat) -> StarShape { var s = self; s.inset += amount; return s }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let n = max(points, 3), steps = inner == nil ? n : n * 2
        let c = CGPoint(x: r.midX, y: r.midY)
        return Path { p in
            for i in 0..<steps {
                let a = Double(i) / Double(steps) * 2 * .pi - .pi / 2
                let k = inner != nil && i % 2 == 1 ? inner! : 1
                let pt = CGPoint(x: c.x + cos(a) * r.width / 2 * k, y: c.y + sin(a) * r.height / 2 * k)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
        }
    }
}

/// Topmost unlocked top-level layer under `p` (project coordinates), through its full transform.
/// Clicking a group member picks the group.
func layerAt(_ p: CGPoint, in doc: Project, time t: Double) -> UUID? {
    let shown = Set(doc.visibleLayers(at: t).map(\.id))
    func hits(_ l: Layer) -> Bool {
        guard shown.contains(l.id) else { return false }
        if l.kind == .group { return doc.members(of: l.id).contains(where: hits) }
        let local = p.applying(doc.transform(of: l.id, at: t).inverted()), s = l.naturalSize
        return (0...s.width).contains(local.x) && (0...s.height).contains(local.y)
    }
    return doc.topLevel.last { !$0.locked && hits($0) }?.id
}

/// Bezier path through the layer's points (content space).
struct PathShape: InsettableShape {
    let points: [PathPoint]
    let closed: Bool

    func inset(by amount: CGFloat) -> PathShape { self } // stroke is centred on a free path

    func path(in r: CGRect) -> Path {
        Path { p in
            guard let first = points.first else { return }
            func pt(_ q: PathPoint, _ dx: Double = 0, _ dy: Double = 0) -> CGPoint { CGPoint(x: r.minX + q.x + dx, y: r.minY + q.y + dy) }
            p.move(to: pt(first))
            let segs = closed ? points.count : points.count - 1
            for i in 0..<max(segs, 0) {
                let a = points[i], b = points[(i + 1) % points.count]
                p.addCurve(to: pt(b), control1: pt(a, a.outX, a.outY), control2: pt(b, b.inX, b.inY))
            }
            if closed { p.closeSubpath() }
        }
    }
}

extension MotionCore.BlendMode {
    var swiftUI: SwiftUI.BlendMode {
        switch self {
        case .normal: .normal
        case .multiply: .multiply
        case .screen: .screen
        case .overlay: .overlay
        case .add: .plusLighter
        case .darken: .darken
        case .lighten: .lighten
        case .difference: .difference
        case .colorDodge: .colorDodge
        case .colorBurn: .colorBurn
        case .softLight: .softLight
        case .hardLight: .hardLight
        }
    }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .multiply: "Multiply"
        case .screen: "Screen"
        case .overlay: "Overlay"
        case .add: "Tambah"
        case .darken: "Gelapkan"
        case .lighten: "Terangkan"
        case .difference: "Selisih"
        case .colorDodge: "Color Dodge"
        case .colorBurn: "Color Burn"
        case .softLight: "Soft Light"
        case .hardLight: "Hard Light"
        }
    }
}

/// Image layers decoded once, not on every frame and every click.
@MainActor enum DecodedImages {
    private static var cache: [Data: NSImage] = [:]

    static func image(_ d: Data) -> NSImage? {
        if let hit = cache[d] { return hit }
        guard let img = NSImage(data: d) else { return nil }
        if cache.count >= 300 { cache.removeAll() } // shortcut: crude bound; switch to an LRU if projects hold more distinct images
        cache[d] = img
        return img
    }
}

/// Shown layers that stay still while `id` is dragged (not it, its group members, or anything
/// parented/grouped under them) — otherwise the target would move with the drag and keep re-snapping.
func stillLayers(_ doc: Project, excluding id: UUID, at t: Double) -> [Layer] {
    func movesWith(_ l: Layer) -> Bool {
        var seen = Set<UUID>(), cur: Layer? = l
        while let c = cur, seen.insert(c.id).inserted {
            if c.id == id { return true }
            cur = (c.parent ?? c.group).flatMap { p in doc.layers.first { $0.id == p } }
        }
        return false
    }
    return doc.visibleLayers(at: t).filter { $0.kind != .group && !movesWith($0) }
}

func snapTargets(_ doc: Project, excluding id: UUID, at t: Double) -> [CGPoint] {
    stillLayers(doc, excluding: id, at: t).map { doc.anchorPoint(of: $0.id, at: t) }
}

/// Smart guides: the shift that puts the box's nearest edge or centre on a target line (per axis, within `tol`),
/// and the line it snapped to.
func snapBox(_ box: CGRect, xs: [Double], ys: [Double], tol: Double) -> (dx: Double, dy: Double, guideX: Double?, guideY: Double?) {
    func best(_ own: [Double], _ lines: [Double]) -> (shift: Double, line: Double)? {
        own.flatMap { o in lines.map { (shift: $0 - o, line: $0) } }.filter { abs($0.shift) <= tol }.min { abs($0.shift) < abs($1.shift) }
    }
    let bx = best([box.minX, box.midX, box.maxX], xs), by = best([box.minY, box.midY, box.maxY], ys)
    return (bx?.shift ?? 0, by?.shift ?? 0, bx?.line, by?.line)
}

/// Layout grids for the canvas (drawn and snapped to). Columns use the 6% margins the AI skills ask for.
enum LayoutGrid: String, CaseIterable {
    case none, thirds, columns, square
    var label: String { ["Tanpa grid", "Sepertiga", "12 kolom", "Kotak"][Self.allCases.firstIndex(of: self)!] }

    /// Vertical (xs) and horizontal (ys) lines in canvas pixels.
    func lines(w: Double, h: Double) -> (xs: [Double], ys: [Double]) {
        switch self {
        case .none: return ([], [])
        case .thirds: return ([w * 0.05, w / 3, w * 2 / 3, w * 0.95], [h * 0.05, h / 3, h * 2 / 3, h * 0.95])
        case .columns:
            let m = w * 0.06, gap = w * 0.02, col = (w - 2 * m - 11 * gap) / 12
            return ((0..<12).flatMap { i -> [Double] in let x0 = m + Double(i) * (col + gap); return [x0, x0 + col] }, [h * 0.06, h * 0.94])
        case .square:
            let cell = min(w, h) / 12
            return (Array(stride(from: cell, to: w, by: cell)), Array(stride(from: cell, to: h, by: cell)))
        }
    }
}
