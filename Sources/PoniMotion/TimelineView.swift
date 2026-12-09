import SwiftUI
import MotionCore

/// Label colors for layers (index 1…7; 0 = none).
let labelColors: [Color] = [.clear, Color(hex: 0xF43F5E), Color(hex: 0xF97316), Color(hex: 0xEAB308), Color(hex: 0x22C55E),
                            Color(hex: 0x0EA5E9), Color(hex: 0xA855F7), Color(hex: 0xEC4899)]

/// Ruler with markers and work area, one row per layer (top layer first): clip bars you can drag in time or trim,
/// keyframes of the selected layer, playhead. ▸ opens a layer's property rows, whose keys can be selected
/// (click, ⇧-click, box), moved together, re-eased or deleted. Zoom with the slider; everything snaps to the
/// playhead, markers, other clips' ends and keyframes (⌘ = no snap).
struct TimelineView: View {
    let editor: Editor
    @AppStorage("timeline.zoom") private var zoom = 1.0
    @State private var trimStart: Double?
    @State private var shifted: Double? // seconds already applied during a clip drag
    @State private var keyDrag: (orig: Double, cur: Double)?
    @State private var expanded: Set<UUID> = []
    @State private var keysMoved: Double? // seconds already applied while dragging selected property keys
    @State private var clickedAgain = false // the pressed key was already selected / under the playhead: a plain click deletes it
    @State private var box: CGRect?       // marquee over property rows
    @State private var boxBase: Set<Editor.KeyRef> = []

    private let labelWidth = 200.0, rowHeight = 30.0, rulerHeight = 26.0

    private enum Row: Identifiable {
        case layer(Layer, depth: Int)
        case channel(Layer, Channel, String)
        var id: String {
            switch self {
            case .layer(let l, _): l.id.uuidString
            case .channel(let l, let c, _): "\(l.id)\(c)"
            }
        }
    }

    private var rows: [Row] {
        editor.doc.displayOrder.flatMap { o -> [Row] in
            let l = o.layer
            guard expanded.contains(l.id) else { return [.layer(l, depth: o.depth)] }
            return [.layer(l, depth: o.depth)] + channels(l).map { .channel(l, $0.0, $0.1) }
        }
    }

    /// The usual transform properties (so keys can be added from here) plus every other animated curve.
    private func channels(_ l: Layer) -> [(Channel, String)] {
        let basics: [Prop] = l.kind == .audio ? [.volume] : [.x, .y, .scale, .rotation, .opacity] + (l.kind == .text ? [.reveal] : [])
        var out = basics.map { (Channel.prop($0), tr($0.label)) }
        for a in l.animatedChannels where !out.contains(where: { $0.0 == a.channel }) { out.append((a.channel, a.name)) }
        return out
    }

    var body: some View {
        let rows = rows
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(width: labelWidth, height: rulerHeight)
                        ForEach(rows) { r in
                            switch r {
                            case .layer(let l, let depth):
                                Same(layer: l, state: [editor.selection == l.id, expanded.contains(l.id)], content: label(l)).equatable()
                                    .padding(.leading, Double(depth) * 12)
                            case .channel(let l, let c, let name): Live { channelLabel(l, c, name) }
                            }
                        }
                    }
                    GeometryReader { geo in
                        let w = max(geo.size.width - 12, 100) * zoom
                        let cuts = editor.junctions()
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal) {
                                VStack(spacing: 0) {
                                    ruler(w: w)
                                    ForEach(rows) { r in
                                        switch r {
                                        case .layer(let l, _):
                                            let cut = cuts[l.id]
                                            Same(layer: l, state: [editor.selection == l.id, w, editor.doc.duration, editor.doc.fps, editor.mediaRoot,
                                                                   cut.map { "\($0.from)\($0.kind?.rawValue ?? "")" } ?? ""], content: row(l, w: w, cut: cut))
                                                .equatable()
                                        case .channel(let l, let c, _): channelRow(l, c, w: w)
                                        }
                                    }
                                }
                                .background { Color.clear.contentShape(Rectangle()).gesture(marquee(rows, w: w)) }
                                .overlay(alignment: .topLeading) { workShade(w: w, height: rulerHeight + rowHeight * Double(rows.count)) }
                                .overlay(alignment: .topLeading) {
                                    if let box { Rectangle().fill(Palette.accent.opacity(0.12)).overlay(Rectangle().strokeBorder(Palette.accent, lineWidth: 1))
                                        .frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY).allowsHitTesting(false) }
                                }
                                .overlay(alignment: .topLeading) {
                                    Live { // only this reads the time, so playback and scrubbing don't rebuild every row
                                        playhead(w: w)
                                            // follow the playhead while playing: re-centre every half visible window
                                            .onChange(of: Int(editor.time / max(editor.doc.duration / zoom / 2, 1 / editor.doc.fps))) {
                                                if editor.playing && zoom > 1 { proxy.scrollTo("playhead", anchor: .center) }
                                            }
                                    }
                                }
                                .coordinateSpace(name: "timeline") // the playhead moves while dragged, so scrubbing measures here
                                .frame(width: w, alignment: .leading)
                                .padding(.trailing, 12)
                            }
                        }
                    }
                    .frame(height: rulerHeight + rowHeight * Double(rows.count) + 14)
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
            Divider().frame(height: 12)
            Button { editor.setWorkArea(start: true) } label: { Image(systemName: "chevron.left.to.line") }.buttonStyle(.plain).tip("Awal area kerja di playhead (I)")
            Button { editor.setWorkArea(start: false) } label: { Image(systemName: "chevron.right.to.line") }.buttonStyle(.plain).tip("Akhir area kerja di playhead (O)")
            if editor.doc.workArea != nil {
                Button { editor.clearWorkArea() } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain).tip("Hapus area kerja")
            }
            if !editor.selectedKeys.isEmpty {
                Divider().frame(height: 12)
                Text(String(format: tr("%d keyframe dipilih"), editor.selectedKeys.count)).foregroundStyle(Palette.ink)
                Menu(tr("Easing")) { easingButtons() }.menuStyle(.borderlessButton).fixedSize()
                Button { editor.deleteSelectedKeys() } label: { Image(systemName: "trash") }.buttonStyle(.plain).tip("Hapus keyframe terpilih (⌫)")
            }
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
        let open = expanded.contains(l.id)
        return HStack(spacing: 5) {
            Button { if open { expanded.remove(l.id) } else { expanded.insert(l.id); editor.selection = l.id } } label: {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
            }
            .buttonStyle(.plain).tip("Baris properti")
            RoundedRectangle(cornerRadius: 2).fill(l.label > 0 ? labelColors[l.label] : Color.clear).frame(width: 3, height: 16)
            Text(l.name).font(.system(size: 11)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onTapGesture { editor.selection = l.id }
                .contextMenu { Button(tr("Matikan semua animasi layer ini")) { editor.clearKeys(nil, layer: l.id) }.disabled(l.keyTimes.isEmpty) }
            switchButton(l, \.hidden, on: "eye.slash", off: "eye", tip: "Tampilkan/sembunyikan")
            switchButton(l, \.locked, on: "lock.fill", off: "lock.open", tip: "Kunci")
            switchButton(l, \.solo, on: "s.circle.fill", off: "s.circle", tip: "Solo")
            if l.hasAudio || l.kind == .audio { switchButton(l, \.muted, on: "speaker.slash.fill", off: "speaker.wave.2", tip: "Bisukan") }
        }
        .foregroundStyle(editor.selection == l.id ? Palette.ink : .secondary)
        .frame(width: labelWidth - 8, height: rowHeight, alignment: .leading)
        .padding(.leading, 4)
        .padding(.trailing, 4)
    }

    /// Small per-layer switch: bright when on, faint when off.
    private func switchButton(_ l: Layer, _ kp: WritableKeyPath<Layer, Bool>, on: String, off: String, tip: String) -> some View {
        let v = l[keyPath: kp]
        return Button { editor.toggle(kp, layer: l.id) } label: {
            Image(systemName: v ? on : off).font(.system(size: 9)).frame(width: 14)
                .foregroundStyle(v ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(Color.secondary.opacity(0.45)))
        }
        .buttonStyle(.plain).tip(tip)
    }

    /// Property name with ◆: add or remove this property's key at the playhead.
    private func channelLabel(_ l: Layer, _ c: Channel, _ name: String) -> some View {
        let t = editor.doc.snap(editor.time), track = l.track(c)
        let has = track?.keys[t] != nil
        return HStack(spacing: 6) {
            Button {
                editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i].updateTrack(c) { $0.toggleKey(at: t) } } }
            } label: {
                Image(systemName: has ? "diamond.fill" : "diamond").font(.system(size: 9))
                    .foregroundStyle(has ? Palette.ink : (track?.keys.isEmpty ?? true) ? Color.secondary : Palette.accent.opacity(0.7))
            }
            .buttonStyle(.plain).tip(has ? "Hapus keyframe" : "Tambah keyframe")
            Text(name).font(.system(size: 10)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.leading, 30)
        .frame(width: labelWidth, alignment: .leading).contentShape(Rectangle())
        .contextMenu {
            Button(tr("Matikan animasi (hapus semua keyframe)")) { editor.clearKeys(c, layer: l.id) }.disabled(track?.keys.isEmpty ?? true)
        }
        .frame(width: labelWidth, height: rowHeight, alignment: .leading)
        .background(Color.primary.opacity(0.025))
    }

    /// One property's keys; easing shows as a line to the next key (dashed = hold).
    private func channelRow(_ l: Layer, _ c: Channel, w: Double) -> some View {
        let keys = (l.track(c)?.keys ?? [:]).sorted { $0.key < $1.key }
        return ZStack(alignment: .leading) {
            Rectangle().fill(Color.primary.opacity(0.025)).allowsHitTesting(false)
            ForEach(Array(zip(keys, keys.dropFirst())), id: \.0.key) { a, b in
                Path { p in p.move(to: CGPoint(x: x(a.key, w), y: rowHeight / 2)); p.addLine(to: CGPoint(x: x(b.key, w), y: rowHeight / 2)) }
                    .stroke(Palette.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: a.value.easing == .hold ? [3, 3] : []))
                    .allowsHitTesting(false)
            }
            ForEach(keys, id: \.key) { kt, key in
                let ref = Editor.KeyRef(layer: l.id, channel: c, time: kt), on = editor.selectedKeys.contains(ref)
                Image(systemName: "diamond.fill").font(.system(size: on ? 12 : 10))
                    .foregroundStyle(on ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(Color.white))
                    .shadow(color: .black.opacity(0.5), radius: 1)
                    .frame(width: 14, height: rowHeight)
                    .contentShape(Rectangle())
                    .offset(x: x(kt, w) - 7)
                    .gesture(keysGesture(ref, w: w))
                    .contextMenu {
                        Menu(tr("Easing")) { easingButtons(ref) }
                        Button(tr("Hapus keyframe")) { if !on { editor.selectedKeys = [ref] }; editor.deleteSelectedKeys() }
                        Button(tr("Matikan animasi (hapus semua keyframe)")) { editor.clearKeys(c, layer: l.id) }
                    }
                    .help(tr(key.easing.label))
            }
        }
        .frame(width: w, height: rowHeight, alignment: .leading)
    }

    @ViewBuilder private func easingButtons(_ ref: Editor.KeyRef? = nil) -> some View {
        ForEach(Easing.allCases.filter { $0 != .custom }, id: \.self) { e in
            Button(tr(e.label)) {
                if let ref, !editor.selectedKeys.contains(ref) { editor.selectedKeys = [ref] }
                editor.setEasingOfSelectedKeys(e)
            }
        }
    }

    /// Click selects (⇧ adds), drag moves every selected key together, frame by frame.
    private func keysGesture(_ ref: Editor.KeyRef, w: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if keysMoved == nil {
                    keysMoved = 0
                    clickedAgain = !NSEvent.modifierFlags.contains(.shift) && editor.selectedKeys.contains(ref)
                    if NSEvent.modifierFlags.contains(.shift) { editor.selectedKeys.insert(ref) }
                    else if !editor.selectedKeys.contains(ref) { editor.selectedKeys = [ref] }
                    editor.beginGesture(); editor.playing = false
                }
                let fps = editor.doc.fps
                let want = (g.translation.width / w * editor.doc.duration * fps).rounded() / fps
                if want != keysMoved!, editor.moveSelectedKeys(by: want - keysMoved!) { keysMoved = want }
                editor.time = editor.doc.snap(ref.time + keysMoved!)
            }
            .onEnded { g in
                keysMoved = nil; editor.endGesture()
                if clickedAgain && abs(g.translation.width) < 3 { editor.selectedKeys = [ref]; editor.deleteSelectedKeys() }
                clickedAgain = false
            }
    }

    /// Drag on empty timeline space: select every property key inside the box (⇧ adds). A click clears the selection.
    private func marquee(_ rows: [Row], w: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if box == nil { boxBase = NSEvent.modifierFlags.contains(.shift) ? editor.selectedKeys : [] }
                let r = CGRect(x: min(g.startLocation.x, g.location.x), y: min(g.startLocation.y, g.location.y),
                               width: abs(g.location.x - g.startLocation.x), height: abs(g.location.y - g.startLocation.y))
                box = r
                var hit = boxBase
                for (i, row) in rows.enumerated() {
                    guard case .channel(let l, let c, _) = row else { continue }
                    let y = rulerHeight + (Double(i) + 0.5) * rowHeight
                    guard r.minY <= y + 6, r.maxY >= y - 6 else { continue }
                    for kt in (l.track(c)?.keys.keys).map(Array.init) ?? [] where r.minX <= x(kt, w) + 5 && r.maxX >= x(kt, w) - 5 {
                        hit.insert(Editor.KeyRef(layer: l.id, channel: c, time: kt))
                    }
                }
                editor.selectedKeys = hit
            }
            .onEnded { g in
                if hypot(g.translation.width, g.translation.height) < 3 && boxBase.isEmpty { // a click: clear keys, jump the playhead there
                    editor.selectedKeys = []
                    editor.playing = false
                    editor.time = scrubTime(g.startLocation.x, w: w)
                }
                box = nil
            }
    }

    /// Dims the time outside the work area; a bar under the ruler marks it.
    private func workShade(w: Double, height: Double) -> some View {
        ZStack(alignment: .topLeading) {
            if let a = editor.doc.workArea {
                Color.black.opacity(0.28).frame(width: max(x(a.lowerBound, w), 0), height: height)
                Color.black.opacity(0.28).frame(width: max(w - x(a.upperBound, w), 0), height: height).offset(x: x(a.upperBound, w))
                Capsule().fill(Palette.accentFill).frame(width: max(x(a.upperBound - a.lowerBound, w), 2), height: 4)
                    .offset(x: x(a.lowerBound, w), y: rulerHeight - 5)
            }
        }
        .allowsHitTesting(false)
    }

    private func x(_ t: Double, _ w: Double) -> Double { t / editor.doc.duration * w }

    /// Snap a time to the playhead, markers, ends and other clips (8 px), unless ⌘ is held.
    private func snapped(_ t: Double, w: Double, excluding id: UUID? = nil, toPlayhead: Bool = true) -> Double {
        guard !NSEvent.modifierFlags.contains(.command) else { return editor.doc.snap(t) }
        let d = editor.doc
        let others = d.layers.filter { $0.id != id }.flatMap { [$0.inPoint, $0.outPoint] }
        let keys = editor.selectedIndex.map { d.layers[$0].keyTimes } ?? []
        return d.snap(snapTime(t, to: (toPlayhead ? [editor.time] : []) + [0, d.duration] + d.markers + others + keys, within: 8 / w * d.duration))
    }

    /// Playhead time for an x in the timeline, snapped to clip ends, markers and keys (not to itself, or it would stick).
    private func scrubTime(_ x: Double, w: Double) -> Double {
        snapped(min(max(x / w, 0), 1) * editor.doc.duration, w: w, toPlayhead: false)
    }

    /// Click or drag on the ruler or the playhead moves the playhead.
    private func scrub(w: Double) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline")).onChanged { g in
            editor.playing = false
            editor.time = scrubTime(g.location.x, w: w)
        }
    }

    private func ruler(w: Double) -> some View {
        // the smallest round step that keeps labels ≥ 48 px apart, so long projects don't print a smear of numbers
        let step = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300].first { $0 / max(editor.doc.duration, 0.1) * w >= 48 } ?? 600
        return ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: 0.0, through: editor.doc.duration, by: step)), id: \.self) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(step < 1 ? String(format: "%.1fs", s) : s >= 60 && step >= 60 ? "\(Int(s) / 60)m" : "\(Int(s))s").font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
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
        .gesture(scrub(w: w))
    }

    /// The line plus a head in the ruler; grabbable in a 14 px strip along its whole height.
    private func playhead(w: Double) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Palette.accent).frame(width: 2)
            UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 3)
                .fill(Palette.accent).frame(width: 12, height: 16)
        }
        .frame(width: 14)
        .contentShape(Rectangle())
        .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
        .gesture(scrub(w: w))
        .offset(x: x(editor.time, w) - 7)
        .id("playhead")
    }

    private func row(_ l: Layer, w: Double, cut: (from: UUID, kind: TransitionKind?)? = nil) -> some View {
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
                .contextMenu {
                    Button(tr("Potong di playhead")) { editor.selection = l.id; editor.splitSelected() }
                    Button(tr("Duplikat")) { editor.selection = l.id; editor.duplicateSelected() }
                    Divider()
                    Button(l.hidden ? tr("Tampilkan") : tr("Sembunyikan")) { editor.toggle(\.hidden, layer: l.id) }
                    Button(l.locked ? tr("Buka kunci") : tr("Kunci")) { editor.toggle(\.locked, layer: l.id) }
                    Button(tr("Area kerja = klip ini")) { editor.edit { $0.workArea = l.inPoint...l.outPoint } }
                    Divider()
                    Button(tr("Hapus"), role: .destructive) { editor.selection = l.id; editor.deleteSelected() }
                }
            handle(x: x(l.inPoint, w) - 4).gesture(trim(l, w: w) { d, v in
                d.trimIn(to: min(v, d.outPoint - 1 / fps)) // media clips skip into their footage, like CapCut
            })
            handle(x: x(l.outPoint, w) - 8).gesture(trim(l, w: w, out: true) { d, v in
                d.outPoint = max(min(v, d.media != nil ? d.maxOutPoint : .infinity), d.inPoint + 1 / fps)
            })
            if let cut { cutButton(cut, to: l, w: w) }
            if selected {
                ForEach(Array(l.keyTimes.enumerated()), id: \.offset) { _, kt in
                    Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 1)
                        .frame(width: 14, height: rowHeight)
                        .contentShape(Rectangle())
                        .offset(x: x(kt, w) - 7)
                        .gesture(keyGesture(l, kt, w: w))
                        .contextMenu {
                            Button(tr("Hapus keyframe di sini")) { editor.deleteKeys(at: kt, layer: l.id) }
                            Button(tr("Matikan semua animasi layer ini")) { editor.clearKeys(nil, layer: l.id) }
                        }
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

    /// One-click transition on the cut where this clip starts (CapCut-style); sits at the top of the row so trimming stays free below it.
    private func cutButton(_ cut: (from: UUID, kind: TransitionKind?), to l: Layer, w: Double) -> some View {
        Menu {
            ForEach(TransitionKind.allCases, id: \.self) { k in
                Button { editor.setTransition(k, from: cut.from, to: l.id) } label: {
                    if cut.kind == k { Label(tr(k.label), systemImage: "checkmark") } else { Text(tr(k.label)) }
                }
            }
            Divider()
            Button(tr("Tanpa transisi")) { editor.setTransition(nil, from: cut.from, to: l.id) }.disabled(cut.kind == nil)
        } label: {
            Image(systemName: cut.kind == nil ? "plus" : "arrow.left.arrow.right").font(.system(size: 8, weight: .bold))
                .foregroundStyle(cut.kind == nil ? AnyShapeStyle(Color.secondary) : AnyShapeStyle(Palette.onAccent))
                .frame(width: 16, height: 14)
                .background(cut.kind == nil ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Palette.accentFill), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .offset(x: x(l.inPoint, w) - 8, y: -7)
        .tip(cut.kind.map { tr("Transisi") + ": " + tr($0.label) } ?? tr("Tambah transisi di sambungan"))
    }

    private func handle(x: Double) -> some View {
        Color.white.opacity(0.001).frame(width: 12, height: rowHeight)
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
                if keyDrag == nil || g.translation == .zero {
                    if keyDrag == nil { clickedAgain = editor.doc.snap(editor.time) == kt }
                    keyDrag = (kt, kt); editor.beginGesture()
                }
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
            .onEnded { g in
                keyDrag = nil; editor.endGesture()
                if clickedAgain && abs(g.translation.width) < 3 { editor.deleteKeys(at: kt, layer: l.id) }
                clickedAgain = false
            }
    }
}

