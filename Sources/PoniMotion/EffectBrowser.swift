import SwiftUI
import MotionCore

/// Effect picker: grid of cards with a sample preview, and a live before/after of the hovered effect on the user's own layer.
struct EffectBrowser: View {
    let doc: Project
    let layerID: UUID
    var mediaRoot: URL? = nil
    let onPick: (EffectKind) -> Void
    @State private var query = ""
    @State private var category: EffectCategory?
    @State private var hovered: EffectKind?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                TextField(tr("Cari efek"), text: $query).textFieldStyle(.roundedBorder)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip(nil, tr("Semua"))
                        ForEach(EffectCategory.allCases, id: \.self) { chip($0, tr($0.label)) }
                    }
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        ForEach(kinds, id: \.self) { k in card(k) }
                    }
                }
            }
            .frame(width: 420)
            if let k = hovered ?? kinds.first { detail(k) }
        }
        .padding(14)
        .frame(height: 480)
    }

    private var kinds: [EffectKind] {
        EffectKind.allCases.filter { k in
            (category == nil || k.category == category) &&
            (query.isEmpty || tr(k.label).localizedCaseInsensitiveContains(query) || k.rawValue.localizedCaseInsensitiveContains(query))
        }
    }

    private func detail(_ k: EffectKind) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr(k.label)).font(.system(size: 16, weight: .semibold, design: .serif))
            Text(tr(k.blurb)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            EffectLivePreview(doc: doc, layerID: layerID, kind: k, mediaRoot: mediaRoot)
            Spacer(minLength: 0)
            Button { onPick(k) } label: {
                Label(tr("Tambahkan"), systemImage: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
                    .background(Palette.accentFill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 260)
    }

    private func chip(_ c: EffectCategory?, _ label: String) -> some View {
        let on = category == c
        return Button { withAnimation(Motion.snap) { category = c } } label: {
            Text(label).font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .foregroundStyle(on ? Palette.onAccent : .secondary)
                .background(on ? AnyShapeStyle(Palette.accentFill) : AnyShapeStyle(Color.primary.opacity(0.06)), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func card(_ k: EffectKind) -> some View {
        Button { onPick(k) } label: {
            VStack(spacing: 6) {
                ZStack {
                    Color.black.opacity(0.55)
                    if let img = EffectPreviews.image(k) {
                        Image(decorative: img, scale: 1).resizable().scaledToFit().padding(4)
                    }
                    if k.isTransform && k != .repeater { Image(systemName: "waveform.path").font(.system(size: 22)).foregroundStyle(.white.opacity(0.8)) }
                }
                .frame(height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(tr(k.label)).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .padding(6)
            .background(hovered == k ? AnyShapeStyle(Palette.accentFill.opacity(0.18)) : AnyShapeStyle(Color.primary.opacity(0.04)),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(hovered == k ? AnyShapeStyle(Palette.accentFill) : AnyShapeStyle(Palette.hairline)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { hovered = k } }
    }
}

/// The user's layer alone, before and after the effect, looping over the layer's time range.
struct EffectLivePreview: View {
    let doc: Project
    let layerID: UUID
    let kind: EffectKind
    var mediaRoot: URL?

    var body: some View {
        let before = EffectPreviews.isolate(doc, layerID), after = EffectPreviews.isolate(doc, layerID, adding: kind)
        let l = doc.layers.first { $0.id == layerID }
        let start = l?.inPoint ?? 0, span = max((l?.outPoint ?? doc.duration) - start, 1 / doc.fps)
        SwiftUI.TimelineView(.periodic(from: .now, by: 1 / 30)) { ctx in
            let t = doc.snap(start + ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: span))
            let crop = EffectPreviews.crop(doc, layerID, at: t, aspect: 260 / 140)
            VStack(alignment: .leading, spacing: 4) {
                Text("Sebelum").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                frame(before, t, crop)
                Text("Sesudah").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.ink)
                frame(after, t, crop)
            }
        }
    }

    private func frame(_ d: Project, _ t: Double, _ crop: CGRect) -> some View {
        let s = 260 / crop.width
        return SceneView(doc: d, time: t, mediaRoot: mediaRoot)
            .scaleEffect(s, anchor: .topLeading)
            .offset(x: -crop.minX * s, y: -crop.minY * s)
            .frame(width: 260, height: 140, alignment: .topLeading)
            .background(Color.black.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
    }
}

@MainActor enum EffectPreviews {
    private static var cache: [EffectKind: CGImage] = [:]

    /// Sample star with the effect at settings that make its result obvious.
    static func image(_ k: EffectKind) -> CGImage? {
        if let hit = cache[k] { return hit }
        let r = ImageRenderer(content: SceneView(doc: sample(k), time: 0.4))
        r.scale = 0.2 // 1080 px sample → 216 px card
        cache[k] = r.cgImage
        return cache[k]
    }

    static func sample(_ k: EffectKind?) -> Project {
        var d = Project(); d.aspect = .square; d.background = RGBA(0, 0, 0, 0)
        var l = Project.newLayer(.star, in: d)
        l.width = 600; l.height = 600
        l.tracks[.x] = Track(k == .repeater ? 300 : 540); l.tracks[.y] = Track(540)
        l.color = RGBA(0.2, 0.83, 0.6)
        l.fill = Fill(kind: .linear, color2: RGBA(0.22, 0.74, 0.97), angle: 45)
        if k == .chromaKey { l.color = RGBA(0, 1, 0); l.fill = Fill() }
        if k == .repeater { l.width = 300; l.height = 300 }
        l.effects = k.map { [Effect.showcase($0)] } ?? []
        d.layers = [l]
        return d
    }

    /// The project with only this layer (and the groups around / members inside it) visible, optionally with the effect added.
    static func isolate(_ doc: Project, _ id: UUID, adding k: EffectKind? = nil) -> Project {
        var d = doc
        let keep = Set([id] + doc.ancestors(of: id).map(\.id) + doc.descendants(of: id).map(\.id))
        for i in d.layers.indices {
            d.layers[i].solo = false
            if !keep.contains(d.layers[i].id) { d.layers[i].hidden = true }
            if let k, d.layers[i].id == id { d.layers[i].effects.append(Effect.showcase(k)) }
        }
        return d
    }

    /// Canvas rect around the layer, at the given aspect, roomy enough for glows, shadows and copies.
    static func crop(_ doc: Project, _ id: UUID, at t: Double, aspect: Double) -> CGRect {
        let b = doc.worldBounds(of: id, at: t) ?? CGRect(x: 0, y: 0, width: doc.width, height: doc.height)
        let w = max(b.width * 1.6, b.height * 1.6 * aspect, doc.width * 0.2)
        return CGRect(x: b.midX - w / 2, y: b.midY - w / aspect / 2, width: w, height: w / aspect)
    }
}

extension Effect {
    /// The effect at settings that show what it does (defaults are often subtle or neutral, e.g. hue 0).
    static func showcase(_ k: EffectKind) -> Effect {
        var e = Effect(kind: k)
        let over: [String: Double] = switch k {
        case .sharpen: ["sharpness": 2]
        case .brightnessContrast: ["brightness": 0.3, "contrast": 1.6]
        case .hueSaturation: ["hue": 120, "saturation": 1.4]
        case .exposure: ["ev": 1.5]
        case .vibrance: ["amount": 1]
        case .posterize: ["levels": 3]
        case .pixelate: ["size": 24]
        case .vignette: ["intensity": 2, "radius": 0.8]
        case .noise: ["amount": 0.5]
        case .twirl: ["angle": 270, "radius": 400]
        case .bulge: ["scale": 0.8, "radius": 300]
        case .wiggle: ["position": 40, "rotation": 15]
        case .rgbSplit: ["amount": 30]
        case .glitch: ["amount": 90, "slices": 10]
        case .shine: ["position": 0.3, "width": 120, "intensity": 1]
        case .halftone: ["size": 24]
        case .gradientOverlay: ["amount": 1]
        case .repeater: ["copies": 4, "offsetX": 160, "scale": 0.85, "opacityStep": 0.2]
        default: [:]
        }
        for (id, v) in over { e.params[id] = Track(v) }
        return e
    }
}

extension EffectKind {
    /// One sentence on what the effect does, shown in the browser.
    var blurb: String {
        switch self {
        case .gaussianBlur: "Mengaburkan layer secara merata, seperti lensa tidak fokus."
        case .directionalBlur: "Kabur ke satu arah, memberi kesan gerak cepat."
        case .zoomBlur: "Kabur memancar dari tengah, seperti kamera zoom tiba-tiba."
        case .sharpen: "Mempertegas detail dan tepi, cocok untuk foto/video yang lembek."
        case .brightnessContrast: "Membuat lebih terang/gelap dan menaikkan beda terang-gelap."
        case .hueSaturation: "Menggeser semua warna dan mengatur seberapa pekat warnanya."
        case .exposure: "Seperti mengatur cahaya kamera: naik = lebih terang."
        case .vibrance: "Menguatkan warna yang pucat tanpa membuat yang sudah pekat berlebihan."
        case .tint: "Mewarnai ulang dengan dua warna: bagian gelap dan bagian terang."
        case .blackWhite: "Menghapus warna jadi hitam-putih."
        case .invert: "Membalik warna seperti negatif film."
        case .posterize: "Mengurangi jumlah warna jadi blok-blok seperti poster."
        case .threshold: "Hanya hitam atau putih, tanpa abu-abu."
        case .glow: "Cahaya berpendar di sekitar bagian terang."
        case .dropShadow: "Bayangan di belakang layer supaya terlihat melayang."
        case .outline: "Garis tepi di sekeliling bentuk layer."
        case .pixelate: "Memecah jadi kotak-kotak piksel besar."
        case .vignette: "Menggelapkan pinggiran supaya fokus ke tengah."
        case .noise: "Menambah bintik grain seperti film lama."
        case .edges: "Hanya menyisakan garis tepi, seperti sketsa neon."
        case .chromaKey: "Menghapus satu warna (mis. layar hijau) jadi transparan."
        case .twirl: "Memutar bagian tengah seperti pusaran air."
        case .bulge: "Menggembungkan (atau mengempiskan) bagian tengah seperti lensa."
        case .rgbSplit: "Memisahkan warna merah dan biru ke samping, kesan layar/kamera rusak."
        case .glitch: "Potongan gambar melompat-lompat ke samping dengan pinggiran warna, gaya error digital."
        case .shine: "Kilatan cahaya yang menyapu di atas layer, cocok untuk logo dan teks emas."
        case .halftone: "Mengubah jadi titik-titik seperti cetakan koran atau komik."
        case .gradientOverlay: "Mewarnai layer dengan gradasi dua warna."
        case .kaleidoscope: "Mencerminkan bagian tengah berulang-ulang seperti kaleidoskop."
        case .wiggle: "Menggoyang posisi dan rotasi secara acak terus-menerus, tanpa keyframe."
        case .repeater: "Menggandakan layer berkali-kali dengan geser, putar, skala, dan pudar bertahap."
        case .breathe: "Membesar-mengecil pelan seperti bernapas, supaya karakter terlihat hidup."
        case .hop: "Melompat-lompat di tempat terus-menerus."
        case .sway: "Berayun ke kiri-kanan seperti bandul. Geser titik jangkar ke bawah supaya berayun dari kaki."
        case .float: "Melayang naik-turun pelan seperti balon."
        case .walk: "Langkah jalan: naik-turun kecil sambil miring bergantian. Gabungkan dengan gerak posisi."
        case .puffy: "Membuat bentuk, teks, atau ikon terlihat menggembung seperti lempung atau balon (claymorphism)."
        }
    }
}
