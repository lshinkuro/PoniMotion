import SwiftUI
import MotionCore

struct InspectorView: View {
    let editor: Editor
    @State private var tab = 0
    @State private var collapsed: Set<UUID> = []
    @State private var showBrowser = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let i = editor.selectedIndex {
                    let l = editor.doc.layers[i]
                    TabBar(selection: $tab, items: [(0, "Transform", "move.3d"), (1, "Style", "paintpalette.fill"), (2, "Efek", "sparkles")])
                    switch tab {
                    case 0: transform(l)
                    case 1: style(l)
                    default: effects(l)
                    }
                } else {
                    Card { Text("Pilih layer untuk mengedit").foregroundStyle(.secondary) }
                }
                project
            }
            .padding(12)
        }
    }

    // MARK: Transform

    private func transform(_ l: Layer) -> some View {
        let d = editor.doc
        let ranges: [Prop: ClosedRange<Double>] = [
            .x: -d.width...(2 * d.width), .y: -d.height...(2 * d.height), .scale: 0...5, .scaleX: 0...5, .scaleY: 0...5,
            .rotationX: -180...180, .rotationY: -180...180, .skewX: -60...60, .skewY: -60...60,
            .rotation: -720...720, .opacity: 0...1, .anchorX: 0...1, .anchorY: 0...1, .counter: 0...1_000_000,
        ]
        let rows = Prop.allCases.filter { ($0 != .reveal || l.kind == .text) && ($0 != .counter || l.text.contains("{n")) && ![.volume, .cropLeft, .cropRight, .cropTop, .cropBottom, .anchorX, .anchorY].contains($0) }.map { ($0, $0.label, ranges[$0] ?? 0...1) }
        return VStack(spacing: 12) {
            Card(title: "Transform", icon: "move.3d") {
                field("Ratakan") { // one layer: to the canvas; several: to each other
                    HStack(spacing: 2) {
                        ForEach(Editor.Align.allCases, id: \.self) { a in
                            Button { editor.align(a) } label: { Image(systemName: EditMenuItems.alignNames[a]!.1).frame(width: 22, height: 20) }
                                .buttonStyle(.plain).tip(EditMenuItems.alignNames[a]!.0)
                        }
                    }
                }
                field("Titik pusat") { // the pivot for rotation and scale; the layer stays in place (drag the circle on the canvas too)
                    Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                        ForEach(0..<3, id: \.self) { r in
                            GridRow {
                                ForEach(0..<3, id: \.self) { c in
                                    let ax = Double(c) / 2, ay = Double(r) / 2
                                    let on = abs(l.v(.anchorX, editor.time) - ax) < 0.01 && abs(l.v(.anchorY, editor.time) - ay) < 0.01
                                    Button { editor.setAnchor(ax, ay, layer: l.id) } label: {
                                        RoundedRectangle(cornerRadius: 2).fill(on ? Palette.accent : Color.primary.opacity(0.18)).frame(width: 12, height: 12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .tip("Titik pusat putar & skala")
                }
                ForEach(rows, id: \.0) { p, label, range in channelRow(l, .prop(p), label, range) }
            }
            Card(title: "Transisi", icon: "rectangle.righthalf.inset.filled.arrow.right") {
                transitionRow(l, out: false)
                transitionRow(l, out: true)
            }
            Card(title: "Animasi", icon: "wand.and.stars") {
                ForEach([false, true], id: \.self) { out in
                    field(out ? "Keluar" : "Masuk") {
                        Menu(tr("Pilih…")) {
                            ForEach(AnimPreset.allCases.filter { $0 != .typewriter || l.kind == .text }, id: \.self) { p in
                                Button(tr(p.label)) { editor.applyPreset(p, out: out, layer: l.id) }
                            }
                        }
                    }
                }
            }
        }
    }

    /// Slider + number + ◆ keyframe toggle + easing menu for one animatable curve.
    private func channelRow(_ l: Layer, _ ch: Channel, _ label: String, _ range: ClosedRange<Double>) -> some View {
        let t = editor.doc.snap(editor.time)
        let fallback = if case .prop(let p) = ch { p.fallback } else { 0.0 }
        let track = l.track(ch) ?? Track(fallback)
        let key = track.keys[t]
        let value = Binding(get: { track.value(at: editor.time) }, set: { editor.setValue(ch, $0, layer: l.id) })
        func change(_ f: @escaping (inout Track) -> Void) {
            editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i].updateTrack(ch, f) } }
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button { change { $0.toggleKey(at: t) } } label: {
                    Image(systemName: key != nil ? "diamond.fill" : "diamond")
                        .foregroundStyle(key != nil ? Palette.ink : track.keys.isEmpty ? Color.secondary : Palette.accent.opacity(0.6))
                }
                .buttonStyle(.plain)
                .tip(key != nil ? "Hapus keyframe" : "Tambah keyframe")
                Text(tr(label)).font(.system(size: 12, weight: .medium))
                Spacer()
                if let key {
                    Menu(tr(key.easing.label)) {
                        ForEach(Easing.allCases.filter { $0 != .custom }, id: \.self) { e in
                            Button(tr(e.label)) { change { $0.setEasing(e, at: t); $0.keys[t]?.bezier = nil } }
                        }
                    }
                    .menuStyle(.borderlessButton).fixedSize().font(.system(size: 11)).tip("Easing")
                }
                TextField("", value: value, format: .number.precision(.fractionLength(0...2)))
                    .textFieldStyle(.roundedBorder).frame(width: 70).multilineTextAlignment(.trailing)
            }
            Slider(value: value, in: range) { editing in editing ? editor.beginGesture() : editor.endGesture() }
                .controlSize(.small).tint(Palette.accent)
        }
    }

    // MARK: Effects

    private func effects(_ l: Layer) -> some View {
        VStack(spacing: 12) {
            Button { showBrowser = true } label: {
                Label(tr("Tambah efek"), systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(Palette.accentFill, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.sheen, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showBrowser, arrowEdge: .leading) {
                EffectBrowser(doc: editor.doc, layerID: l.id, mediaRoot: editor.mediaRoot) { k in changeEffects(l) { $0.append(Effect.showcase(k)) }; showBrowser = false }
            }
            Menu {
                ForEach(FilterPreset.allCases, id: \.self) { f in Button(tr(f.label)) { editor.applyFilter(f) } }
            } label: { Label(tr("Filter cepat"), systemImage: "camera.filters") }
            .menuStyle(.borderlessButton).fixedSize()
            if l.effects.isEmpty {
                Card { Text("Belum ada efek.").foregroundStyle(.secondary) }
            }
            ForEach(Array(l.effects.enumerated()), id: \.element.id) { i, e in effectCard(l, e, index: i) }
        }
    }

    private func effectCard(_ l: Layer, _ e: Effect, index i: Int) -> some View {
        let open = !collapsed.contains(e.id)
        return Card {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(get: { e.enabled }, set: { on in changeEffects(l) { $0[i].enabled = on } }))
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden().tint(Palette.accent).tip("Aktif")
                Button { withAnimation(Motion.snap) { if open { collapsed.insert(e.id) } else { collapsed.remove(e.id) } } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                        Text(tr(e.kind.label)).font(.system(size: 12, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                Button { changeEffects(l) { $0.swapAt(i, i - 1) } } label: { Image(systemName: "arrow.up") }
                    .buttonStyle(.plain).disabled(i == 0).tip("Naikkan")
                Button { changeEffects(l) { $0.swapAt(i, i + 1) } } label: { Image(systemName: "arrow.down") }
                    .buttonStyle(.plain).disabled(i == l.effects.count - 1).tip("Turunkan")
                Button { changeEffects(l) { $0.remove(at: i) } } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).tip("Hapus efek")
            }
            .foregroundStyle(.secondary)
            if open {
                ForEach(e.kind.params, id: \.id) { p in channelRow(l, .effect(e.id, p.id), p.label, p.range) }
                ForEach(e.kind.colors, id: \.id) { c in
                    field(c.label) {
                        colorPicker(e.colors[c.id] ?? c.def, key: "\(e.id)\(c.id)") { rgba in changeEffects(l) { $0[i].colors[c.id] = rgba } }
                        Spacer()
                    }
                }
            }
        }
        .opacity(e.enabled ? 1 : 0.6)
    }

    private func changeEffects(_ l: Layer, _ f: @escaping (inout [Effect]) -> Void) {
        editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { f(&d.layers[i].effects) } }
    }

    private func colorPicker(_ c: RGBA, key: String, _ set: @escaping (RGBA) -> Void) -> some View {
        ColorPicker("", selection: Binding(get: { Color(c) }, set: { new in
            let n = NSColor(new).usingColorSpace(.sRGB) ?? .white
            set(RGBA(n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent))
        })).labelsHidden()
    }

    // MARK: Style

    private func style(_ l: Layer) -> some View {
        VStack(spacing: 12) {
            if l.kind == .video || l.kind == .audio { media(l) }
            if l.kind == .three || l.kind == .html {
                Card(title: l.kind == .three ? "Kode 3D (three.js)" : "Kode animasi (HTML/CSS)", icon: l.kind == .three ? "cube.fill" : "chevron.left.forwardslash.chevron.right") {
                    TextEditor(text: Binding(get: { l.code ?? "" }, set: { new in
                        editor.edit("code") { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i].code = new } }
                    }))
                    .font(.system(size: 11, design: .monospaced)).frame(height: 260)
                    .scrollContentBackground(.hidden).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    if let err = WebFrames.error(l.id) { Text(err).font(.system(size: 11)).foregroundStyle(.red) }
                    Text(tr(l.kind == .three ? "Ubah ukuran layer = ukuran gambar 3D. Kode mengembalikan t => { … } yang menggerakkan adegan pada detik t."
                         : "Ukuran layer = ukuran halaman. Animasi CSS (@keyframes) diputar sesuai timeline; function update(t) opsional untuk angka dan hitungan."))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            if l.kind == .video || l.kind == .image {
                Card(title: "Bingkai", icon: "crop") {
                    channelRow(l, .prop(.cropLeft), "Potong kiri", 0...0.95)
                    channelRow(l, .prop(.cropRight), "Potong kanan", 0...0.95)
                    channelRow(l, .prop(.cropTop), "Potong atas", 0...0.95)
                    channelRow(l, .prop(.cropBottom), "Potong bawah", 0...0.95)
                    HStack(spacing: 16) {
                        Toggle(tr("Balik ↔"), isOn: layerBinding(l, \.flipX, "flipX"))
                        Toggle(tr("Balik ↕"), isOn: layerBinding(l, \.flipY, "flipY"))
                    }
                    Toggle(tr("Latar blur (isi kanvas)"), isOn: layerBinding(l, \.blurFill, "blurFill"))
                    if let data = l.imageData, l.symbol == nil {
                        Button(tr("Hapus latar (jadikan stiker)")) { editor.cutOut(l.id, data) }
                            .help(tr("Membuang latar foto, menyisakan orang, hewan, atau benda di depan"))
                    }
                }
                .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
            }
            Card(title: "Style", icon: "paintpalette.fill") {
                field("Nama") { TextField("", text: layerBinding(l, \.name, "name")) }
                if ![.image, .group, .video, .audio].contains(l.kind) || l.symbol != nil {
                    field("Gaya cepat") {
                        Menu(tr("Pilih…")) {
                            ForEach(StylePreset.allCases, id: \.self) { p in
                                Button(tr(p.label)) { editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { p.apply(to: &d.layers[i]) } } }
                            }
                        }
                    }
                }
                if l.kind == .text {
                    field("Teks") { TextField("", text: layerBinding(l, \.text, "text"), axis: .vertical).lineLimit(1...5) }
                    field("Font") {
                        Menu(l.fontName ?? tr("Sistem (tebal)")) {
                            Button(tr("Sistem (tebal)")) { set(l, \.fontName, nil) }
                            Divider()
                            ForEach(NSFontManager.shared.availableFontFamilies, id: \.self) { f in Button(f) { set(l, \.fontName, f) } }
                        }
                    }
                    number("Ukuran font", l, \.fontSize, 8...600)
                    field("Rata") {
                        Picker("", selection: layerBinding(l, \.alignment, "align")) {
                            Image(systemName: "text.alignleft").tag(TextAlign.leading)
                            Image(systemName: "text.aligncenter").tag(TextAlign.center)
                            Image(systemName: "text.alignright").tag(TextAlign.trailing)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    number("Spasi huruf", l, \.tracking, -20...100)
                    if l.text.contains("\n") { number("Spasi baris", l, \.lineSpacing, -50...200) }
                    Toggle(tr("Kotak latar"), isOn: layerBinding(l, \.textBox.on, "textBox")).toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
                    if l.textBox.on {
                        field("Warna kotak") { colorPicker(l.textBox.color, key: "box") { c in set(l, \.textBox.color, c) }; Spacer() }
                        number("Jarak tepi", l, \.textBox.padding, 0...200)
                        number("Sudut", l, \.textBox.radius, 0...200)
                    }
                } else if l.kind == .path {
                    Toggle(tr("Path tertutup"), isOn: layerBinding(l, \.closed, "closed")).toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
                    HStack {
                        Button(tr("Tambah titik")) { editor.insertPointAfterSelected() }
                        Button(tr("Hapus titik")) { editor.deleteSelectedPoint() }.disabled(editor.selectedPoint == nil)
                    }
                    .controlSize(.small)
                    Text("Seret titik/handle di kanvas · ⌥ = handle bebas · klik ganda = halus/sudut")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                } else if l.kind != .group {
                    number("Lebar", l, \.width, 1...4000)
                    number("Tinggi", l, \.height, 1...4000)
                }
                if l.kind == .rectangle { number("Sudut", l, \.cornerRadius, 0...500) }
                if l.pathPoints() != nil {
                    Button { editor.convertSelectedToPath() } label: { Label(tr("Ubah ke path"), systemImage: "scribble.variable") }
                        .controlSize(.small).tip("Jadikan bezier yang titiknya bisa diedit")
                }
                if l.kind == .star || l.kind == .polygon {
                    field(l.kind == .star ? "Ujung" : "Sisi") {
                        Stepper(value: layerBinding(l, \.sides, "sides"), in: 3...24) { Text("\(l.sides)").font(.system(.body, design: .monospaced)) }
                    }
                }
                if l.kind == .star { number("Dalam", l, \.innerRadius, 0.05...0.95) }
            }
            Card(title: "Komposit", icon: "square.2.layers.3d") {
                field("Blend") {
                    Picker("", selection: layerBinding(l, \.blend, "blend")) {
                        ForEach(MotionCore.BlendMode.allCases, id: \.self) { Text(tr($0.label)).tag($0) }
                    }
                    .labelsHidden()
                }
                field("Parent") {
                    let choices = editor.parentChoices(for: l.id)
                    Same(state: [l.id, l.parent] + choices.flatMap { [$0.id, $0.name] as [AnyHashable] }, content: // a menu of every layer is slow to rebuild on each drag tick
                        Picker("", selection: Binding(get: { l.parent }, set: { editor.setParent(l.id, to: $0) })) {
                            Text(tr("Tidak ada")).tag(UUID?.none)
                            ForEach(choices) { p in Text(p.name).tag(UUID?.some(p.id)) }
                        }
                        .labelsHidden()
                    ).equatable()
                }
                Toggle(tr("Klip ke layer di bawahnya"), isOn: layerBinding(l, \.mask, "mask"))
                    .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
            }
            if l.kind == .text {
                Card(title: "Animasi huruf", icon: "character.cursor.ibeam") {
                    field("Jenis") {
                        Picker("", selection: layerBinding(l, \.letterAnim.kind, "letterKind")) {
                            ForEach(LetterAnimation.Kind.allCases, id: \.self) { Text(tr($0.label)).tag($0) }
                        }
                        .labelsHidden()
                    }
                    if l.letterAnim.kind != .none {
                        field("Urutan") {
                            Picker("", selection: layerBinding(l, \.letterAnim.order, "letterOrder")) {
                                ForEach(LetterAnimation.Order.allCases, id: \.self) { Text(tr($0.label)).tag($0) }
                            }
                            .labelsHidden()
                        }
                        number("Jeda antar huruf", l, \.letterAnim.stagger, 0...0.5)
                        number("Durasi per huruf", l, \.letterAnim.duration, 0.05...3)
                        Toggle(tr("Juga saat keluar"), isOn: layerBinding(l, \.letterAnim.exit, "letterExit"))
                            .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
                    }
                }
            }
            if ![.group, .audio].contains(l.kind) {
                Card(title: "3D & Bayangan", icon: "cube.fill") {
                    number("Tebal 3D", l, \.depth.amount, 0...200)
                    if l.depth.amount > 0 {
                        number("Arah", l, \.depth.angle, -180...180)
                        field("Warna") { colorPicker(l.depth.color, key: "depth") { c in set(l, \.depth.color, c) }; Spacer() }
                        Toggle(tr("Bayangan panjang (memudar)"), isOn: layerBinding(l, \.depth.fade, "depthFade"))
                            .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
                    }
                    Text("Putar 3D X/Y ada di tab Transform.").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            if ![.image, .group, .video, .audio].contains(l.kind) || l.symbol != nil {
                Card(title: "Isi", icon: "drop.fill") {
                    field("Jenis") {
                        Picker("", selection: layerBinding(l, \.fill.kind, "fillKind")) {
                            Text("Solid").tag(Fill.Kind.solid)
                            Text("Linear").tag(Fill.Kind.linear)
                            Text("Radial").tag(Fill.Kind.radial)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    field(l.fill.kind == .solid ? "Warna" : "Warna 1") {
                        colorPicker(l.color, key: "color") { c in set(l, \.color, c) }
                        if l.fill.kind != .solid {
                            Text(tr("Warna 2")).font(.system(size: 12, weight: .medium)).padding(.leading, 12)
                            colorPicker(l.fill.color2, key: "color2") { c in set(l, \.fill.color2, c) }
                        }
                        Spacer()
                    }
                    if l.fill.kind == .linear { number("Arah", l, \.fill.angle, -180...180) }
                }
                if l.symbol == nil {
                    Card(title: "Garis", icon: "square.dashed") {
                        number("Tebal", l, \.stroke.width, 0...60)
                        field("Warna") { colorPicker(l.stroke.color, key: "stroke") { c in set(l, \.stroke.color, c) }; Spacer() }
                    }
                }
            }
        }
    }

    private func transitionRow(_ l: Layer, out: Bool) -> some View {
        let kp: WritableKeyPath<Layer, MotionCore.Transition?> = out ? \.transitionOut : \.transitionIn
        let cur = l[keyPath: kp]
        return VStack(alignment: .leading, spacing: 4) {
            field(out ? "Keluar" : "Masuk") {
                Menu(cur.map { tr($0.kind.label) } ?? tr("Tidak ada")) {
                    Button(tr("Tidak ada")) { set(l, kp, MotionCore.Transition?.none) }
                    Divider()
                    ForEach(TransitionKind.allCases, id: \.self) { k in Button(tr(k.label)) { set(l, kp, MotionCore.Transition(kind: k, duration: cur?.duration ?? 0.5)) } }
                }
            }
            if let cur {
                field("Durasi") {
                    Slider(value: Binding(get: { cur.duration }, set: { v in set(l, kp, MotionCore.Transition(kind: cur.kind, duration: v)) }), in: 0.1...2) { e in
                        e ? editor.beginGesture() : editor.endGesture()
                    }
                    .controlSize(.small).tint(Palette.accent)
                    Text(String(format: "%.1fs", cur.duration)).font(.system(size: 11, design: .monospaced)).frame(width: 36)
                }
            }
        }
    }

    private func media(_ l: Layer) -> some View {
        Card(title: "Media", icon: l.kind == .video ? "film" : "waveform") {
            field("Kecepatan") {
                HStack {
                    Slider(value: Binding(get: { l.speed }, set: { editor.setSpeed($0, layer: l.id) }), in: 0.1...10) { e in e ? editor.beginGesture() : editor.endGesture() }
                        .controlSize(.small).tint(Palette.accent)
                    Text(String(format: "%.1f×", l.speed)).font(.system(size: 11, design: .monospaced)).frame(width: 40, alignment: .trailing)
                }
            }
            field("Mulai") {
                HStack {
                    Slider(value: Binding(get: { l.sourceIn }, set: { v in
                        editor.edit("\(l.id)srcin") { d in
                            guard let i = d.layers.firstIndex(where: { $0.id == l.id }) else { return }
                            d.layers[i].sourceIn = v
                            d.layers[i].outPoint = max(min(d.layers[i].outPoint, d.layers[i].maxOutPoint), d.layers[i].inPoint + 1 / d.fps)
                        }
                    }), in: 0...max(l.mediaDuration - 0.05, 0.05)) { e in e ? editor.beginGesture() : editor.endGesture() }
                        .controlSize(.small).tint(Palette.accent)
                    Text(String(format: "%.2fs", l.sourceIn)).font(.system(size: 11, design: .monospaced)).frame(width: 46, alignment: .trailing)
                }
            }
            HStack(spacing: 16) {
                Toggle(tr("Putar mundur"), isOn: layerBinding(l, \.reversed, "reversed"))
                if l.hasAudio { Toggle(tr("Bisukan"), isOn: layerBinding(l, \.muted, "muted")) }
            }
            .toggleStyle(.switch).controlSize(.small).tint(Palette.accent)
            if l.hasAudio && !l.muted { channelRow(l, .prop(.volume), "Volume", 0...1) }
            if l.kind == .video && l.hasAudio && !l.muted {
                Button { editor.extractAudio() } label: { Label(tr("Pisahkan audio"), systemImage: "waveform.badge.plus") }.controlSize(.small)
            }
        }
    }

    private func set<V>(_ l: Layer, _ kp: WritableKeyPath<Layer, V>, _ v: V) {
        editor.edit("\(l.id)\(kp)") { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i][keyPath: kp] = v } }
    }

    private func layerBinding<V>(_ l: Layer, _ kp: WritableKeyPath<Layer, V>, _ key: String) -> Binding<V> {
        Binding(get: { l[keyPath: kp] }, set: { v in
            editor.edit("\(l.id)\(key)") { d in
                if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i][keyPath: kp] = v }
            }
        })
    }

    private func number(_ label: String, _ l: Layer, _ kp: WritableKeyPath<Layer, Double>, _ range: ClosedRange<Double>) -> some View {
        let b = layerBinding(l, kp, label)
        return field(label) {
            HStack {
                Slider(value: b, in: range) { editing in editing ? editor.beginGesture() : editor.endGesture() }
                    .controlSize(.small).tint(Palette.accent)
                TextField("", value: b, format: .number.precision(.fractionLength(0...1)))
                    .textFieldStyle(.roundedBorder).frame(width: 60).multilineTextAlignment(.trailing)
            }
        }
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack {
            Text(tr(label)).font(.system(size: 12, weight: .medium)).frame(width: 80, alignment: .leading)
            content()
        }
    }

    // MARK: Project

    private var project: some View {
        Card(title: "Project", icon: "film") {
            field("Background") {
                ColorPicker("", selection: Binding(
                    get: { Color(editor.doc.background) },
                    set: { c in
                        let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
                        editor.edit("background") { $0.background = RGBA(n.redComponent, n.greenComponent, n.blueComponent, n.alphaComponent) }
                    })).labelsHidden()
                Spacer()
            }
            field("Durasi") {
                Stepper(value: Binding(get: { editor.doc.duration }, set: { v in
                    editor.edit("duration") { d in
                        let grow = d.duration
                        d.duration = v
                        // layers that ran to the old end keep running to the new end
                        for i in d.layers.indices where d.layers[i].outPoint >= grow { d.layers[i].outPoint = v }
                        for i in d.layers.indices { d.layers[i].outPoint = min(d.layers[i].outPoint, v) }
                    }
                    editor.time = min(editor.time, v)
                }), in: 1...60, step: 0.5) {
                    Text(String(format: "%.1f s", editor.doc.duration)).font(.system(.body, design: .monospaced))
                }
            }
        }
    }
}

extension EffectCategory {
    var label: String {
        switch self {
        case .blur: "Blur"
        case .color: "Warna"
        case .stylize: "Gaya"
        case .keying: "Keying"
        case .distort: "Distorsi"
        case .motion: "Gerak"
        }
    }
}

extension Easing {
    var label: String {
        switch self {
        case .linear: "Linear"
        case .easeIn: "Ease in"
        case .easeOut: "Ease out"
        case .easeInOut: "Ease in-out"
        case .bounce: "Pantul"
        case .hold: "Tahan"
        case .easyEase: "Easy Ease"
        case .back: "Lewat"
        case .elastic: "Elastis"
        case .custom: "Kurva"
        }
    }
}
