import SwiftUI
import MotionCore

/// Label colors for layers (index 1…7; 0 = none).
let labelColors: [Color] = [.clear, Color(hex: 0xF43F5E), Color(hex: 0xF97316), Color(hex: 0xEAB308), Color(hex: 0x22C55E),
                            Color(hex: 0x0EA5E9), Color(hex: 0xA855F7), Color(hex: 0xEC4899)]

/// Ruler with markers, one row per layer (top layer first): clip bars you can drag in time or trim,
/// keyframes of the selected layer, playhead. Zoom with the slider; everything snaps to the playhead,
/// markers, other clips' ends and keyframes (⌘ = no snap).
struct TimelineView: View {
    let editor: Editor
    @AppStorage("timeline.zoom") private var zoom = 1.0
    @State private var trimStart: Double?
    @State private var shifted: Double? // seconds already applied during a clip drag
    @State private var keyDrag: (orig: Double, cur: Double)?

    private let labelWidth = 150.0, rowHeight = 30.0, rulerHeight = 26.0

    var body: some View {
        let order = editor.doc.displayOrder, layers = order.map(\.layer)
        let depth = Dictionary(uniqueKeysWithValues: order.map { ($0.layer.id, $0.depth) })
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(width: labelWidth, height: rulerHeight)
                        ForEach(layers) { l in label(l).padding(.leading, Double(depth[l.id] ?? 0) * 12) }
                    }
                    GeometryReader { geo in
                        let w = max(geo.size.width - 12, 100) * zoom
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal) {
                                VStack(spacing: 0) {
                                    ruler(w: w)
                                    ForEach(layers) { l in row(l, w: w) }
                                }
                                .overlay(alignment: .topLeading) { playhead(w: w) }
                                .frame(width: w, alignment: .leading)
                                .padding(.trailing, 12)
                            }
                            // follow the playhead while playing: re-centre every half visible window
                            .onChange(of: Int(editor.time / max(editor.doc.duration / zoom / 2, 1 / editor.doc.fps))) {
                                if editor.playing && zoom > 1 { proxy.scrollTo("playhead", anchor: .center) }
                            }
                        }
                    }
                    .frame(height: rulerHeight + rowHeight * Double(layers.count) + 14)
                }
            }
        }
        .background(Color.primary.opacity(0.03))
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { editor.step(frames: -1) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(.plain).tip("Frame sebelumnya (←)")
            Button { editor.step(frames: 1) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(.plain).tip("Frame berikutnya (→)")
            Button { editor.toggleMarker() } label: { Image(systemName: "bookmark.fill") }.buttonStyle(.plain).tip("Marker (M)")
            Spacer()
            Image(systemName: "minus.magnifyingglass").foregroundStyle(.secondary)
            Slider(value: $zoom, in: 1...20).controlSize(.mini).frame(width: 120).tint(Palette.accent)
            Image(systemName: "plus.magnifyingglass").foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 4)
    }

    private func label(_ l: Layer) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(l.label > 0 ? labelColors[l.label] : Color.clear).frame(width: 3, height: 16)
            Text(l.name).font(.system(size: 11)).lineLimit(1)
            if l.locked { Image(systemName: "lock.fill").font(.system(size: 8)) }
            if l.solo { Image(systemName: "s.circle.fill").font(.system(size: 9)).foregroundStyle(Palette.ink) }
        }
        .foregroundStyle(editor.selection == l.id ? Palette.ink : .secondary)
        .frame(width: labelWidth - 12, height: rowHeight, alignment: .leading)
        .padding(.leading, 12)
        .contentShape(Rectangle())
        .onTapGesture { editor.selection = l.id }
    }

    private func x(_ t: Double, _ w: Double) -> Double { t / editor.doc.duration * w }
    private func t(_ x: Double, _ w: Double) -> Double { editor.doc.snap(x / w * editor.doc.duration) }

    /// Snap a time to the playhead, markers, ends and other clips (8 px), unless ⌘ is held.
    private func snapped(_ t: Double, w: Double, excluding id: UUID? = nil) -> Double {
        guard !NSEvent.modifierFlags.contains(.command) else { return editor.doc.snap(t) }
        let d = editor.doc
        let others = d.layers.filter { $0.id != id }.flatMap { [$0.inPoint, $0.outPoint] }
        let keys = editor.selectedIndex.map { d.layers[$0].keyTimes } ?? []
        return d.snap(snapTime(t, to: [editor.time, 0, d.duration] + d.markers + others + keys, within: 8 / w * d.duration))
    }

    private func ruler(w: Double) -> some View {
        let step = zoom > 6 ? 0.5 : 1.0
        return ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: 0.0, through: editor.doc.duration, by: step)), id: \.self) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(step < 1 ? String(format: "%.1fs", s) : "\(Int(s))s").font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                    Rectangle().fill(Palette.hairline).frame(width: 1, height: 6)
                }
                .offset(x: x(s, w))
            }
            ForEach(editor.doc.markers, id: \.self) { m in
                Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9)).foregroundStyle(Color(hex: 0xF59E0B))
                    .offset(x: x(m, w) - 4.5, y: 13)
                    .onTapGesture { editor.playing = false; editor.time = m }
                    .contextMenu { Button(tr("Hapus marker")) { editor.edit { $0.markers.removeAll { $0 == m } } } }
            }
        }
        .frame(width: w, height: rulerHeight, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            editor.playing = false
            editor.time = t(g.location.x, w)
        })
    }

    private func playhead(w: Double) -> some View {
        Rectangle().fill(Palette.accent).frame(width: 2)
            .offset(x: x(editor.time, w) - 1)
            .id("playhead")
            .allowsHitTesting(false)
    }

    private func row(_ l: Layer, w: Double) -> some View {
        let selected = editor.selection == l.id, fps = editor.doc.fps
        let bar = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let tint = l.label > 0 ? labelColors[l.label] : Color(l.color)
        let width = max(x(l.outPoint - l.inPoint, w), 6)
        return ZStack(alignment: .leading) {
            bar.fill(tint.opacity(selected ? 0.5 : 0.3))
                .overlay(bar.strokeBorder(selected ? Palette.accent : Palette.hairline, lineWidth: selected ? 1.5 : 1))
                .overlay(alignment: .leading) {
                    Text(l.name).font(.system(size: 10, weight: .medium)).lineLimit(1).foregroundStyle(.primary.opacity(0.8))
                        .padding(.leading, 10).frame(maxWidth: width, alignment: .leading).allowsHitTesting(false)
                }
                .overlay { if l.hasAudio && !l.muted, let m = l.media { waveform(l, editor.mediaRoot.appendingPathComponent(m), width: width) } }
                .overlay(alignment: .leading) { if l.transitionIn != nil { transitionMark(l.transitionIn!, clip: width, w: w) } }
                .overlay(alignment: .trailing) { if l.transitionOut != nil { transitionMark(l.transitionOut!, clip: width, w: w) } }
                .frame(width: width, height: rowHeight - 8)
                .offset(x: x(l.inPoint, w))
                .opacity(l.hidden ? 0.4 : 1)
                .gesture(clipDrag(l, w: w))
            handle(x: x(l.inPoint, w)).gesture(trim(l, w: w) { d, v in
                d.trimIn(to: min(v, d.outPoint - 1 / fps)) // media clips skip into their footage, like CapCut
            })
            handle(x: x(l.outPoint, w) - 8).gesture(trim(l, w: w, out: true) { d, v in
                d.outPoint = max(min(v, d.media != nil ? d.maxOutPoint : .infinity), d.inPoint + 1 / fps)
            })
            if selected {
                ForEach(Array(l.keyTimes.enumerated()), id: \.offset) { _, kt in
                    Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 1)
                        .frame(width: 14, height: rowHeight)
                        .contentShape(Rectangle())
                        .offset(x: x(kt, w) - 7)
                        .gesture(keyGesture(l, kt, w: w))
                }
            }
        }
        .frame(width: w, height: rowHeight, alignment: .leading)
    }

    /// The part of the media's waveform this clip plays (speed and reverse included).
    private func waveform(_ l: Layer, _ url: URL, width: Double) -> some View {
        let peaks = Waveform.peaks(url, bins: 300)
        return Canvas { ctx, size in
            guard !peaks.isEmpty, l.mediaDuration > 0 else { return }
            var p = Path()
            let cols = max(Int(size.width / 2), 1)
            for c in 0..<cols {
                let t = l.inPoint + (l.outPoint - l.inPoint) * Double(c) / Double(cols)
                let bin = min(Int(l.sourceTime(at: t) / l.mediaDuration * Double(peaks.count)), peaks.count - 1)
                let h = max(peaks[bin] * size.height * 0.9, 1), x = Double(c) * 2
                p.move(to: CGPoint(x: x, y: size.height / 2 - h / 2)); p.addLine(to: CGPoint(x: x, y: size.height / 2 + h / 2))
            }
            ctx.stroke(p, with: .color(.white.opacity(0.45)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    /// A shaded wedge over the part of the clip the transition covers.
    private func transitionMark(_ t: MotionCore.Transition, clip: Double, w: Double) -> some View {
        Image(systemName: "rectangle.righthalf.inset.filled.arrow.right").font(.system(size: 8))
            .foregroundStyle(Palette.onAccent)
            .frame(width: max(min(x(t.duration, w), clip / 2), 12)).frame(maxHeight: .infinity)
            .background(Palette.accentFill.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .help(tr(t.kind.label))
            .allowsHitTesting(false)
    }

    private func handle(x: Double) -> some View {
        Color.white.opacity(0.001).frame(width: 8, height: rowHeight)
            .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            .offset(x: x)
    }

    /// Drag the clip body: the whole layer moves in time; its in- or out-point snaps.
    private func clipDrag(_ l: Layer, w: Double) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                if shifted == nil { shifted = 0; editor.selection = l.id; editor.beginGesture() }
                let dt = g.translation.width / w * editor.doc.duration
                let start = l.inPoint - shifted!, end = l.outPoint - shifted!
                let a = snapped(start + dt, w: w, excluding: l.id) - start
                let b = snapped(end + dt, w: w, excluding: l.id) - end
                let want = abs(a - dt) <= abs(b - dt) ? a : b
                editor.shiftLayer(l.id, by: want - shifted!)
                shifted = want
            }
            .onEnded { _ in shifted = nil; editor.endGesture() }
    }

    private func trim(_ l: Layer, w: Double, out: Bool = false, apply: @escaping (inout Layer, Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if trimStart == nil { editor.beginGesture() }
                let start = trimStart ?? (out ? l.outPoint : l.inPoint)
                trimStart = start
                let v = snapped(start + g.translation.width / w * editor.doc.duration, w: w, excluding: l.id)
                editor.edit("\(l.id)trim") { d in
                    if let i = d.layers.firstIndex(where: { $0.id == l.id }) { apply(&d.layers[i], v) }
                }
            }
            .onEnded { _ in trimStart = nil; editor.endGesture() }
    }

    /// Tap jumps to the keyframe; drag moves every curve's key at that time together (never onto another key).
    private func keyGesture(_ l: Layer, _ kt: Double, w: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if keyDrag == nil || g.translation == .zero { keyDrag = (kt, kt); editor.beginGesture() }
                guard var drag = keyDrag else { return }
                let raw = drag.orig + g.translation.width / w * editor.doc.duration
                let to = NSEvent.modifierFlags.contains(.command) ? editor.doc.snap(raw)
                    : editor.doc.snap(snapTime(raw, to: [editor.time] + editor.doc.markers, within: 8 / w * editor.doc.duration))
                if to != drag.cur {
                    var moved = false
                    editor.edit("\(l.id)key") { d in
                        guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
                        moved = d.layers[i].moveKeys(from: drag.cur, to: to)
                    }
                    if moved { drag.cur = to }
                }
                keyDrag = drag
                editor.playing = false
                editor.time = drag.cur
            }
            .onEnded { _ in keyDrag = nil; editor.endGesture() }
    }
}
