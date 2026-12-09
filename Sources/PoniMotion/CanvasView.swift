import SwiftUI
import MotionCore

enum CanvasKey { static let zoom = "canvas.zoom", grid = "canvas.layoutGrid", safe = "canvas.safe" }

/// Live preview. Click selects, drag moves (snapping to centre/edges/other layers, ⌘ = no snap),
/// corner handles scale, the top knob rotates (⇧ = 15° steps).
struct CanvasView: View {
    let editor: Editor
    @AppStorage(CanvasKey.zoom) private var zoom = 0.0 // 0 = fit
    @AppStorage(CanvasKey.grid) private var grid = LayoutGrid.none
    @AppStorage(CanvasKey.safe) private var showSafe = false
    @State private var dragStart: (id: UUID, x: Double, y: Double, world: CGPoint, box: CGRect?)?
    @State private var handleStart: (scale: Double, rotation: Double)?
    @State private var guides: (x: Double?, y: Double?) = (nil, nil)
    @State private var penClosing = false
    @State private var penPressed = false
    @State private var pointer = Pointer() // a class: hovering must not redraw the canvas

    var body: some View {
        GeometryReader { geo in
            let doc = editor.doc
            let fit = min(geo.size.width / doc.width, geo.size.height / doc.height) * 0.92
            let k = zoom > 0 ? zoom : fit
            ScrollView([.horizontal, .vertical]) {
                stage(k: k)
                    .padding(40)
                    .frame(minWidth: geo.size.width, minHeight: geo.size.height)
            }
            .scrollIndicators(zoom > 0 ? .automatic : .hidden)
            .overlay(alignment: .bottomTrailing) { controls(fit: fit).padding(10) }
            .overlay(alignment: .top) { if editor.penMode { penHint.padding(10) } }
        }
    }

    private func stage(k: Double) -> some View {
        let doc = editor.doc, t = editor.time
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                SceneView(doc: doc, time: t, mediaRoot: editor.mediaRoot).equatable() // a click only changes the selection: skip redrawing every layer
                    .scaleEffect(k, anchor: .topLeading)
                    .frame(width: doc.width * k, height: doc.height * k, alignment: .topLeading)
                if grid != .none { gridOverlay(k: k) }
                if showSafe { safeOverlay(k: k) }
                guideLines(k: k)
            }
            .frame(width: doc.width * k, height: doc.height * k)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            .contentShape(Rectangle())
            .gesture(moveGesture(k: k))
            .onContinuousHover { if case .active(let p) = $0 { pointer.at = CGPoint(x: p.x / k, y: p.y / k) } }
            .contextMenu { CanvasMenu(editor: editor) { pickUnderPointer() } }
            // handles live above the clip so they stay grabbable at the canvas edge
            if editor.penMode {
                penOverlay(k: k)
            } else if let i = editor.selectedIndex, doc.visibleLayers(at: t).contains(where: { $0.id == doc.layers[i].id }) {
                selection(doc.layers[i], k: k)
                if doc.layers[i].kind == .path && !doc.layers[i].locked { pathEditor(doc.layers[i], k: k) }
            }
        }
        .frame(width: doc.width * k, height: doc.height * k, alignment: .topLeading)
    }

    // MARK: Selection + handles

    private func selection(_ l: Layer, k: Double) -> some View {
        let m = editor.doc.transform(of: l.id, at: editor.time).concatenating(CGAffineTransform(scaleX: k, y: k))
        let s = l.naturalSize
        var corners = [CGPoint.zero, CGPoint(x: s.width, y: 0), CGPoint(x: s.width, y: s.height), CGPoint(x: 0, y: s.height)].map { $0.applying(m) }
        if l.kind == .group, let r = editor.doc.worldBounds(of: l.id, at: editor.time) { // a group's box wraps its members
            corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
                .map { CGPoint(x: $0.x * k, y: $0.y * k) }
        }
        let a = editor.doc.anchorPoint(of: l.id, at: editor.time)
        let anchor = CGPoint(x: a.x * k, y: a.y * k)
        let topMid = CGPoint(x: (corners[0].x + corners[1].x) / 2, y: (corners[0].y + corners[1].y) / 2)
        let up = CGPoint(x: topMid.x - (corners[3].x + corners[2].x) / 2, y: topMid.y - (corners[3].y + corners[2].y) / 2)
        let len = max(hypot(up.x, up.y), 1)
        let knob = CGPoint(x: topMid.x + up.x / len * 28, y: topMid.y + up.y / len * 28)
        return ZStack(alignment: .topLeading) {
            Path { p in p.addLines(corners); p.closeSubpath(); p.move(to: topMid); p.addLine(to: knob) }
                .stroke(Palette.accent, lineWidth: 1.5)
                .allowsHitTesting(false)
            Circle().stroke(Palette.accent, lineWidth: 1.5).frame(width: 9, height: 9)
                .overlay { Path { p in p.move(to: CGPoint(x: 4.5, y: -3)); p.addLine(to: CGPoint(x: 4.5, y: 12)); p.move(to: CGPoint(x: -3, y: 4.5)); p.addLine(to: CGPoint(x: 12, y: 4.5)) }
                    .stroke(Palette.accent, lineWidth: 1) }
                .frame(width: 20, height: 20).contentShape(Rectangle())
                .position(anchor).gesture(anchorGesture(l, k: k)).allowsHitTesting(!l.locked)
                .help(tr("Seret untuk memindah titik pusat"))
            if !l.locked {
                ForEach(0..<4, id: \.self) { c in
                    handle(square: true).position(corners[c]).gesture(scaleGesture(l, anchor: anchor, k: k))
                }
                handle(square: false).position(knob).gesture(rotateGesture(l, anchor: anchor))
            }
        }
    }

    private func handle(square: Bool) -> some View {
        Group {
            if square { RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 9, height: 9) }
            else { Circle().fill(.white).frame(width: 10, height: 10) }
        }
        .overlay { if square { RoundedRectangle(cornerRadius: 2).stroke(Palette.accent, lineWidth: 1.5) } else { Circle().stroke(Palette.accent, lineWidth: 1.5) } }
        .frame(width: 20, height: 20).contentShape(Rectangle())
    }

    private func scaleGesture(_ l: Layer, anchor: CGPoint, k: Double) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if handleStart == nil { handleStart = (l.v(.scale, editor.time), 0); editor.beginGesture(); editor.playing = false }
                let d0 = max(hypot(g.startLocation.x - anchor.x, g.startLocation.y - anchor.y), 1)
                let d = hypot(g.location.x - anchor.x, g.location.y - anchor.y)
                editor.setValue(.scale, max(handleStart!.scale * d / d0, 0.01), layer: l.id)
            }
            .onEnded { _ in handleStart = nil; editor.endGesture() }
    }

    /// Drags the pivot; it snaps to the box's corners, edge middles and centre.
    private func anchorGesture(_ l: Layer, k: Double) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if handleStart == nil { handleStart = (0, 0); editor.beginGesture(); editor.playing = false }
                let s = l.naturalSize
                guard s.width > 0, s.height > 0 else { return }
                let p = CGPoint(x: g.location.x / k, y: g.location.y / k).applying(editor.doc.transform(of: l.id, at: editor.time).inverted())
                func snap(_ v: Double) -> Double { let n = (v * 2).rounded() / 2; return abs(v - n) < 0.06 ? n : v }
                editor.setAnchor(min(max(snap(p.x / s.width), -1), 2), min(max(snap(p.y / s.height), -1), 2), layer: l.id)
            }
            .onEnded { _ in handleStart = nil; editor.endGesture() }
    }

    private func rotateGesture(_ l: Layer, anchor: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if handleStart == nil { handleStart = (0, l.v(.rotation, editor.time)); editor.beginGesture(); editor.playing = false }
                let a0 = atan2(g.startLocation.y - anchor.y, g.startLocation.x - anchor.x)
                let a1 = atan2(g.location.y - anchor.y, g.location.x - anchor.x)
                var r = handleStart!.rotation + (a1 - a0) * 180 / .pi
                if NSEvent.modifierFlags.contains(.shift) { r = (r / 15).rounded() * 15 }
                editor.setValue(.rotation, r, layer: l.id)
            }
            .onEnded { _ in handleStart = nil; editor.endGesture() }
    }

    // MARK: Bezier point editing

    @State private var pointDrag: [PathPoint]? // points at drag start

    /// Points (squares) and handles (dots) of the selected path. Drag = move, ⌥ = break handle symmetry,
    /// click = select (⌫ deletes it), double-click = smooth ↔ corner.
    private func pathEditor(_ l: Layer, k: Double) -> some View {
        let m = editor.doc.transform(of: l.id, at: editor.time).concatenating(CGAffineTransform(scaleX: k, y: k))
        var lin = m.inverted(); lin.tx = 0; lin.ty = 0 // screen delta → content delta
        func screen(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y).applying(m) }
        return ZStack(alignment: .topLeading) {
            ForEach(Array(l.points.enumerated()), id: \.offset) { i, p in
                let at = screen(p.x, p.y), sel = editor.selectedPoint == i
                if sel || p.inX != 0 || p.inY != 0 || p.outX != 0 || p.outY != 0 {
                    ForEach([false, true], id: \.self) { out in
                        let h = out ? screen(p.x + p.outX, p.y + p.outY) : screen(p.x + p.inX, p.y + p.inY)
                        Path { q in q.move(to: at); q.addLine(to: h) }.stroke(Palette.accent2.opacity(0.8), lineWidth: 1).allowsHitTesting(false)
                        Circle().fill(Palette.accent2).frame(width: 8, height: 8).frame(width: 18, height: 18).contentShape(Rectangle())
                            .position(h)
                            .gesture(pointGesture(i, lin: lin, handle: out ? .out : .in))
                    }
                }
                Rectangle().fill(sel ? Palette.accent : .white).frame(width: 9, height: 9)
                    .overlay(Rectangle().stroke(Palette.accent, lineWidth: 1.5))
                    .frame(width: 20, height: 20).contentShape(Rectangle())
                    .position(at)
                    .onTapGesture(count: 2) { editor.toggleSmooth(i) }
                    .onTapGesture { editor.selectedPoint = i }
                    .gesture(pointGesture(i, lin: lin, handle: nil))
            }
        }
    }

    private enum Handle { case `in`, out }

    private func pointGesture(_ i: Int, lin: CGAffineTransform, handle: Handle?) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                guard let l = editor.selectedIndex.map({ editor.doc.layers[$0] }), i < l.points.count else { return }
                if pointDrag == nil { pointDrag = l.points; editor.selectedPoint = i; editor.beginGesture(); editor.playing = false }
                let v = CGPoint(x: g.translation.width, y: g.translation.height).applying(lin)
                let o = pointDrag![i], free = NSEvent.modifierFlags.contains(.option)
                editor.editPoints("pathpoint", normalize: false) { ps in
                    switch handle {
                    case nil: ps[i].x = o.x + v.x; ps[i].y = o.y + v.y
                    case .out?:
                        ps[i].outX = o.outX + v.x; ps[i].outY = o.outY + v.y
                        if !free { ps[i].inX = -ps[i].outX; ps[i].inY = -ps[i].outY }
                    case .in?:
                        ps[i].inX = o.inX + v.x; ps[i].inY = o.inY + v.y
                        if !free { ps[i].outX = -ps[i].inX; ps[i].outY = -ps[i].inY }
                    }
                }
            }
            .onEnded { _ in
                editor.editPoints("pathpoint") { _ in } // re-fit the bounds once, in the same undo step
                pointDrag = nil
                editor.endGesture()
            }
    }

    // MARK: Move + snap

    /// Right-click acts on the layer under the pointer, keeping a multi-selection it belongs to (like Figma).
    private func pickUnderPointer() {
        guard let id = layerAt(pointer.at, in: editor.doc, time: editor.time), !editor.selectedIDs.contains(id) else { return }
        editor.selection = id
    }

    private func moveGesture(k: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                let t = editor.time
                if dragStart == nil {
                    editor.beginGesture()
                    editor.playing = false
                    let p = CGPoint(x: g.startLocation.x / k, y: g.startLocation.y / k)
                    editor.selection = layerAt(p, in: editor.doc, time: t)
                    guard let i = editor.selectedIndex else { return }
                    let l = editor.doc.layers[i]
                    dragStart = (l.id, l.v(.x, t), l.v(.y, t), editor.doc.anchorPoint(of: l.id, at: t), editor.doc.worldBounds(of: l.id, at: t))
                }
                guard let s = dragStart, g.translation != .zero else { return }
                var target = CGPoint(x: s.world.x + g.translation.width / k, y: s.world.y + g.translation.height / k)
                if !NSEvent.modifierFlags.contains(.command) {
                    // edges and centres of the layer's box snap to the canvas, the layout grid and other layers' boxes
                    let doc = editor.doc, w = doc.width, h = doc.height, lines = grid.lines(w: w, h: h)
                    let others = stillLayers(doc, excluding: s.id, at: t).compactMap { doc.worldBounds(of: $0.id, at: t) }
                    let xs = [0, w / 2, w] + lines.xs + others.flatMap { [$0.minX, $0.midX, $0.maxX] }
                    let ys = [0, h / 2, h] + lines.ys + others.flatMap { [$0.minY, $0.midY, $0.maxY] }
                    let box = (s.box ?? CGRect(origin: s.world, size: .zero)).offsetBy(dx: target.x - s.world.x, dy: target.y - s.world.y)
                    let snapped = snapBox(box, xs: xs, ys: ys, tol: 6 / k)
                    target.x += snapped.dx; target.y += snapped.dy
                    guides = (snapped.guideX, snapped.guideY)
                } else { guides = (nil, nil) }
                let d = editor.localDelta(s.id, CGSize(width: target.x - s.world.x, height: target.y - s.world.y)) // parent space
                editor.setValue(.x, s.x + d.width, layer: s.id)
                editor.setValue(.y, s.y + d.height, layer: s.id)
            }
            .onEnded { _ in dragStart = nil; guides = (nil, nil); editor.endGesture() }
    }

    private func guideLines(k: Double) -> some View {
        Path { p in
            if let x = guides.x { p.move(to: CGPoint(x: x * k, y: 0)); p.addLine(to: CGPoint(x: x * k, y: editor.doc.height * k)) }
            if let y = guides.y { p.move(to: CGPoint(x: 0, y: y * k)); p.addLine(to: CGPoint(x: editor.doc.width * k, y: y * k)) }
        }
        .stroke(Color(hex: 0xF472B6), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        .allowsHitTesting(false)
    }

    // MARK: Pen

    /// Click = corner point, drag = smooth point (symmetric handles), click the first point = close.
    private func penOverlay(k: Double) -> some View {
        let pts = editor.penPoints.map { p -> PathPoint in
            var q = p; q.x *= k; q.y *= k; q.inX *= k; q.inY *= k; q.outX *= k; q.outY *= k; return q
        }
        return ZStack(alignment: .topLeading) {
            Color.white.opacity(0.001) // catches clicks over empty canvas
            PathShape(points: pts, closed: false).path(in: CGRect(x: 0, y: 0, width: 1, height: 1))
                .stroke(Palette.accent, lineWidth: 2)
            ForEach(Array(pts.enumerated()), id: \.offset) { i, p in
                if p.outX != 0 || p.outY != 0 {
                    Path { h in h.move(to: CGPoint(x: p.x + p.inX, y: p.y + p.inY)); h.addLine(to: CGPoint(x: p.x + p.outX, y: p.y + p.outY)) }
                        .stroke(Palette.accent2, lineWidth: 1)
                }
                Circle().fill(i == 0 && pts.count >= 3 ? Palette.accent : .white)
                    .frame(width: i == 0 ? 11 : 8, height: i == 0 ? 11 : 8)
                    .overlay(Circle().stroke(Palette.accent, lineWidth: 1.5))
                    .position(x: p.x, y: p.y)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { g in
                if !penPressed { // a new click: close on the first point, otherwise add a corner point
                    penPressed = true
                    let start = CGPoint(x: g.startLocation.x / k, y: g.startLocation.y / k)
                    if let first = editor.penPoints.first, editor.penPoints.count >= 3,
                       hypot((first.x - start.x) * k, (first.y - start.y) * k) < 10 {
                        penClosing = true
                    } else {
                        editor.penPoints.append(PathPoint(x: start.x, y: start.y))
                    }
                }
                // dragging pulls symmetric handles out of the point just placed
                guard !penClosing, hypot(g.translation.width, g.translation.height) > 2, var last = editor.penPoints.popLast() else { return }
                last.outX = g.location.x / k - last.x; last.outY = g.location.y / k - last.y
                last.inX = -last.outX; last.inY = -last.outY
                editor.penPoints.append(last)
            }
            .onEnded { _ in
                penPressed = false
                if penClosing { penClosing = false; editor.finishPen(closed: true) }
            })
    }

    private var penHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil.tip").foregroundStyle(Palette.ink)
            Text("Klik = titik · tarik = kurva · klik titik pertama = tutup").font(.system(size: 11))
            Button(tr("Selesai")) { editor.finishPen() }.keyboardShortcut(.defaultAction).controlSize(.small)
            Button(tr("Batal")) { editor.penMode = false }.controlSize(.small)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
    }

    // MARK: Overlays

    private func gridOverlay(k: Double) -> some View {
        let w = editor.doc.width, h = editor.doc.height, lines = grid.lines(w: w, h: h)
        return ZStack(alignment: .topLeading) {
            if grid == .columns { // Figma-style column bands
                Path { p in
                    for i in stride(from: 0, to: lines.xs.count - 1, by: 2) {
                        p.addRect(CGRect(x: lines.xs[i] * k, y: 0, width: (lines.xs[i + 1] - lines.xs[i]) * k, height: h * k))
                    }
                }
                .fill(Color(hex: 0xF43F5E).opacity(0.08))
            }
            Path { p in
                for x in lines.xs { p.move(to: CGPoint(x: x * k, y: 0)); p.addLine(to: CGPoint(x: x * k, y: h * k)) }
                for y in lines.ys { p.move(to: CGPoint(x: 0, y: y * k)); p.addLine(to: CGPoint(x: w * k, y: y * k)) }
            }
            .stroke(grid == .columns ? Color(hex: 0xF43F5E).opacity(0.35) : .white.opacity(0.25), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    /// Areas covered by social-app UI on a 9:16 video (top bar, caption + buttons).
    private func safeOverlay(k: Double) -> some View {
        let w = editor.doc.width * k, h = editor.doc.height * k
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.red.opacity(0.14)).frame(width: w, height: h * 0.09)
            Rectangle().fill(.red.opacity(0.14)).frame(width: w, height: h * 0.22).offset(y: h * 0.78)
            Rectangle().fill(.red.opacity(0.14)).frame(width: w * 0.14, height: h * 0.69).offset(x: w * 0.86, y: h * 0.09)
        }
        .allowsHitTesting(false)
    }

    private func controls(fit: Double) -> some View {
        HStack(spacing: 2) {
            Menu {
                Picker("", selection: $grid) { ForEach(LayoutGrid.allCases, id: \.self) { Text(tr($0.label)).tag($0) } }.pickerStyle(.inline)
            } label: {
                Image(systemName: "grid").font(.system(size: 11, weight: .semibold)).foregroundStyle(grid != .none ? Palette.ink : .secondary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 26, height: 20).tip("Grid layout (layer menempel ke garisnya)")
            toggle($showSafe, "rectangle.inset.filled", "Area aman")
            Menu(zoom > 0 ? "\(Int(zoom * 100))%" : tr("Pas")) {
                Button(tr("Pas")) { zoom = 0 }
                ForEach([0.25, 0.5, 1, 2], id: \.self) { z in Button("\(Int(z * 100))%") { zoom = z } }
            }
            .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11, weight: .medium)).padding(.horizontal, 6)
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private func toggle(_ on: Binding<Bool>, _ icon: String, _ name: String) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 20)
                .foregroundStyle(on.wrappedValue ? Palette.ink : .secondary)
        }
        .buttonStyle(.plain).tip(name)
    }
}

private final class Pointer { var at = CGPoint.zero }
