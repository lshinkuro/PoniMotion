import SwiftUI
import MotionCore

/// One animatable curve of a layer: a transform property or an effect parameter.
enum Channel: Hashable {
    case prop(Prop)
    case effect(UUID, String)
}

extension Layer {
    func track(_ c: Channel) -> Track? {
        switch c {
        case .prop(let p): tracks[p]
        case .effect(let id, let param): effects.first { $0.id == id }?.params[param]
        }
    }

    mutating func updateTrack(_ c: Channel, _ f: (inout Track) -> Void) {
        switch c {
        case .prop(let p): f(&tracks[p, default: Track(p.fallback)]) // older files may lack a track (reveal)
        case .effect(let id, let param):
            if let i = effects.firstIndex(where: { $0.id == id }), effects[i].params[param] != nil { f(&effects[i].params[param]!) }
        }
    }

    /// Curves that have keyframes, with their display names.
    var animatedChannels: [(channel: Channel, name: String)] {
        Prop.allCases.filter { !(tracks[$0]?.keys.isEmpty ?? true) }.map { (.prop($0), tr($0.label)) }
            + effects.flatMap { e in
                e.kind.params.filter { !(e.params[$0.id]?.keys.isEmpty ?? true) }
                    .map { (Channel.effect(e.id, $0.id), "\(tr(e.kind.label)) · \(tr($0.label))") }
            }
    }
}

extension Prop {
    var label: String {
        switch self {
        case .x: "X"
        case .y: "Y"
        case .scale: "Skala"
        case .scaleX: "Skala X"
        case .scaleY: "Skala Y"
        case .rotationX: "Putar 3D X"
        case .rotationY: "Putar 3D Y"
        case .skewX: "Miring X"
        case .skewY: "Miring Y"
        case .rotation: "Rotasi"
        case .opacity: "Opasitas"
        case .anchorX: "Anchor X"
        case .anchorY: "Anchor Y"
        case .reveal: "Ketik"
        case .volume: "Volume"
        case .cropLeft: "Potong kiri"
        case .cropRight: "Potong kanan"
        case .cropTop: "Potong atas"
        case .cropBottom: "Potong bawah"
        case .counter: "Angka"
        }
    }
}

/// After Effects-style value graph: drag keys (time + value), drag bezier handles, presets per key.
struct GraphEditorView: View {
    let editor: Editor
    @State private var channel: Channel?
    @State private var selectedKey: Double?
    @State private var frozen: ClosedRange<Double>? // value range held still while dragging
    @State private var dragKey: (orig: Double, cur: Double)?

    var body: some View {
        if let i = editor.selectedIndex {
            let l = editor.doc.layers[i], chans = l.animatedChannels
            let ch = chans.first { $0.channel == channel }?.channel ?? chans.first?.channel
            HStack(spacing: 0) {
                List(chans, id: \.channel, selection: Binding(get: { ch }, set: { channel = $0; selectedKey = nil; frozen = nil })) { c in
                    Text(c.name).font(.system(size: 11)).tag(c.channel)
                }
                .listStyle(.sidebar)
                .frame(width: 170)
                if let ch, let track = l.track(ch) {
                    VStack(spacing: 0) {
                        presets(l, ch, track)
                        GeometryReader { geo in graph(l, ch, track, size: geo.size) }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                    }
                } else {
                    placeholder("Belum ada keyframe. Tambah ◆ di Inspector.")
                }
            }
        } else {
            placeholder("Pilih layer untuk melihat kurvanya")
        }
    }

    private func placeholder(_ s: String) -> some View {
        Text(tr(s)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Presets

    private func presets(_ l: Layer, _ ch: Channel, _ track: Track) -> some View {
        HStack(spacing: 6) {
            ForEach([Easing.linear, .easyEase, .easeIn, .easeOut, .back, .elastic, .bounce, .hold], id: \.self) { e in
                let on = selectedKey.flatMap { track.keys[$0]?.easing } == e
                Button(tr(e.label)) { apply(e, l, ch) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(on ? Palette.onAccent : .secondary)
                    .background(on ? AnyShapeStyle(Palette.accentFill) : AnyShapeStyle(Color.primary.opacity(0.06)), in: Capsule())
                    .tip(selectedKey == nil ? "Terapkan ke semua keyframe" : "Terapkan ke keyframe terpilih")
            }
            Spacer()
            Button(tr("Pas")) { frozen = nil }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary).tip("Sesuaikan tampilan")
        }
        .padding(.horizontal, 12).padding(.top, 8)
    }

    private func apply(_ e: Easing, _ l: Layer, _ ch: Channel) {
        editor.edit { d in
            guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
            d.layers[i].updateTrack(ch) { t in
                for k in t.keys.keys where selectedKey == nil || k == selectedKey { t.keys[k]!.easing = e; t.keys[k]!.bezier = nil }
            }
        }
    }

    // MARK: Graph

    private func range(_ track: Track) -> ClosedRange<Double> {
        if let frozen { return frozen }
        let d = editor.doc.duration
        let vs = (0...200).map { track.value(at: Double($0) / 200 * d) } + track.keys.values.map(\.value)
        var lo = vs.min()!, hi = vs.max()!
        if hi - lo < 1e-6 { lo -= 1; hi += 1 }
        let pad = (hi - lo) * 0.12
        return (lo - pad)...(hi + pad)
    }

    private func graph(_ l: Layer, _ ch: Channel, _ track: Track, size: CGSize) -> some View {
        let r = range(track), d = editor.doc.duration
        func pt(_ t: Double, _ v: Double) -> CGPoint {
            CGPoint(x: t / d * size.width, y: size.height - (v - r.lowerBound) / (r.upperBound - r.lowerBound) * size.height)
        }
        func tv(_ p: CGPoint) -> (t: Double, v: Double) {
            (p.x / size.width * d, r.lowerBound + (size.height - p.y) / size.height * (r.upperBound - r.lowerBound))
        }
        let keys = track.keys.sorted { $0.key < $1.key }
        return ZStack(alignment: .topLeading) {
            // grid: one line per second, zero line if in range
            Path { p in
                for s in 0...Int(d) { p.move(to: pt(Double(s), r.lowerBound)); p.addLine(to: pt(Double(s), r.upperBound)) }
                if r.contains(0) { p.move(to: pt(0, 0)); p.addLine(to: pt(d, 0)) }
            }
            .stroke(Palette.hairline, lineWidth: 1)
            Path { p in
                for i in 0...400 {
                    let t = Double(i) / 400 * d, q = pt(t, track.value(at: t))
                    i == 0 ? p.move(to: q) : p.addLine(to: q)
                }
            }
            .stroke(Palette.accentFill, lineWidth: 2)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { loc in addKey(at: tv(loc), l, ch) }
            Rectangle().fill(Palette.accent.opacity(0.6)).frame(width: 1, height: size.height).offset(x: editor.time / d * size.width)
                .allowsHitTesting(false)
            // handles of the selected key: outgoing (its own bezier) and incoming (previous key's bezier)
            if let sk = selectedKey, let idx = keys.firstIndex(where: { $0.key == sk }) {
                if idx + 1 < keys.count { handle(l, ch, keys[idx], keys[idx + 1], out: true, pt: pt, tv: tv) }
                if idx > 0 { handle(l, ch, keys[idx - 1], keys[idx], out: false, pt: pt, tv: tv) }
            }
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                let on = k.key == selectedKey
                Circle().fill(on ? Palette.accent : Color.white).frame(width: on ? 11 : 9, height: on ? 11 : 9)
                    .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 1))
                    .frame(width: 18, height: 18).contentShape(Rectangle())
                    .position(pt(k.key, k.value.value))
                    .gesture(keyDrag(l, ch, k.key, r: r, tv: tv))
            }
        }
        .frame(width: size.width, height: size.height)
        .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func handle(_ l: Layer, _ ch: Channel, _ a: (key: Double, value: Key), _ b: (key: Double, value: Key), out: Bool,
                        pt: @escaping (Double, Double) -> CGPoint, tv: @escaping (CGPoint) -> (t: Double, v: Double)) -> some View {
        if let bez = a.value.easing == .custom ? (a.value.bezier ?? [0, 0, 1, 1]) : a.value.easing.bezier {
            let from = (t: a.key, v: a.value.value), to = (t: b.key, v: b.value.value)
            let h = handles(bez, from: from, to: to)
            let anchor = out ? pt(from.t, from.v) : pt(to.t, to.v)
            let tip = out ? pt(h.out.t, h.out.v) : pt(h.in.t, h.in.v)
            Path { p in p.move(to: anchor); p.addLine(to: tip) }.stroke(Palette.accent2.opacity(0.8), lineWidth: 1).allowsHitTesting(false)
            Circle().fill(Palette.accent2).frame(width: 9, height: 9).frame(width: 18, height: 18).contentShape(Rectangle())
                .position(tip)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if frozen == nil { frozen = range(l.track(ch)!); editor.beginGesture() }
                        let p = tv(g.location)
                        let new = out ? bezierFromHandles(out: p, in: h.in, from: from, to: to, keeping: bez)
                                      : bezierFromHandles(out: h.out, in: p, from: from, to: to, keeping: bez)
                        editor.edit("\(l.id)curve") { d in
                            guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
                            d.layers[i].updateTrack(ch) { t in t.keys[a.key]?.easing = .custom; t.keys[a.key]?.bezier = new }
                        }
                    }
                    .onEnded { _ in frozen = nil; editor.endGesture() })
        }
    }

    private func keyDrag(_ l: Layer, _ ch: Channel, _ kt: Double, r: ClosedRange<Double>,
                         tv: @escaping (CGPoint) -> (t: Double, v: Double)) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { g in
                if dragKey == nil || g.translation == .zero {
                    dragKey = (kt, kt); frozen = r; selectedKey = kt; editor.beginGesture()
                }
                guard var drag = dragKey else { return }
                let p = tv(g.location), to = editor.doc.snap(p.t)
                editor.edit("\(l.id)curve") { d in
                    guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
                    d.layers[i].updateTrack(ch) { t in
                        if to != drag.cur, t.keys[to] == nil { t.moveKey(from: drag.cur, to: to); drag.cur = to } // never onto another key
                        t.keys[drag.cur]?.value = p.v
                    }
                }
                dragKey = drag
                selectedKey = drag.cur
                editor.playing = false
                editor.time = drag.cur
            }
            .onEnded { _ in dragKey = nil; frozen = nil; editor.endGesture() }
    }

    private func addKey(at p: (t: Double, v: Double), _ l: Layer, _ ch: Channel) {
        let t = editor.doc.snap(p.t)
        editor.edit { d in
            guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
            d.layers[i].updateTrack(ch) { $0.keys[t] = Key(value: p.v) }
        }
        selectedKey = t
    }
}

/// Bottom panel: Timeline | Grafik.
struct BottomPanel: View {
    let editor: Editor
    @AppStorage("layout.bottomTab") private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TabBar(selection: $tab, items: [(0, "Timeline", "timeline.selection"), (1, "Grafik", "point.topleft.down.to.point.bottomright.curvepath")])
                    .frame(width: 260)
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if tab == 0 { TimelineView(editor: editor) } else { GraphEditorView(editor: editor) }
        }
    }
}

extension LetterAnimation.Kind {
    var label: String {
        switch self {
        case .none: "Tidak ada"
        case .fade: "Muncul"
        case .rise: "Naik"
        case .drop: "Turun"
        case .slide: "Geser"
        case .pop: "Pop"
        case .blur: "Blur"
        case .spin: "Putar"
        case .wave: "Gelombang"
        }
    }
}

extension LetterAnimation.Order {
    var label: String {
        switch self {
        case .forward: "Maju"
        case .backward: "Mundur"
        case .center: "Dari tengah"
        case .random: "Acak"
        }
    }
}
