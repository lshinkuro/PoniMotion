import SwiftUI
import Security
import MotionCore

// MARK: Scene spec the model returns (structured output)

/// What Claude returns for a prompt: a scene in plain terms (hex colours, centre positions, keyframes).
/// Everything is validated and clamped in `apply` before it touches the project.
struct AISpec: Codable {
    struct KF: Codable { var property: String; var time: Double; var value: Double; var easing: String }
    struct Param: Codable { var name: String; var value: Double }
    struct FX: Codable { var kind: String; var params: [Param] }
    struct L: Codable {
        var name, kind, text, color, color2, fill: String
        var width, height, cornerRadius, fontSize, x, y, rotation, scale, opacity, inPoint, outPoint: Double
        var keyframes: [KF]
        var effects: [FX]
        // look (optional so older replies and fixtures still decode; the schema requires them)
        var style, font, strokeColor, depthColor, blend, transitionIn, transitionOut, letterAnimation, letterOrder, stickerStyle: String?
        var strokeWidth, depth, gradientAngle, sides, letterSpacing, transitionDuration: Double?
        var textBox, cutout: Bool?
    }
    struct Scene: Codable { var narration: String; var duration: Double }
    /// "Edit this project" mode: a change to a layer that already exists, addressed by its short id.
    struct Change: Codable { var field: String; var number: Double; var text: String }
    struct Edit: Codable { var layer: String; var action: String; var at: Double; var changes: [Change]; var keyframes: [KF]; var effects: [FX] }
    var summary: String
    var duration: Double
    var background: String
    var layers: [L]
    var scenes: [Scene]? // story mode: narrated scenes in order (older replies have none)
    var edits: [Edit]?   // edit mode: changes to existing layers, applied before `layers` are added

    static let kinds: [LayerKind] = [.rectangle, .ellipse, .star, .polygon, .triangle, .line, .text, .image, .three, .html]
    static let pictureKinds = ["image", "icon", "map", "sticker"] // all become image layers
    static let props: [Prop] = [.x, .y, .scale, .rotation, .rotationX, .rotationY, .opacity, .reveal, .counter, .volume]
    static let editActions = ["update", "delete", "split"]
    static let editFields = ["name", "text", "color", "fontSize", "x", "y", "scale", "rotation", "rotationX", "rotationY", "opacity",
                             "start", "inPoint", "outPoint", "speed", "volume", "muted", "hidden", "reversed", "transitionIn", "transitionOut",
                             "filter", "style", "depth", "blurFill", "letterAnimation"]

    /// Fonts the model may pick: a varied, curated set, limited to what this Mac has.
    static let fonts: [String] = ["Avenir Next", "Futura", "Helvetica Neue", "Didot", "Bodoni 72", "Baskerville", "Georgia", "Optima",
                                  "Gill Sans", "Rockwell", "Copperplate", "American Typewriter", "Menlo", "Impact", "Marker Felt",
                                  "Chalkboard SE", "Snell Roundhand", "Bradley Hand", "Phosphate", "Noteworthy"]
        .filter(NSFontManager.shared.availableFontFamilies.contains)

    static func shortID(_ id: UUID) -> String { String(id.uuidString.prefix(6)) }

    /// Pictures for image/map layers (their `text` is the photo query or place), keyed by layer index.
    /// Layers whose picture fails are left out; `apply` turns them into plain rectangles.
    @MainActor func fetchImages(canvas: CGSize = CGSize(width: 1080, height: 1080)) async -> [Int: Data] {
        var out: [Int: Data] = [:] // icons need nothing fetched: they become vector symbol layers in `apply`
        let dark = AISpec.rgba(background).map { $0.r + $0.g + $0.b < 1.5 } ?? true
        for (i, l) in layers.enumerated() where l.kind == "sticker" {
            let style = l.stickerStyle.flatMap(Stickers.Style.init(rawValue:)) ?? .clay
            if let item = Stickers.find(l.text) { out[i] = try? await Stickers.png(item, style) }
        }
        for (i, l) in layers.enumerated() where l.kind == "map" && !l.text.isEmpty {
            let w = l.width.isFinite ? min(max(l.width, 200), 2000) : canvas.width, h = l.height.isFinite ? min(max(l.height, 200), 2000) : canvas.height
            out[i] = await StoryVisuals.map(l.text, size: CGSize(width: w, height: h), dark: dark)
        }
        return await withTaskGroup(of: (Int, Data?).self) { g in
            for (i, l) in layers.enumerated() where l.kind == "image" && !l.text.isEmpty {
                g.addTask {
                    for r in (try? await WebImage.search(l.text, count: 5)) ?? [] {
                        // a cut-out that finds nothing in front falls back to the whole photo
                        if let d = try? await r.download() { return (i, l.cutout == true ? Cutout.removeBackground(d) ?? d : d) }
                    }
                    return (i, nil)
                }
            }
            for await (i, d) in g { out[i] = d }
            return out
        }
    }

    /// Replaces or extends the project with the spec, as one undo step.
    @MainActor func apply(to e: Editor, replace: Bool, editing: Bool = false, images: [Int: Data] = [:], story: [StoryLine] = []) {
        let dur = min(max(duration.isFinite ? duration : 5, 1), story.isEmpty && !editing ? 60 : editing ? 3600 : 600)
        e.edit { d in
            if editing { applyEdits(to: &d); d.duration = dur } // edit mode may also shorten the project
            else if replace { d.layers = []; d.markers = []; d.duration = dur } else { d.duration = max(d.duration, dur) }
            if replace { d.background = AISpec.rgba(background) ?? d.background }
            for (i, s) in layers.enumerated() {
                let image = images[i].flatMap { d in NSBitmapImageRep(data: d).map { (d, $0) } }
                var kind = AISpec.pictureKinds.contains(s.kind) ? .image : AISpec.kinds.first { $0.rawValue == s.kind } ?? .rectangle
                let symbol = s.kind == "icon" && NSImage(systemSymbolName: s.text, accessibilityDescription: nil) != nil ? s.text : nil
                if kind == .image && image == nil && symbol == nil { kind = .rectangle } // no picture: keep the box and its animation
                if (kind == .three || kind == .html) && s.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { kind = .rectangle }
                var l = Project.newLayer(kind, in: d)
                func c(_ v: Double, _ r: ClosedRange<Double>, _ def: Double) -> Double { v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : def }
                l.name = s.name.isEmpty ? l.name : String(s.name.prefix(60))
                if kind == .text { l.text = s.text.isEmpty ? "Teks" : s.text; l.fontSize = c(s.fontSize, 8...600, 120) }
                if kind == .three || kind == .html { l.code = String(s.text.prefix(40000)) }
                l.color = AISpec.rgba(s.color) ?? l.color
                l.fill = Fill(kind: Fill.Kind(rawValue: s.fill) ?? .solid, color2: AISpec.rgba(s.color2) ?? l.fill.color2,
                              angle: c(s.gradientAngle ?? 90, -180...180, 90))
                l.width = c(s.width, 1...4000, 300); l.height = c(s.height, 1...4000, 300)
                l.cornerRadius = c(s.cornerRadius, 0...2000, 0)
                if let symbol { l.symbol = symbol } else if kind == .image, let (data, rep) = image {
                    // a near-full-canvas box is a background: cover it; otherwise fit the photo inside the box
                    let iw = Double(rep.pixelsWide), ih = Double(rep.pixelsHigh)
                    let bg = l.width >= d.width * 0.9 && l.height >= d.height * 0.9
                    let k = bg ? max(l.width / iw, l.height / ih) : min(l.width / iw, l.height / ih)
                    l.imageData = data; l.width = iw * k; l.height = ih * k
                }
                styleLayer(&l, s)
                l.inPoint = d.snap(c(s.inPoint, 0...d.duration, 0))
                l.outPoint = max(d.snap(c(s.outPoint, 0...d.duration, d.duration)), l.inPoint + 1 / d.fps)
                let ranges: [Prop: ClosedRange<Double>] = [.x: -4000...6000, .y: -4000...6000, .scale: 0...20, .rotation: -3600...3600,
                                                           .rotationX: -360...360, .rotationY: -360...360, .opacity: 0...1, .reveal: 0...1, .counter: -1e12...1e12,
                                                           .volume: 0...1]
                let statics: [Prop: Double] = [.x: s.x, .y: s.y, .scale: s.scale, .rotation: s.rotation, .opacity: s.opacity]
                for (p, v) in statics { l.tracks[p] = Track(c(v, ranges[p]!, p.fallback)) }
                for k in s.keyframes {
                    guard let p = AISpec.props.first(where: { $0.rawValue == k.property }) else { continue }
                    let t = d.snap(c(k.time, 0...d.duration, 0))
                    l.tracks[p, default: Track(p.fallback)].keys[t] = Key(value: c(k.value, ranges[p]!, p.fallback),
                                                                         easing: Easing(rawValue: k.easing) ?? .easeInOut)
                }
                l.effects = s.effects.compactMap { fx in
                    guard let kind = EffectKind(rawValue: fx.kind) else { return nil }
                    var e = Effect(kind: kind)
                    for p in fx.params { if let spec = kind.params.first(where: { $0.id == p.name }) { e.params[spec.id] = Track(c(p.value, spec.range, spec.def)) } }
                    return e
                }
                d.layers.append(l)
            }
            for (i, s) in story.enumerated() { // narration clips, then captions on top
                guard let v = s.voice else { continue }
                var a = Project.newLayer(.audio, in: d)
                a.name = tr("Narasi") + " \(i + 1)"
                a.media = v.name; a.mediaDuration = v.duration; a.hasAudio = true; a.width = 1; a.height = 1
                a.inPoint = d.snap(s.start); a.outPoint = max(min(d.snap(s.start + v.duration), d.duration), a.inPoint + 1 / d.fps)
                d.layers.append(a)
            }
            d.layers += Captions.layers(story, in: d)
        }
        e.selection = e.doc.layers.last?.id
    }

    /// The optional look fields of a new layer: preset first, then the specific settings on top of it.
    private func styleLayer(_ l: inout Layer, _ s: L) {
        func c(_ v: Double?, _ r: ClosedRange<Double>) -> Double? { v.flatMap { $0.isFinite ? min(max($0, r.lowerBound), r.upperBound) : nil } }
        let styled = ![.image, .video, .audio, .group].contains(l.kind) || l.symbol != nil
        if styled, let p = s.style.flatMap(StylePreset.init(rawValue:)), p != .plain {
            let color = l.color, fill = l.fill
            p.apply(to: &l)
            if p == .label || p == .outline || p == .longShadow { l.color = color; l.fill = fill } // these looks keep the model's colours
        }
        if let w = c(s.strokeWidth, 0...60), w > 0 { l.stroke = Stroke(color: AISpec.rgba(s.strokeColor ?? "") ?? l.stroke.color, width: w) }
        if let dp = c(s.depth, 0...200), dp > 0 { l.depth.amount = dp; l.depth.color = AISpec.rgba(s.depthColor ?? "") ?? l.depth.color }
        if l.kind == .text {
            if let f = s.font, AISpec.fonts.contains(f) { l.fontName = f }
            if s.textBox == true { l.textBox.on = true }
            if let t = c(s.letterSpacing, -20...100) { l.tracking = t }
            if let k = s.letterAnimation.flatMap(LetterAnimation.Kind.init(rawValue:)) {
                l.letterAnim = LetterAnimation(kind: k, order: s.letterOrder.flatMap(LetterAnimation.Order.init(rawValue:)) ?? .forward)
            }
        }
        if let n = c(s.sides, 3...24), l.kind == .star || l.kind == .polygon { l.sides = Int(n) }
        if let b = s.blend.flatMap(MotionCore.BlendMode.init(rawValue:)) { l.blend = b }
        let dur = c(s.transitionDuration, 0.1...2) ?? 0.5
        l.transitionIn = s.transitionIn.flatMap(TransitionKind.init(rawValue:)).map { MotionCore.Transition(kind: $0, duration: dur) }
        l.transitionOut = s.transitionOut.flatMap(TransitionKind.init(rawValue:)).map { MotionCore.Transition(kind: $0, duration: dur) }
    }

    /// Changes existing layers. Unknown ids, actions and fields are skipped; every value is clamped.
    func applyEdits(to d: inout Project) {
        func c(_ v: Double, _ r: ClosedRange<Double>) -> Double? { v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : nil }
        var alias = Dictionary(d.layers.map { (AISpec.shortID($0.id), $0.id) }, uniquingKeysWith: { a, _ in a })
        for ed in edits ?? [] {
            let key = ed.layer.trimmingCharacters(in: .whitespaces).uppercased() // ids are matched case-insensitively
            guard let id = alias[key], let i = d.layers.firstIndex(where: { $0.id == id }) else { continue }
            switch ed.action {
            case "delete":
                let gone = Set([id] + d.descendants(of: id).map(\.id))
                let up = d.layers[i].parent
                // shortcut: children of a deleted parent jump to its parent without keeping their on-screen place
                for j in d.layers.indices where d.layers[j].parent.map(gone.contains) == true { d.layers[j].parent = up }
                d.layers.removeAll { gone.contains($0.id) }
                continue
            case "split":
                guard let t = c(ed.at, 0...d.duration), let (a, b) = d.layers[i].split(at: d.snap(t)) else { continue }
                d.layers[i] = a; d.layers.insert(b, at: i + 1)
                alias[key + "B"] = b.id // the second half ("<id>b"), for later edits in the same reply
                continue
            default: break
            }
            var l = d.layers[i]
            let fps = d.fps
            for ch in ed.changes {
                let n = ch.number, on = n >= 0.5
                switch ch.field {
                case "name": if !ch.text.isEmpty { l.name = String(ch.text.prefix(60)) }
                case "text": if l.kind == .text { l.text = ch.text }
                case "color": l.color = AISpec.rgba(ch.text) ?? l.color
                case "fontSize": if let v = c(n, 8...600) { l.fontSize = v }
                case "x", "y", "scale", "rotation", "rotationX", "rotationY", "opacity", "volume":
                    let p = Prop(rawValue: ch.field)!
                    let r: ClosedRange<Double> = switch p { case .x, .y: -4000...6000; case .scale: 0...20; case .opacity, .volume: 0...1; default: -3600...3600 }
                    if let v = c(n, r) { l.tracks[p] = Track(v) } // a fixed value replaces that property's animation
                case "start": if let v = c(n, 0...3600) { l.shift(by: d.snap(v) - l.inPoint) }
                case "inPoint": if let v = c(n, 0...3600) { l.trimIn(to: min(d.snap(v), l.outPoint - 1 / fps)) }
                case "outPoint":
                    if let v = c(n, 0...3600) { l.outPoint = max(min(d.snap(v), l.media != nil ? l.maxOutPoint : .infinity), l.inPoint + 1 / fps) }
                case "speed":
                    if let v = c(n, 0.1...10), l.media != nil {
                        let length = (l.outPoint - l.inPoint) * l.speed / v
                        l.speed = v
                        l.outPoint = max(min(l.inPoint + length, l.maxOutPoint), l.inPoint + 1 / fps)
                    }
                case "muted": l.muted = on
                case "hidden": l.hidden = on
                case "reversed": if l.media != nil { l.reversed = on }
                case "transitionIn", "transitionOut":
                    let t = TransitionKind(rawValue: ch.text).map { MotionCore.Transition(kind: $0, duration: c(n, 0.1...2) ?? 0.5) }
                    if ch.field == "transitionIn" { l.transitionIn = t } else { l.transitionOut = t }
                case "filter": if let f = FilterPreset(rawValue: ch.text) { l.effects += f.effects }
                case "style": if let p = StylePreset(rawValue: ch.text), ![.image, .video, .audio, .group].contains(l.kind) || l.symbol != nil { p.apply(to: &l) }
                case "depth": if let v = c(n, 0...200) { l.depth.amount = v }
                case "blurFill": if l.kind == .video || l.kind == .image { l.blurFill = on }
                case "letterAnimation": if l.kind == .text, let k = LetterAnimation.Kind(rawValue: ch.text) { l.letterAnim.kind = k }
                default: break
                }
            }
            // keyframes replace the animation of the properties they name
            let kfs = ed.keyframes.compactMap { k in AISpec.props.first { $0.rawValue == k.property }.map { (p: $0, k: k) } }
            for p in Set(kfs.map(\.p)) { l.tracks[p] = Track(l.v(p, l.inPoint)) }
            for (p, k) in kfs {
                guard let t = c(k.time, 0...3600), let v = c(k.value, -1e12...1e12) else { continue }
                l.tracks[p, default: Track(p.fallback)].keys[d.snap(t)] = Key(value: v, easing: Easing(rawValue: k.easing) ?? .easeInOut)
            }
            l.effects += ed.effects.compactMap { fx in
                guard let kind = EffectKind(rawValue: fx.kind) else { return nil }
                var e = Effect(kind: kind)
                for p in fx.params { if let spec = kind.params.first(where: { $0.id == p.name }), let v = c(p.value, spec.range) { e.params[spec.id] = Track(v) } }
                return e
            }
            d.layers[i] = l
        }
    }

    static func rgba(_ hex: String) -> RGBA? {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6 || h.count == 8, let v = UInt64(h, radix: 16) else { return nil }
        let (r, g, b, a) = h.count == 8 ? (v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF) : (v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF, 255)
        return RGBA(Double(r) / 255, Double(g) / 255, Double(b) / 255, Double(a) / 255)
    }

    /// JSON schema sent as `output_config.format` (every object closed, every field required).
    static var schema: [String: Any] {
        func obj(_ props: [String: Any]) -> [String: Any] {
            ["type": "object", "additionalProperties": false, "properties": props, "required": Array(props.keys).sorted()]
        }
        let num: [String: Any] = ["type": "number"], str: [String: Any] = ["type": "string"]
        let kf = obj(["property": ["type": "string", "enum": props.map(\.rawValue)], "time": num, "value": num,
                      "easing": ["type": "string", "enum": Easing.allCases.filter { $0 != .custom }.map(\.rawValue)]])
        let fx = obj(["kind": ["type": "string", "enum": EffectKind.allCases.map(\.rawValue)],
                      "params": ["type": "array", "items": obj(["name": str, "value": num])]])
        var layer: [String: Any] = ["name": str, "kind": ["type": "string", "enum": kinds.filter { $0 != .image }.map(\.rawValue) + pictureKinds], "text": str, "color": str, "color2": str,
                                    "fill": ["type": "string", "enum": Fill.Kind.allCases.map(\.rawValue)],
                                    "keyframes": ["type": "array", "items": kf], "effects": ["type": "array", "items": fx]]
        for n in ["width", "height", "cornerRadius", "fontSize", "x", "y", "rotation", "scale", "opacity", "inPoint", "outPoint",
                  "strokeWidth", "depth", "gradientAngle", "sides", "letterSpacing", "transitionDuration"] { layer[n] = num }
        layer["style"] = ["type": "string", "enum": StylePreset.allCases.map(\.rawValue)]
        layer["font"] = ["type": "string", "enum": ["system"] + fonts]
        layer["blend"] = ["type": "string", "enum": MotionCore.BlendMode.allCases.map(\.rawValue)]
        let transitions = ["none"] + TransitionKind.allCases.map(\.rawValue)
        layer["transitionIn"] = ["type": "string", "enum": transitions]; layer["transitionOut"] = ["type": "string", "enum": transitions]
        layer["strokeColor"] = str; layer["depthColor"] = str
        layer["textBox"] = ["type": "boolean"]; layer["cutout"] = ["type": "boolean"]
        layer["stickerStyle"] = ["type": "string", "enum": Stickers.Style.allCases.map(\.rawValue)]
        layer["letterAnimation"] = ["type": "string", "enum": LetterAnimation.Kind.allCases.map(\.rawValue)]
        layer["letterOrder"] = ["type": "string", "enum": LetterAnimation.Order.allCases.map(\.rawValue)]
        let change = obj(["field": ["type": "string", "enum": editFields], "number": num, "text": str])
        let edit = obj(["layer": str, "action": ["type": "string", "enum": editActions], "at": num, "changes": ["type": "array", "items": change],
                        "keyframes": ["type": "array", "items": kf], "effects": ["type": "array", "items": fx]])
        return obj(["summary": str, "duration": num, "background": str, "layers": ["type": "array", "items": obj(layer)],
                    "scenes": ["type": "array", "items": obj(["narration": str, "duration": num])],
                    "edits": ["type": "array", "items": edit]])
    }
}

// MARK: Claude API (raw HTTP — Swift has no official Anthropic SDK)

enum AIError: LocalizedError {
    case noKey, noClaudeCode, badKey, rateLimited, overloaded, refused, tooLong, http(Int, String), badReply
    var errorDescription: String? {
        switch self {
        case .noKey: tr("Masukkan kunci API Anthropic dulu.")
        case .noClaudeCode: tr("Claude Code tidak ditemukan di Mac ini.")
        case .badKey: tr("Kunci API ditolak. Periksa lagi kuncinya.")
        case .rateLimited: tr("Terlalu banyak permintaan. Coba lagi sebentar lagi.")
        case .overloaded: tr("Server AI sedang sibuk. Coba lagi sebentar lagi.")
        case .refused: tr("AI menolak permintaan ini. Coba ubah deskripsinya.")
        case .tooLong: tr("Animasinya terlalu panjang untuk satu permintaan. Coba buat lebih sederhana.")
        case .http(let code, let msg): code == 0 ? msg : "HTTP \(code): \(msg)"
        case .badReply: tr("Balasan AI tidak bisa dibaca. Coba lagi.")
        }
    }
}

enum AIClient {
    static let models = [("claude-opus-5-5", "Claude Opus 5.5"), ("claude-sonnet-5-5", "Claude Sonnet 5.5")]

    static func userMessage(_ prompt: String, doc: Project, replace: Bool, story: Bool = false, editing: Bool = false) -> String {
        if editing { return prompt + "\n\n" + projectDescription(doc) }
        return (story ? "[Mode cerita/infografis dengan narasi]\n" : "") + userMessage(prompt, doc: doc, replace: replace)
    }

    /// Everything the model needs to edit the project: each layer's id, timing, media facts and current look.
    static func projectDescription(_ d: Project) -> String {
        func f(_ v: Double) -> String { String(format: "%.2f", v) }
        let lines = d.layers.map { l -> String in
            var parts = ["id \(AISpec.shortID(l.id))", "\"\(l.name)\"", l.symbol != nil ? "icon" : l.kind.rawValue,
                         "time \(f(l.inPoint))–\(f(l.outPoint)) s"]
            if l.kind == .text { parts.append("text \"\(l.text)\" fontSize \(Int(l.fontSize))") }
            if l.media != nil {
                parts.append("footage \(f(l.mediaDuration)) s from \(f(l.sourceIn)) s, speed \(f(l.speed))" + (l.hasAudio ? ", has sound" : "")
                             + (l.muted ? ", muted" : "") + (l.reversed ? ", reversed" : ""))
            }
            if l.kind != .audio {
                parts.append("x \(Int(l.v(.x, l.inPoint))) y \(Int(l.v(.y, l.inPoint))) scale \(f(l.v(.scale, l.inPoint))) opacity \(f(l.v(.opacity, l.inPoint)))")
                parts.append("size \(Int(l.naturalSize.width))×\(Int(l.naturalSize.height))")
            }
            let anim = Prop.allCases.filter { !(l.tracks[$0]?.keys.isEmpty ?? true) }.map(\.rawValue)
            if !anim.isEmpty { parts.append("animated: " + anim.joined(separator: ",")) }
            if !l.effects.isEmpty { parts.append("effects: " + l.effects.map(\.kind.rawValue).joined(separator: ",")) }
            if l.hidden { parts.append("hidden") }
            if let g = l.group ?? l.parent, let p = d.layers.first(where: { $0.id == g }) { parts.append("inside/attached to \(AISpec.shortID(p.id))") }
            return "- " + parts.joined(separator: "; ")
        }
        return "Project: \(Int(d.width))×\(Int(d.height)), \(Int(d.fps)) fps, duration \(f(d.duration)) s, background \(hex(d.background)).\n"
            + "Layers, bottom first (later ones draw on top):\n" + (lines.isEmpty ? "(none)" : lines.joined(separator: "\n"))
    }

    static func hex(_ c: RGBA) -> String { String(format: "#%02X%02X%02X", Int(c.r * 255), Int(c.g * 255), Int(c.b * 255)) }

    static func userMessage(_ prompt: String, doc: Project, replace: Bool) -> String {
        prompt + (replace ? "" : "\nLayer yang sudah ada (bawah ke atas): " +
            doc.layers.map { "\($0.name) [\($0.kind.rawValue)] di (\(Int($0.v(.x, 0))), \(Int($0.v(.y, 0))))" }.joined(separator: "; "))
    }

    static func system(for doc: Project, story: Bool = false, editing: Bool = false) -> String {
        base(for: doc) + (story ? storyRules : "\nLeave `scenes` empty.") + (editing ? editRules : "\nLeave `edits` empty.") + Skills.prompt(story: story)
    }

    static let editRules = """

        EDIT MODE: the user wants to change their existing project (often a video edit). The message lists every layer with its id.
        Put changes to existing layers in `edits`, in order; put only genuinely new layers (titles, captions, stickers, shapes) in `layers`.
        Each edit: `layer` = the id, `action` = "update" | "delete" | "split" (cut the clip in two at `at` seconds; the second half
        gets the id + "b", e.g. "A1B2C3b", so later edits can change or delete it). For update, `changes` hold {field, number, text}:
        name/text/color(text #RRGGBB)/letterAnimation(text: none, fade, rise, drop, slide, pop, blur, spin, wave)/style(text: one of \(StylePreset.allCases.map(\.rawValue).joined(separator: ",")))/
        filter(text: one of \(FilterPreset.allCases.map(\.rawValue).joined(separator: ",")))/
        transitionIn, transitionOut (text: one of \(TransitionKind.allCases.map(\.rawValue).joined(separator: ",")) or "none", number = seconds) use `text`;
        fontSize, x, y, scale, rotation, rotationX, rotationY, opacity, volume (0–1), depth (3D thickness px),
        start (move the clip so it begins at this second), inPoint / outPoint (trim; a video's inPoint skips into its footage),
        speed (0.1–10, video/audio), muted / hidden / reversed / blurFill (1 = yes, 0 = no) use `number`. Unused number = 0, unused text = "".
        `keyframes` replace the whole animation of each property they name (absolute project seconds); `effects` are added to the layer.
        To remove a middle part of a clip: split at its start and end, delete the middle piece, then move later clips earlier with `start`
        so no gap remains. Set `duration` to the project's length after your edits (the current one if unchanged).
        Keep everything the user didn't ask to change. Set `background` to the current background. Fields of `edits` you don't use: [] / 0 / "".
        """

    static let storyRules = """

        STORY MODE: make a narrated story / explainer video in infographic style, like a short documentary.
        Fill `scenes` in order. Each scene has `narration` (1–2 short spoken sentences in the language of the request,
        roughly 2.5 words per second) and `duration` (seconds ≈ words / 2.5 + 0.5). Aim for 5–10 scenes, 30–120 s in total.
        Set `duration` to the sum of the scene durations. Layer times are absolute: each scene's own layers enter and leave
        inside that scene's time range (backgrounds may span everything). Animate every scene: entrances, counters, moving icons.
        The app speaks the narration and adds captions itself in the bottom 20% of the canvas — keep that area clear, don't add caption layers.
        For real events keep facts, dates and numbers accurate; if unsure, say less rather than invent.
        For tragedies and disasters be respectful: no graphic imagery, focus on facts, impact, help and lessons.
        Vary the shots so the video never feels monotonous: no two scenes in a row with the same layout. Make 2–3 scenes full-frame
        3D worlds with a camera move (the opening hook and the key moment at least), and alternate the rest between html charts,
        maps, photos with slow zoom, and sticker/3D-character scenes. Change the main element's position and size between scenes.
        """

    static func base(for doc: Project) -> String {
        """
        You design 2D motion graphics for PoniMotion. Return one scene as JSON matching the schema.
        Canvas: \(Int(doc.width))×\(Int(doc.height)) px, origin top-left, \(Int(doc.fps)) fps. Times are seconds (0 … duration, max 60).
        x/y place the layer's centre in canvas pixels; rotation is degrees clockwise; scale multiplies size; opacity 0–1.
        Layers are listed bottom first. Text layers need `text` and `fontSize`; shapes ignore them (use "" / 0).
        Image layers are real photos fetched from the web: put a short English photo search query in `text` (e.g. "coffee beans close up").
        The photo fills the width×height box when the box covers the canvas (background), otherwise fits inside it.
        Use photos when they make the scene richer (backgrounds, products, places); add a dark overlay or shapes so text stays readable.
        Kind "icon" is an SF Symbol: put its exact name in `text` (e.g. "water.waves", "house.fill", "person.3.fill",
        "exclamationmark.triangle.fill", "building.2.fill", "heart.fill", "globe.asia.australia.fill") and its colour in `color`; it fits the box.
        Kind "sticker" is a full-colour illustration of a person, animal, building, vehicle, food or object (Microsoft Fluent Emoji):
        put its English emoji name in `text` (e.g. "Woman teacher", "Man firefighter", "Ambulance", "House", "Water wave", "Money bag",
        "Rocket", "Brain", "Hospital", "Cat") and its look in `stickerStyle`: clay (soft 3D clay, default), cartoon, flat, or line
        (black doodle lines, for whiteboard style). Stickers are the characters and props that make an infographic feel alive —
        prefer them over icons for people and objects; keep one stickerStyle per video. Give characters idle motion effects.
        Kind "three" is a real 3D object or character drawn with three.js (r159), transparent around it: put JavaScript in `text`.
        The code runs as the body of function(THREE, scene, camera, renderer, mat) and must `return t => { … }`, which poses the
        scene at t seconds since the layer starts (pure function of t: no clocks, no Math.random inside it, no requestAnimationFrame).
        Ready: lights with soft shadows, a shadow-catching ground at y = 0, camera at (0, 1.6, 6.2) looking at (0, 1.5, 0), fov 35, so
        y from -0.4 to 3.4 fits; `mat(color, options)` makes a soft MeshStandardMaterial. Build from primitives (CapsuleGeometry,
        SphereGeometry, BoxGeometry, CylinderGeometry, TorusGeometry, ConeGeometry, ExtrudeGeometry, LatheGeometry) in a cute clay/toy
        look; put limbs on THREE.Group pivots at the joint so they rotate naturally. Make it alive: breathing, blinking, head turns,
        waving, walking cycles, bouncing, spinning products, growing 3D bar charts. No network, no textures from URLs, no imports.
        The width×height box is the rendered picture (e.g. 800×800); move/scale it like any layer. Use 3D for the hero characters
        and objects (1–3 per video; each costs render time), stickers for small props.
        A "three" layer can also be a whole 3D world that fills the frame (width×height = canvas, centred): set scene.background
        (new THREE.Color) and scene.fog, build the set (terrain or ocean from a displaced PlaneGeometry, city blocks, rooms, floating
        islands, planets, particles with InstancedMesh) and move the camera inside the returned function for a cinematic shot —
        dolly-in, slow orbit (position from Math.sin/Math.cos of t), crane up, fly-through, parallax pan — calling camera.lookAt every frame.
        Shadows cover ±8 units around the origin, so keep the action there. Put titles, numbers and stickers on layers above it.
        Kind "html" is a motion-graphics block written in HTML + CSS, like HyperFrames: put the markup in `text` (a <style> block,
        elements, optionally a <script>). It renders transparent at exactly width×height px (e.g. 1000×700), placed and keyframed like
        any layer. Animate with CSS @keyframes and animation-delay (staggered: calc(.3s + var(--i) * .12s)); the timeline seeks every
        animation to the layer's time, so they must not depend on real time — no CSS transitions, setTimeout, setInterval,
        requestAnimationFrame or Date. For computed motion define a global `function update(t)` (t = seconds since the layer starts),
        e.g. count-up numbers, SVG stroke-dashoffset line drawing, pie/donut arcs, progress rings. Inline SVG is welcome. No network:
        no external fonts, images or scripts (system font -apple-system; data: URIs are fine). Use it for what keyframed shapes do
        poorly: charts and graphs that grow, data tables, timelines, maps of steps, comparison cards, kinetic typography, lists that
        build up, diagrams with drawing lines, lower thirds and title cards. Make it premium: strong ease-out curves
        (cubic-bezier(.16,1,.3,1)), small rises (20–40 px) with fades, staggered entrances, scaleX bars from transform-origin left,
        tabular numbers, generous spacing, 2–3 colours, one bold focal number. Everything inside one html layer moves as one, so put a
        whole chart or card in one layer and give each idea its own layer and time span.
        For image layers, `cutout` true removes the photo's background (keeps the person or object in front, like a sticker).
        Kind "map" shows an Apple map of a place with a pin at its centre: put the place in `text` (e.g. "Banda Aceh, Indonesia").
        Counters: a text layer whose `text` contains {n} (whole number) or {n1} (one decimal) shows the `counter` property —
        animate `counter` from 0 to the number, e.g. text "{n} jiwa" with counter keyframes 0 → 230000.
        `fill` linear/radial blends `color` → `color2`. Colours are #RRGGBB. `reveal` (0–1) types text out.
        Look per layer: `style` is a one-click look (plain = none; gold3D, retro, longShadow, neon, outline, label, gradient, comic) for text,
        shapes and icons. `depth` (px, 0 = flat) extrudes it in 3D in `depthColor`; `strokeWidth`/`strokeColor` outline it;
        `font` picks a typeface for text (vary it with the mood: Didot/Bodoni for luxury, Futura/Avenir Next for modern, Marker Felt/Chalkboard SE
        for playful, Impact for bold, Menlo for tech); `textBox` puts a rounded box behind text; `letterSpacing` in px; `gradientAngle` for linear fills;
        `sides` for stars/polygons; `blend` for compositing (screen/add for light, multiply for shadows);
        `transitionIn`/`transitionOut` (+ `transitionDuration` s) are entrance/exit transitions on top of keyframes.
        `letterAnimation` animates text letter by letter from the layer's inPoint (fade, rise, drop, slide, pop, blur, spin; wave keeps
        letters bobbing) in `letterOrder` (forward, backward, center, random) — great for titles; use "none" for plain text.
        Idle motion effects keep things alive without keyframes (they loop from the layer's inPoint): breathe (gentle scale),
        hop (jumping), sway (pendulum rotation), float (balloon drift), walk (steps: pair it with x keyframes to walk across),
        wiggle (random shake). puffy makes shapes, text and icons look inflated like clay or a balloon.
        Visual styles — pick one per video and keep it consistent:
        3D clay / claymorphism: pastel palette, clay stickers, style "clay" on shapes, text and icons, rounded corners, soft shadows.
        Paper cutout: layered flat shapes in warm paper colours with style "paper", stickers in "flat", slight rotations.
        Isometric: style "isometric" on shapes (tiles, blocks, platforms) arranged as a diorama, flat or clay stickers on top.
        Editorial grain / retro collage: muted vintage palette, cut-out photos (`cutout`), style "grain", halftone effect, serif fonts.
        Whiteboard doodle: white background, "line" stickers, style "doodle", text revealed with `reveal` as if handwritten.
        Voxel: style "voxel" on shapes and icons, bright game colours. Puffy 3D: style "clay" on big text.
        rotationX / rotationY tilt a layer in 3D with perspective (degrees, e.g. a card flip 0 → 180, or a slight 15–30° tilt for depth).
        Animate with keyframes (a property's keyframes override its static value). Use easing to make motion feel alive:
        back/elastic/bounce for pops, easyEase for smooth moves. Keep important content inside the canvas.
        Effect params use the names: \(EffectKind.allCases.map { "\($0.rawValue)(\($0.params.map(\.id).joined(separator: ",")))" }.joined(separator: " "))
        Aim for a polished, modern look with a harmonious palette. Write `summary` in Indonesian, one sentence.
        """
    }

    static func generate(_ prompt: String, doc: Project, replace: Bool, story: Bool = false, editing: Bool = false, webSearch: Bool = false,
                         model: String, key: String) async throws -> AISpec {
        let system = system(for: doc, story: story, editing: editing)
        var body: [String: Any] = [
            "model": model,
            "max_tokens": story ? 32000 : 16000,
            "fallbacks": "default", // on a policy decline the API re-runs the request on its recommended fallback model
            "output_config": ["effort": "medium", "format": ["type": "json_schema", "schema": AISpec.schema]],
            "system": system,
            "messages": [["role": "user", "content": userMessage(prompt, doc: doc, replace: replace, story: story, editing: editing)]],
        ]
        if webSearch { body["tools"] = [["type": "web_search_20260209", "name": "web_search", "max_uses": 5]] } // fact check
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 600)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard code == 200 else {
            switch code {
            case 401, 403: throw AIError.badKey
            case 429: throw AIError.rateLimited
            case 500...599: throw AIError.overloaded
            default: throw AIError.http(code, ((json?["error"] as? [String: Any])?["message"] as? String) ?? "")
            }
        }
        switch json?["stop_reason"] as? String {
        case "refusal": throw AIError.refused
        case "max_tokens": throw AIError.tooLong
        default: break
        }
        // with web search the scene JSON is the last text block (earlier ones may be search commentary)
        let text = (json?["content"] as? [[String: Any]])?.last { $0["type"] as? String == "text" }?["text"] as? String
        guard let text, let spec = try? JSONDecoder().decode(AISpec.self, from: Data(text.utf8)) else { throw AIError.badReply }
        return spec
    }
}

// MARK: Keychain

enum APIKeyStore {
    static let gemini = "gemini-api-key" // narration voice (Gemini TTS)

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "io.github.lshinkuro.PoniMotion",
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String = "anthropic-api-key") -> String? {
        var q = base(account)
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func save(_ key: String, _ account: String = "anthropic-api-key") {
        SecItemDelete(base(account) as CFDictionary)
        var q = base(account)
        q[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete(_ account: String = "anthropic-api-key") { SecItemDelete(base(account) as CFDictionary) }
}

// MARK: Panel

struct AIPanel: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ai.model") private var model = AIClient.models[0].0
    @AppStorage("ai.provider") private var provider = ClaudeCodeAI.binary != nil ? "claudeCode" : "apiKey"
    @State private var job: Task<Void, Never>?
    @State private var prompt = ""
    @State private var mode = "replace" // replace | add | edit
    @AppStorage("ai.story") private var story = false
    @AppStorage("ai.factCheck") private var factCheck = true
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    @State private var keyDraft = ""
    @State private var hasKey = APIKeyStore.read() != nil
    @State private var showKey = false
    @State private var skills = Skills.files()
    @AppStorage("ai.voice") private var voice = "macos" // "macos" or a Gemini voice name
    @State private var geminiDraft = ""
    @State private var hasGemini = APIKeyStore.read(APIKeyStore.gemini) != nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Palette.accentFill)
                Text("Animasi AI").font(.system(size: 18, weight: .semibold, design: .serif))
                Spacer()
                if provider == "apiKey" { Button { showKey.toggle() } label: { Image(systemName: "key.fill") }.buttonStyle(.plain).tip("Kunci API") }
            }
            Picker("", selection: $provider) {
                Text("Claude Code (login Mac ini)").tag("claudeCode")
                Text("Kunci API").tag("apiKey")
            }
            .pickerStyle(.segmented).labelsHidden()
            if provider == "claudeCode" {
                Text(ClaudeCodeAI.binary != nil ? tr("Memakai Claude Code yang sudah login di Mac ini — tanpa kunci API. Pemakaian dihitung ke paket Claude-mu.")
                                                : tr("Claude Code tidak ditemukan di Mac ini."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else if showKey || !hasKey { keyCard }
            Picker("", selection: $story) {
                Label(tr("Animasi"), systemImage: "sparkles").tag(false)
                Label(tr("Cerita & Infografis"), systemImage: "book.pages").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            Text(story ? "Ceritakan topiknya. AI menulis naskah per adegan, lalu app membuat suara narasi, teks, ikon, peta, angka berjalan, dan foto."
                       : "Ceritakan animasi yang kamu mau. AI membuat layer, keyframe, dan efeknya. Tanpa suara narasi — pilih Cerita & Infografis untuk narasi.").font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $prompt)
                .font(.body).scrollContentBackground(.hidden)
                .padding(8).frame(height: 120)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if prompt.isEmpty {
                        Text(mode == "edit" ? "mis. potong videonya jadi 15 detik, buang detik 5–8, percepat 2× di awal, tambah judul \"Liburan Bali\" dengan transisi fade, musik pelan 30%"
                             : story ? "mis. kejadian tsunami Aceh 2004, gaya infografis: kronologi, kekuatan gempa, jumlah korban, dan pemulihan"
                                   : "mis. logo \"Kopi Senja\" muncul dengan pop, partikel bintang emas berputar, teks diketik di bawahnya")
                            .foregroundStyle(.tertiary).padding(13).allowsHitTesting(false)
                    }
                }
            Picker("", selection: $mode) {
                Text("Ganti semua").tag("replace")
                Text("Tambahkan").tag("add")
                Text("Edit proyek ini").tag("edit")
            }
            .pickerStyle(.segmented).labelsHidden()
            .disabled(busy)
            if mode == "edit" {
                Text("AI membaca semua layer (termasuk video & musik) lalu mengubahnya: potong, percepat, trim, geser, hapus, ganti teks/warna, tambah efek, transisi, judul.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if story {
                HStack {
                    Text("Suara narasi").font(.system(size: 12)).foregroundStyle(.secondary)
                    Picker("", selection: $voice) {
                        Text("macOS (offline)").tag("macos")
                        ForEach(GeminiVoice.voices, id: \.0) { Text("Gemini · \($0.0) (\(tr($0.1)))").tag($0.0) }
                    }.labelsHidden().fixedSize()
                }
                if voice != "macos" && !hasGemini { geminiCard }
                Toggle(tr("Cek fakta di web dulu (lebih lama, lebih akurat untuk kejadian nyata)"), isOn: $factCheck).font(.system(size: 12))
            }
            if let error { Text(error).font(.callout).foregroundStyle(Color(hex: 0xF43F5E)) }
            HStack {
                Picker("", selection: $model) { ForEach(AIClient.models, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(width: 180)
                Menu {
                    Section(tr("Skill aktif")) {
                        let b = Skills.builtin(story: story), mine = Skills.override(story: story)
                        Menu(tr(b.label) + " " + (mine != nil ? tr("(versimu)") : tr("(bawaan)"))) {
                            Button(mine != nil ? tr("Buka") : tr("Ubah (buat salinan)…")) { Skills.editBuiltin(story: story) }
                            if let mine {
                                Button(tr("Kembalikan ke bawaan"), role: .destructive) { try? FileManager.default.removeItem(at: mine); skills = Skills.files() }
                            }
                        }
                        ForEach(skills, id: \.self) { u in
                            Menu(u.deletingPathExtension().lastPathComponent) {
                                Button(tr("Buka")) { NSWorkspace.shared.open(u) }
                                Button(tr("Hapus"), role: .destructive) { try? FileManager.default.removeItem(at: u); skills = Skills.files() }
                            }
                        }
                    }
                    Divider()
                    Button(tr("Impor .md…")) { Skills.pick(); skills = Skills.files() }
                    Button(tr("Buka folder skill")) { Skills.reveal() }
                } label: { Label(skills.isEmpty ? tr("Skill") : "\(tr("Skill")) (\(skills.count))", systemImage: "graduationcap") }
                    .menuStyle(.borderlessButton).fixedSize().foregroundStyle(.secondary)
                    .tip("Skill bawaan (Infografis / Animasi) selalu aktif dan bisa kamu ubah. Tambah skill sendiri: impor file .md.")
                Spacer()
                Button(tr("Batal")) { job?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button(action: run) {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small) } else { Image(systemName: "wand.and.stars") }
                        Text(busy ? status ?? tr("Membuat…") : tr("Buat"))
                    }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(Palette.accentFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy || prompt.trimmingCharacters(in: .whitespaces).isEmpty || (provider == "apiKey" ? !hasKey : ClaudeCodeAI.binary == nil))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520)
        .onAppear { skills = Skills.files() } // files may have changed in Finder
        .onAppear { if !editor.doc.layers.isEmpty { mode = "edit" } } // a project with content is usually there to be edited, not wiped
        .onDisappear { job?.cancel() } // a late reply must never land after the panel is gone
    }

    private var keyCard: some View {
        Card(title: "Kunci API Anthropic", icon: "key.fill") {
            Text("Disimpan di Keychain Mac ini, tidak masuk ke file proyek. Biaya pemakaian ditagih ke akun Anthropic-mu.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                SecureField(hasKey ? tr("Tersimpan — ketik untuk mengganti") : "sk-ant-…", text: $keyDraft).textFieldStyle(.roundedBorder)
                Button(tr("Simpan")) { APIKeyStore.save(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)); keyDraft = ""; hasKey = true; showKey = false }
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                if hasKey { Button(tr("Hapus")) { APIKeyStore.delete(); hasKey = false } }
            }
        }
    }

    private var geminiCard: some View {
        Card(title: "Kunci API Gemini (gratis)", icon: "waveform") {
            Text("Buat gratis di aistudio.google.com → Get API key. Disimpan di Keychain Mac ini. Kalau kuota habis, narasi memakai suara macOS.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                SecureField("AIza…", text: $geminiDraft).textFieldStyle(.roundedBorder)
                Button(tr("Simpan")) {
                    APIKeyStore.save(geminiDraft.trimmingCharacters(in: .whitespacesAndNewlines), APIKeyStore.gemini); geminiDraft = ""; hasGemini = true
                }
                .disabled(geminiDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func run() {
        let key = APIKeyStore.read()
        if provider == "apiKey" && key == nil { error = AIError.noKey.localizedDescription; return }
        busy = true; error = nil; status = nil
        let doc = editor.doc, replace = mode == "replace", editing = mode == "edit", model = model, viaCode = provider == "claudeCode"
        let prompt = editing ? prompt + (editor.selection.map { "\n(Layer yang sedang dipilih: id \(AISpec.shortID($0)))" } ?? "") : prompt
        let story = story, web = story && factCheck
        let gemini = voice == "macos" ? nil : APIKeyStore.read(APIKeyStore.gemini).map { (key: $0, voice: voice) }
        status = story ? tr("Menulis naskah…") : nil
        job = Task {
            do {
                var spec = viaCode
                    ? try await ClaudeCodeAI.generate(AIClient.userMessage(prompt, doc: doc, replace: replace, story: story, editing: editing),
                                                      system: AIClient.system(for: doc, story: story, editing: editing), model: model, webSearch: web)
                    : try await AIClient.generate(prompt, doc: doc, replace: replace, story: story, editing: editing, webSearch: web, model: model, key: key!)
                guard !Task.isCancelled else { return }
                var lines: [StoryLine] = []
                var voiceNote: String?
                if story, let scenes = spec.scenes, !scenes.isEmpty {
                    status = tr("Membuat suara narasi…")
                    do {
                        lines = try await Narrator.voiceScenes(scenes, into: editor.mediaRoot, gemini: gemini) { status = $0 }
                    } catch {
                        guard !Task.isCancelled else { return }
                        voiceNote = tr("Video dibuat dengan suara macOS karena suara Gemini gagal:") + " " + error.localizedDescription
                        status = tr("Membuat suara narasi…")
                        lines = (try? await Narrator.voiceScenes(scenes, into: editor.mediaRoot)) ?? []
                    }
                    spec = spec.retimed(to: lines)
                }
                guard !Task.isCancelled else { return }
                if spec.layers.contains(where: { AISpec.pictureKinds.contains($0.kind) }) { status = tr("Menyiapkan gambar…") }
                let images = await spec.fetchImages(canvas: CGSize(width: doc.width, height: doc.height))
                guard !Task.isCancelled else { return }
                spec.apply(to: editor, replace: replace, editing: editing, images: images, story: lines)
                busy = false
                // story mode that ended without a single voice clip would otherwise look like a silent success
                if story && !editing && !lines.contains(where: { $0.voice != nil }) {
                    self.error = tr("Video dibuat, tapi tanpa suara narasi: AI tidak menulis naskah adegan atau suara macOS gagal. Coba buat ulang.")
                    return
                }
                if let voiceNote { self.error = voiceNote; return }
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
                busy = false
            }
        }
    }
}

// MARK: Claude Code (uses the Mac's existing Claude Code login — no API key)

/// Runs the installed `claude` CLI headless with structured output. Usage counts against the user's Claude plan.
enum ClaudeCodeAI {
    /// GUI apps don't get the shell PATH, so look in the usual install places.
    static var binary: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let nvm = (try? FileManager.default.contentsOfDirectory(atPath: "\(home)/.nvm/versions/node"))?.sorted().reversed()
            .map { "\(home)/.nvm/versions/node/\($0)/bin/claude" } ?? []
        return (["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.local/bin/claude", "\(home)/.claude/local/claude",
                 "\(home)/.npm-global/bin/claude"] + nvm)
            .map(URL.init(fileURLWithPath:)).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func parse(_ data: Data) throws -> AISpec {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.badReply }
        if json["is_error"] as? Bool == true || (json["subtype"] as? String).map({ $0 != "success" }) == true {
            throw AIError.http(0, (json["result"] as? String) ?? tr("Claude Code gagal."))
        }
        guard let out = json["structured_output"], let d = try? JSONSerialization.data(withJSONObject: out),
              let spec = try? JSONDecoder().decode(AISpec.self, from: d) else { throw AIError.badReply }
        return spec
    }

    static func generate(_ prompt: String, system: String, model: String, webSearch: Bool = false) async throws -> AISpec {
        guard let bin = binary else { throw AIError.noClaudeCode }
        let schema = String(data: try JSONSerialization.data(withJSONObject: AISpec.schema), encoding: .utf8)!
        let p = Process()
        p.executableURL = bin
        p.arguments = ["-p", prompt, "--output-format", "json", "--json-schema", schema, "--system-prompt", system,
                       "--no-session-persistence", "--model", model]
            + (webSearch ? ["--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch"] : ["--tools", ""])
        p.currentDirectoryURL = FileManager.default.temporaryDirectory // keep project files/CLAUDE.md out of its context
        // GUI apps get a bare PATH; an npm-installed `claude` needs `node` from next to it or Homebrew
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [bin.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice // `claude -p` would otherwise wait for stdin
        // drain both pipes while it runs: a full pipe buffer (64 KB) would block the CLI forever
        let buffer = Buffer(), errBuffer = Buffer()
        out.fileHandleForReading.readabilityHandler = { h in buffer.append(h.availableData) }
        err.fileHandleForReading.readabilityHandler = { h in errBuffer.append(h.availableData) }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<AISpec, Error>) in
                p.terminationHandler = { _ in
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    buffer.append(out.fileHandleForReading.readDataToEndOfFile())
                    c.resume(with: Result {
                        do { return try parse(buffer.data) } catch {
                            // a crash before any JSON (no node, not logged in): show what it printed
                            let msg = String(data: errBuffer.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            if p.terminationStatus != 0, !msg.isEmpty { throw AIError.http(0, String(msg.suffix(400))) }
                            throw error
                        }
                    })
                }
                do { try p.run() } catch { c.resume(throwing: error) }
            }
        } onCancel: { if p.isRunning { p.terminate() } } // terminating a process that never started raises
    }
}

/// Thread-safe byte accumulator for pipe output.
private final class Buffer: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes = Data()
    func append(_ d: Data) { lock.lock(); bytes.append(d); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return bytes }
}
