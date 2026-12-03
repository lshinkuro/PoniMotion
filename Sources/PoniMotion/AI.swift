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
    }
    struct Scene: Codable { var narration: String; var duration: Double }
    var summary: String
    var duration: Double
    var background: String
    var layers: [L]
    var scenes: [Scene]? // story mode: narrated scenes in order (older replies have none)

    static let kinds: [LayerKind] = [.rectangle, .ellipse, .star, .polygon, .triangle, .line, .text, .image]
    static let pictureKinds = ["image", "icon", "map"] // all become image layers
    static let props: [Prop] = [.x, .y, .scale, .rotation, .rotationX, .rotationY, .opacity, .reveal, .counter]

    /// Pictures for image/map layers (their `text` is the photo query or place), keyed by layer index.
    /// Layers whose picture fails are left out; `apply` turns them into plain rectangles.
    @MainActor func fetchImages(canvas: CGSize = CGSize(width: 1080, height: 1080)) async -> [Int: Data] {
        var out: [Int: Data] = [:] // icons need nothing fetched: they become vector symbol layers in `apply`
        let dark = AISpec.rgba(background).map { $0.r + $0.g + $0.b < 1.5 } ?? true
        for (i, l) in layers.enumerated() where l.kind == "map" && !l.text.isEmpty {
            let w = l.width.isFinite ? min(max(l.width, 200), 2000) : canvas.width, h = l.height.isFinite ? min(max(l.height, 200), 2000) : canvas.height
            out[i] = await StoryVisuals.map(l.text, size: CGSize(width: w, height: h), dark: dark)
        }
        return await withTaskGroup(of: (Int, Data?).self) { g in
            for (i, l) in layers.enumerated() where l.kind == "image" && !l.text.isEmpty {
                g.addTask {
                    for r in (try? await WebImage.search(l.text, count: 5)) ?? [] { if let d = try? await r.download() { return (i, d) } }
                    return (i, nil)
                }
            }
            for await (i, d) in g { out[i] = d }
            return out
        }
    }

    /// Replaces or extends the project with the spec, as one undo step.
    @MainActor func apply(to e: Editor, replace: Bool, images: [Int: Data] = [:], story: [StoryLine] = []) {
        let dur = min(max(duration.isFinite ? duration : 5, 1), story.isEmpty ? 60 : 600)
        e.edit { d in
            if replace { d.layers = []; d.markers = []; d.duration = dur } else { d.duration = max(d.duration, dur) }
            if replace { d.background = AISpec.rgba(background) ?? d.background }
            for (i, s) in layers.enumerated() {
                let image = images[i].flatMap { d in NSBitmapImageRep(data: d).map { (d, $0) } }
                var kind = AISpec.pictureKinds.contains(s.kind) ? .image : AISpec.kinds.first { $0.rawValue == s.kind } ?? .rectangle
                let symbol = s.kind == "icon" && NSImage(systemSymbolName: s.text, accessibilityDescription: nil) != nil ? s.text : nil
                if kind == .image && image == nil && symbol == nil { kind = .rectangle } // no picture: keep the box and its animation
                var l = Project.newLayer(kind, in: d)
                func c(_ v: Double, _ r: ClosedRange<Double>, _ def: Double) -> Double { v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : def }
                l.name = s.name.isEmpty ? l.name : String(s.name.prefix(60))
                if kind == .text { l.text = s.text.isEmpty ? "Teks" : s.text; l.fontSize = c(s.fontSize, 8...600, 120) }
                l.color = AISpec.rgba(s.color) ?? l.color
                l.fill = Fill(kind: Fill.Kind(rawValue: s.fill) ?? .solid, color2: AISpec.rgba(s.color2) ?? l.fill.color2, angle: 90)
                l.width = c(s.width, 1...4000, 300); l.height = c(s.height, 1...4000, 300)
                l.cornerRadius = c(s.cornerRadius, 0...2000, 0)
                if let symbol { l.symbol = symbol } else if kind == .image, let (data, rep) = image {
                    // a near-full-canvas box is a background: cover it; otherwise fit the photo inside the box
                    let iw = Double(rep.pixelsWide), ih = Double(rep.pixelsHigh)
                    let bg = l.width >= d.width * 0.9 && l.height >= d.height * 0.9
                    let k = bg ? max(l.width / iw, l.height / ih) : min(l.width / iw, l.height / ih)
                    l.imageData = data; l.width = iw * k; l.height = ih * k
                }
                l.inPoint = d.snap(c(s.inPoint, 0...d.duration, 0))
                l.outPoint = max(d.snap(c(s.outPoint, 0...d.duration, d.duration)), l.inPoint + 1 / d.fps)
                let ranges: [Prop: ClosedRange<Double>] = [.x: -4000...6000, .y: -4000...6000, .scale: 0...20, .rotation: -3600...3600,
                                                           .rotationX: -360...360, .rotationY: -360...360, .opacity: 0...1, .reveal: 0...1, .counter: -1e12...1e12]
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
        for n in ["width", "height", "cornerRadius", "fontSize", "x", "y", "rotation", "scale", "opacity", "inPoint", "outPoint"] { layer[n] = num }
        return obj(["summary": str, "duration": num, "background": str, "layers": ["type": "array", "items": obj(layer)],
                    "scenes": ["type": "array", "items": obj(["narration": str, "duration": num])]])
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

    static func userMessage(_ prompt: String, doc: Project, replace: Bool, story: Bool = false) -> String {
        (story ? "[Mode cerita/infografis dengan narasi]\n" : "") + userMessage(prompt, doc: doc, replace: replace)
    }

    static func userMessage(_ prompt: String, doc: Project, replace: Bool) -> String {
        prompt + (replace ? "" : "\nLayer yang sudah ada (bawah ke atas): " +
            doc.layers.map { "\($0.name) [\($0.kind.rawValue)] di (\(Int($0.v(.x, 0))), \(Int($0.v(.y, 0))))" }.joined(separator: "; "))
    }

    static func system(for doc: Project, story: Bool = false) -> String {
        base(for: doc) + (story ? storyRules : "\nLeave `scenes` empty.") + Skills.prompt(story: story)
    }

    static let storyRules = """

        STORY MODE: make a narrated story / explainer video in infographic style, like a short documentary.
        Fill `scenes` in order. Each scene has `narration` (1–2 short spoken sentences in the language of the request,
        roughly 2.5 words per second) and `duration` (seconds ≈ words / 2.5 + 0.5). Aim for 5–10 scenes, 30–120 s in total.
        Set `duration` to the sum of the scene durations. Layer times are absolute: each scene's own layers enter and leave
        inside that scene's time range (backgrounds may span everything). Animate every scene: entrances, counters, moving icons.
        The app speaks the narration and adds captions itself in the bottom 20% of the canvas — keep that area clear, don't add caption layers.
        For real events keep facts, dates and numbers accurate; if unsure, say less rather than invent.
        For tragedies and disasters be respectful: no graphic imagery, focus on facts, impact, help and lessons.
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
        Kind "map" shows an Apple map of a place with a pin at its centre: put the place in `text` (e.g. "Banda Aceh, Indonesia").
        Counters: a text layer whose `text` contains {n} (whole number) or {n1} (one decimal) shows the `counter` property —
        animate `counter` from 0 to the number, e.g. text "{n} jiwa" with counter keyframes 0 → 230000.
        `fill` linear/radial blends `color` → `color2`. Colours are #RRGGBB. `reveal` (0–1) types text out.
        rotationX / rotationY tilt a layer in 3D with perspective (degrees, e.g. a card flip 0 → 180, or a slight 15–30° tilt for depth).
        Animate with keyframes (a property's keyframes override its static value). Use easing to make motion feel alive:
        back/elastic/bounce for pops, easyEase for smooth moves. Keep important content inside the canvas.
        Effect params use the names: \(EffectKind.allCases.map { "\($0.rawValue)(\($0.params.map(\.id).joined(separator: ",")))" }.joined(separator: " "))
        Aim for a polished, modern look with a harmonious palette. Write `summary` in Indonesian, one sentence.
        """
    }

    static func generate(_ prompt: String, doc: Project, replace: Bool, story: Bool = false, webSearch: Bool = false,
                         model: String, key: String) async throws -> AISpec {
        let system = system(for: doc, story: story)
        var body: [String: Any] = [
            "model": model,
            "max_tokens": story ? 32000 : 16000,
            "fallbacks": "default", // on a policy decline the API re-runs the request on its recommended fallback model
            "output_config": ["effort": "medium", "format": ["type": "json_schema", "schema": AISpec.schema]],
            "system": system,
            "messages": [["role": "user", "content": userMessage(prompt, doc: doc, replace: replace, story: story)]],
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
    private static let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                              kSecAttrService as String: "io.github.lshinkuro.PoniMotion",
                                              kSecAttrAccount as String: "anthropic-api-key"]

    static func read() -> String? {
        var q = base
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func save(_ key: String) {
        SecItemDelete(base as CFDictionary)
        var q = base
        q[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(base as CFDictionary) }
}

// MARK: Panel

struct AIPanel: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ai.model") private var model = AIClient.models[0].0
    @AppStorage("ai.provider") private var provider = ClaudeCodeAI.binary != nil ? "claudeCode" : "apiKey"
    @State private var job: Task<Void, Never>?
    @State private var prompt = ""
    @State private var replace = true
    @AppStorage("ai.story") private var story = false
    @AppStorage("ai.factCheck") private var factCheck = true
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    @State private var keyDraft = ""
    @State private var hasKey = APIKeyStore.read() != nil
    @State private var showKey = false
    @State private var skills = Skills.files()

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
                       : "Ceritakan animasi yang kamu mau. AI membuat layer, keyframe, dan efeknya.").font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $prompt)
                .font(.body).scrollContentBackground(.hidden)
                .padding(8).frame(height: 120)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if prompt.isEmpty {
                        Text(story ? "mis. kejadian tsunami Aceh 2004, gaya infografis: kronologi, kekuatan gempa, jumlah korban, dan pemulihan"
                                   : "mis. logo \"Kopi Senja\" muncul dengan pop, partikel bintang emas berputar, teks diketik di bawahnya")
                            .foregroundStyle(.tertiary).padding(13).allowsHitTesting(false)
                    }
                }
            Picker("", selection: $replace) {
                Text("Ganti semua layer").tag(true)
                Text("Tambahkan ke proyek").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            if story {
                Toggle(tr("Cek fakta di web dulu (lebih lama, lebih akurat untuk kejadian nyata)"), isOn: $factCheck).font(.system(size: 12))
            }
            if let error { Text(error).font(.callout).foregroundStyle(Color(hex: 0xF43F5E)) }
            HStack {
                Picker("", selection: $model) { ForEach(AIClient.models, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(width: 180)
                Menu {
                    Section(tr("Skill aktif")) {
                        if story { Text("Infografis (bawaan)") }
                        ForEach(skills, id: \.self) { u in
                            Menu(u.deletingPathExtension().lastPathComponent) {
                                Button(tr("Buka")) { NSWorkspace.shared.open(u) }
                                Button(tr("Hapus"), role: .destructive) { try? FileManager.default.removeItem(at: u); skills = Skills.files() }
                            }
                        }
                        if skills.isEmpty && !story { Text("Belum ada") }
                    }
                    Divider()
                    Button(tr("Impor .md…")) { Skills.pick(); skills = Skills.files() }
                    Button(tr("Buka folder skill")) { Skills.reveal() }
                } label: { Label(skills.isEmpty ? tr("Skill") : "\(tr("Skill")) (\(skills.count))", systemImage: "graduationcap") }
                    .menuStyle(.borderlessButton).fixedSize().foregroundStyle(.secondary)
                    .tip(story ? "Skill infografis sudah aktif. Tambah skill sendiri: taruh file .md di folder ini." : "Tambah skill sendiri: taruh file .md di folder ini.")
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

    private func run() {
        let key = APIKeyStore.read()
        if provider == "apiKey" && key == nil { error = AIError.noKey.localizedDescription; return }
        busy = true; error = nil; status = nil
        let doc = editor.doc, replace = replace, prompt = prompt, model = model, viaCode = provider == "claudeCode"
        let story = story, web = story && factCheck
        status = story ? tr("Menulis naskah…") : nil
        job = Task {
            do {
                var spec = viaCode
                    ? try await ClaudeCodeAI.generate(AIClient.userMessage(prompt, doc: doc, replace: replace, story: story),
                                                      system: AIClient.system(for: doc, story: story), model: model, webSearch: web)
                    : try await AIClient.generate(prompt, doc: doc, replace: replace, story: story, webSearch: web, model: model, key: key!)
                guard !Task.isCancelled else { return }
                var lines: [StoryLine] = []
                if story, let scenes = spec.scenes, !scenes.isEmpty {
                    status = tr("Membuat suara narasi…")
                    lines = await Narrator.voiceScenes(scenes, into: editor.mediaRoot)
                    spec = spec.retimed(to: lines)
                }
                guard !Task.isCancelled else { return }
                if spec.layers.contains(where: { AISpec.pictureKinds.contains($0.kind) }) { status = tr("Menyiapkan gambar…") }
                let images = await spec.fetchImages(canvas: CGSize(width: doc.width, height: doc.height))
                guard !Task.isCancelled else { return }
                spec.apply(to: editor, replace: replace, images: images, story: lines)
                busy = false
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
