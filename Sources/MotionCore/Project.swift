import Foundation
import CoreGraphics
import CoreText

/// Widest line and line height per text + font, for `Layer.naturalSize`.
private let textMetrics = NSCache<NSString, NSValue>()

public struct RGBA: Codable, Hashable {
    public var r, g, b, a: Double
    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
}

public enum LayerKind: String, Codable { case rectangle, ellipse, text, image, star, polygon, triangle, line, group, path, video, audio, three, html }

public enum BlendMode: String, Codable, CaseIterable {
    case normal, multiply, screen, overlay, add, darken, lighten, difference, colorDodge, colorBurn, softLight, hardLight
}

/// A bezier vertex in the layer's content space; handles are relative to the point.
public struct PathPoint: Codable, Hashable {
    public var x, y: Double
    public var inX = 0.0, inY = 0.0, outX = 0.0, outY = 0.0
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct Fill: Codable, Hashable {
    public enum Kind: String, Codable, CaseIterable { case solid, linear, radial }
    public var kind = Kind.solid
    public var color2 = RGBA(0.22, 0.74, 0.97) // second gradient stop; the first is the layer color
    public var angle = 90.0                    // linear gradient direction in degrees
    public init(kind: Kind = .solid, color2: RGBA = RGBA(0.22, 0.74, 0.97), angle: Double = 90) { self.kind = kind; self.color2 = color2; self.angle = angle }
}

public struct Stroke: Codable, Hashable {
    public var color = RGBA(1, 1, 1)
    public var width = 0.0 // 0 = no stroke
    public init(color: RGBA = RGBA(1, 1, 1), width: Double = 0) { self.color = color; self.width = width }
}

/// Fake 3D thickness: copies of the layer stacked behind it along `angle`, in one colour (extrude)
/// or fading out (long shadow).
public struct Depth: Codable, Hashable {
    public var amount = 0.0 // px, 0 = off
    public var angle = 45.0 // degrees, 0 = right, 90 = down
    public var color = RGBA(0, 0, 0, 0.6)
    public var fade = false // long shadow: copies fade towards the far end
    public init(amount: Double = 0, angle: Double = 45, color: RGBA = RGBA(0, 0, 0, 0.6), fade: Bool = false) {
        self.amount = amount; self.angle = angle; self.color = color; self.fade = fade
    }
}

/// Rounded box behind a text layer (caption / label look).
public struct TextBox: Codable, Hashable {
    public var on = false
    public var color = RGBA(0, 0, 0, 0.65)
    public var padding = 24.0
    public var radius = 16.0
    public init(on: Bool = false, color: RGBA = RGBA(0, 0, 0, 0.65), padding: Double = 24, radius: Double = 16) {
        self.on = on; self.color = color; self.padding = padding; self.radius = radius
    }
}

public enum TextAlign: String, Codable, CaseIterable { case leading, center, trailing }

public struct Layer: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var kind: LayerKind
    public var color: RGBA
    public var text = "Teks"
    public var fontSize = 120.0
    public var cornerRadius = 0.0
    public var width = 300.0
    public var height = 300.0
    public var imageData: Data? // PNG
    public var inPoint = 0.0
    public var outPoint: Double
    public var hidden = false
    public var tracks: [Prop: Track]
    public var effects: [Effect] = []
    public var blend = BlendMode.normal
    public var parent: UUID?
    public var mask = false // clip to the alpha of the layer below
    public var fill = Fill()
    public var stroke = Stroke()
    public var sides = 5           // star points / polygon sides
    public var innerRadius = 0.45  // star inner radius, 0…1
    public var fontName: String?   // nil = system font
    public var alignment = TextAlign.center
    public var tracking = 0.0
    public var locked = false // can't be picked or dragged on the canvas
    public var solo = false
    public var label = 0      // 0 = none, 1…7 = label colors
    public var group: UUID?   // member of this group layer (drawn inside it, moves with it)
    public var points: [PathPoint] = [] // path layers
    public var closed = true
    public var media: String?        // video/audio: file name inside the project's media folder
    public var sourceIn = 0.0        // seconds into the media where the clip starts
    public var speed = 1.0
    public var reversed = false
    public var muted = false
    public var hasAudio = false
    public var mediaDuration = 0.0
    public var transitionIn: Transition?
    public var transitionOut: Transition?
    public var flipX = false, flipY = false
    public var blurFill = false // video/image: blurred copy of itself fills the canvas behind it
    public var depth = Depth()
    public var lineSpacing = 0.0 // text: extra px between lines
    public var letterAnim = LetterAnimation() // text: per-letter entrance/exit
    public var symbol: String? // image layer drawn as this SF Symbol (vector icon, takes fill/stroke colours)
    public var textBox = TextBox()
    public var code: String? // three layers: three.js code, `return t => {…}` animates the scene at layer time t

    public func v(_ p: Prop, _ t: Double) -> Double { tracks[p]?.value(at: t) ?? p.fallback }

    /// The typed-out part of the text at time t.
    public func visibleText(at t: Double, locale: Locale = .current) -> String {
        let text = displayText(at: t, locale: locale)
        let n = Int((v(.reveal, t) * Double(text.count)).rounded())
        return String(text.prefix(max(0, min(n, text.count))))
    }

    /// The text with `{n}` (whole number) / `{n1}` (one decimal) replaced by the counter's value at `t`.
    public func displayText(at t: Double, locale: Locale = .current) -> String {
        guard text.contains("{n") else { return text }
        let v = self.v(.counter, t)
        func fmt(_ digits: Int) -> String {
            let f = NumberFormatter()
            f.locale = locale; f.numberStyle = .decimal
            f.minimumFractionDigits = digits; f.maximumFractionDigits = digits
            return f.string(from: NSNumber(value: v)) ?? "\(v)"
        }
        return text.replacingOccurrences(of: "{n1}", with: fmt(1)).replacingOccurrences(of: "{n}", with: fmt(0))
    }

    /// Splits at `t` (strictly inside the layer) into two layers sharing the same animation.
    public func split(at t: Double) -> (Layer, Layer)? {
        guard inPoint < t, t < outPoint else { return nil }
        var a = self, b = self
        a.outPoint = t
        b.inPoint = t; b.id = UUID()
        if kind == .video || kind == .audio { // each half keeps showing the footage it showed before the cut
            if reversed { a.sourceIn += (outPoint - t) * speed } else { b.sourceIn += (t - inPoint) * speed }
        }
        return (a, b)
    }
    public func isVisible(at t: Double) -> Bool { !hidden && inPoint <= t && t < outPoint }
    public var keyTimes: [Double] {
        Set(tracks.values.flatMap { $0.keys.keys } + effects.flatMap { $0.params.values.flatMap { $0.keys.keys } }).sorted()
    }

    /// Unscaled size of the content. Text is measured with Core Text (bold system font unless `fontName`).
    public var naturalSize: CGSize {
        guard kind == .text else { return CGSize(width: width, height: height) }
        let lines = text.components(separatedBy: "\n")
        // measuring is slow and runs several times per layer per frame, so it's cached per text + font
        let key = "\(fontName ?? "")|\(fontSize)|\(tracking)|\(text)" as NSString
        let measured: CGSize
        if let hit = textMetrics.object(forKey: key) { measured = hit.sizeValue } else {
            let font = fontName.map { CTFontCreateWithName($0 as CFString, fontSize, nil) }
                ?? CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)!
            let w = lines.map { line -> Double in
                let attr = NSAttributedString(string: line.isEmpty ? " " : line,
                                              attributes: [kCTFontAttributeName as NSAttributedString.Key: font, kCTKernAttributeName as NSAttributedString.Key: tracking])
                return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attr), nil, nil, nil)
            }.max() ?? 0
            measured = CGSize(width: w, height: CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
            textMetrics.setObject(NSValue(size: measured), forKey: key)
        }
        let w = measured.width, lineHeight = measured.height
        let pad = textBox.on ? 2 * textBox.padding : 0
        return CGSize(width: ceil(w) + 4 + 2 * stroke.width + pad,
                      height: ceil(lineHeight * Double(lines.count) + lineSpacing * Double(lines.count - 1)) + 2 * stroke.width + pad)
    }

    /// Procedural motion from enabled Goyang (wiggle) and idle effects (napas, lompat, ...); idle runs from the layer's start.
    public func wiggle(at t: Double) -> (dx: Double, dy: Double, rot: Double, scale: Double) {
        effects.filter { $0.enabled && $0.kind.isTransform && $0.kind != .repeater }.reduce((0.0, 0.0, 0.0, 1.0)) { acc, e in
            guard e.kind == .wiggle else { let m = e.idle(t - inPoint); return (acc.0 + m.dx, acc.1 + m.dy, acc.2 + m.rot, acc.3 * m.scale) }
            let x = t * e.v("frequency", t), seed = e.v("seed", t), pos = e.v("position", t)
            return (acc.0 + pos * smoothNoise(x, seed: seed), acc.1 + pos * smoothNoise(x, seed: seed + 17),
                    acc.2 + e.v("rotation", t) * smoothNoise(x, seed: seed + 31), acc.3)
        }
    }

    /// Content-local (top-left origin) → parent space.
    public func localTransform(at t: Double) -> CGAffineTransform {
        let s = naturalSize, w = wiggle(at: t)
        let flip = CGAffineTransform(a: flipX ? -1 : 1, b: 0, c: 0, d: flipY ? -1 : 1, tx: flipX ? s.width : 0, ty: flipY ? s.height : 0)
        return flip.concatenating(CGAffineTransform(translationX: -v(.anchorX, t) * s.width, y: -v(.anchorY, t) * s.height))
            .concatenating(CGAffineTransform(scaleX: v(.scale, t) * v(.scaleX, t) * w.scale, y: v(.scale, t) * v(.scaleY, t) * w.scale))
            .concatenating(CGAffineTransform(a: 1, b: tan(clampSkew(v(.skewY, t))), c: tan(clampSkew(v(.skewX, t))), d: 1, tx: 0, ty: 0))
            .concatenating(CGAffineTransform(rotationAngle: (v(.rotation, t) + w.rot) * .pi / 180))
            .concatenating(CGAffineTransform(translationX: v(.x, t) + w.dx, y: v(.y, t) + w.dy))
    }

    /// Moves the pivot (0…1 of the layer's box) without moving the layer: position shifts to compensate. Exact at `t`
    /// (and everywhere when scale/rotation aren't animated); an animated anchor becomes this fixed one.
    public mutating func setAnchor(x ax: Double, y ay: Double, at t: Double) {
        let before = CGPoint.zero.applying(localTransform(at: t))
        tracks[.anchorX] = Track(ax); tracks[.anchorY] = Track(ay)
        let after = CGPoint.zero.applying(localTransform(at: t))
        for (p, d) in [(Prop.x, before.x - after.x), (.y, before.y - after.y)] {
            var tr = tracks[p] ?? Track(p.fallback)
            tr.base += d
            for k in tr.keys.keys { tr.keys[k]!.value += d }
            tracks[p] = tr
        }
    }

    private func clampSkew(_ deg: Double) -> Double { min(max(deg, -80), 80) * .pi / 180 } // tan blows up at 90°

    /// Moves every property's key at `from` to `to`; refuses (false) if any of them already has a key at `to`.
    public mutating func moveKeys(from: Double, to: Double) -> Bool {
        var moving = false, blocked = false
        forEachTrack { t in if t.keys[from] != nil { moving = true; if t.keys[to] != nil { blocked = true } } }
        guard from != to, moving, !blocked else { return false }
        forEachTrack { $0.moveKey(from: from, to: to) }
        return true
    }

    /// Copies drawn by enabled Gandakan (repeater) effects: a content-local transform (about the anchor)
    /// and opacity per copy, the original first. Without a repeater: just the original.
    public func repeats(at t: Double) -> [(transform: CGAffineTransform, opacity: Double)] {
        guard let e = effects.last(where: { $0.enabled && $0.kind == .repeater }) else { return [(.identity, 1)] }
        let s = naturalSize, ax = v(.anchorX, t) * s.width, ay = v(.anchorY, t) * s.height
        let n = max(Int(e.v("copies", t).rounded()), 1)
        return (0..<n).map { i in
            let k = Double(i)
            let m = CGAffineTransform(translationX: -ax, y: -ay)
                .concatenating(CGAffineTransform(scaleX: pow(e.v("scale", t), k), y: pow(e.v("scale", t), k)))
                .concatenating(CGAffineTransform(rotationAngle: k * e.v("rotation", t) * .pi / 180))
                .concatenating(CGAffineTransform(translationX: ax + k * e.v("offsetX", t), y: ay + k * e.v("offsetY", t)))
            return (m, max(1 - k * e.v("opacityStep", t), 0))
        }
    }

    /// Seconds into the media shown at timeline time t (speed, reverse, clamped to the media).
    public func sourceTime(at t: Double) -> Double {
        let local = (reversed ? outPoint - t : t - inPoint) * speed
        return min(max(sourceIn + local, 0), mediaDuration > 0 ? mediaDuration : .infinity)
    }

    /// The latest out-point before the clip runs past the end of its media.
    public var maxOutPoint: Double { inPoint + max(mediaDuration - sourceIn, 0) / max(speed, 0.0001) }

    /// Moves the layer in time: in/out points and every keyframe.
    public mutating func shift(by d: Double) {
        inPoint += d; outPoint += d
        forEachTrack { t in
            let moved = Dictionary(uniqueKeysWithValues: t.keys.map { ($0.key + d, $0.value) })
            t.keys = moved
        }
    }

    /// Every animatable curve: transform properties and effect parameters.
    public mutating func forEachTrack(_ f: (inout Track) -> Void) {
        for p in Array(tracks.keys) { f(&tracks[p]!) }
        for i in effects.indices { for k in Array(effects[i].params.keys) { f(&effects[i].params[k]!) } }
    }
}

public enum Aspect: String, Codable, CaseIterable {
    case wide, tall, square, portrait

    public var size: (w: Double, h: Double) {
        switch self {
        case .wide: (1920, 1080)
        case .tall: (1080, 1920)
        case .square: (1080, 1080)
        case .portrait: (1080, 1350)
        }
    }
}

extension Layer {
    // Older files lack the newer fields; every field falls back to its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? d }
        self.init(name: try c.decode(String.self, forKey: .name), kind: try c.decode(LayerKind.self, forKey: .kind),
                  color: try c.decode(RGBA.self, forKey: .color), outPoint: try c.decode(Double.self, forKey: .outPoint),
                  tracks: try c.decode([Prop: Track].self, forKey: .tracks))
        id = try get(.id, id); text = try get(.text, text); fontSize = try get(.fontSize, fontSize)
        cornerRadius = try get(.cornerRadius, cornerRadius); width = try get(.width, width); height = try get(.height, height)
        imageData = try c.decodeIfPresent(Data.self, forKey: .imageData); inPoint = try get(.inPoint, inPoint)
        hidden = try get(.hidden, hidden); effects = try get(.effects, effects); blend = try get(.blend, blend)
        parent = try c.decodeIfPresent(UUID.self, forKey: .parent); mask = try get(.mask, mask)
        fill = try get(.fill, fill); stroke = try get(.stroke, stroke); sides = try get(.sides, sides)
        innerRadius = try get(.innerRadius, innerRadius); fontName = try c.decodeIfPresent(String.self, forKey: .fontName)
        alignment = try get(.alignment, alignment); tracking = try get(.tracking, tracking)
        locked = try get(.locked, locked); solo = try get(.solo, solo); label = try get(.label, label)
        group = try c.decodeIfPresent(UUID.self, forKey: .group)
        points = try get(.points, points); closed = try get(.closed, closed)
        media = try c.decodeIfPresent(String.self, forKey: .media); sourceIn = try get(.sourceIn, sourceIn)
        speed = try get(.speed, speed); reversed = try get(.reversed, reversed); muted = try get(.muted, muted)
        hasAudio = try get(.hasAudio, hasAudio); mediaDuration = try get(.mediaDuration, mediaDuration)
        transitionIn = try c.decodeIfPresent(Transition.self, forKey: .transitionIn)
        transitionOut = try c.decodeIfPresent(Transition.self, forKey: .transitionOut)
        flipX = try get(.flipX, flipX); flipY = try get(.flipY, flipY); blurFill = try get(.blurFill, blurFill)
        depth = try get(.depth, depth)
        lineSpacing = try get(.lineSpacing, lineSpacing); textBox = try get(.textBox, textBox)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        letterAnim = try get(.letterAnim, letterAnim)
        code = try c.decodeIfPresent(String.self, forKey: .code)
    }
}

public struct Project: Codable, Equatable {
    public var version = 2
    public var aspect = Aspect.wide
    public var fps = 30.0
    public var duration = 5.0
    public var background = RGBA(0, 0, 0)
    public var layers: [Layer] = []
    public var markers: [Double] = []
    public var workArea: ClosedRange<Double>? // playback loops here; export can render only this part

    public init() {}

    /// What plays and loops: the work area, or the whole project.
    public var playRange: ClosedRange<Double> { workArea.map { max($0.lowerBound, 0)...min($0.upperBound, duration) } ?? 0...duration }

    /// The work area as a project of its own (starting at 0), for exporting just that part.
    public func trimmedToWorkArea() -> Project {
        guard let w = workArea, w.upperBound > w.lowerBound else { return self }
        var d = self
        d.workArea = nil
        d.duration = w.upperBound - w.lowerBound
        d.layers = layers.filter { $0.outPoint > w.lowerBound && $0.inPoint < w.upperBound }.map { var l = $0; l.shift(by: -w.lowerBound); return l }
        d.markers = markers.filter { w.contains($0) }.map { $0 - w.lowerBound }
        return d
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ d: T) throws -> T { try c.decodeIfPresent(T.self, forKey: k) ?? d }
        version = try get(.version, 1); aspect = try get(.aspect, aspect); fps = try get(.fps, fps)
        duration = try get(.duration, duration); background = try get(.background, background); layers = try get(.layers, layers)
        markers = try get(.markers, markers)
        workArea = try c.decodeIfPresent(ClosedRange<Double>.self, forKey: .workArea)
    }

    /// Layers that render at t: in range, not hidden, inside a shown group, and (if anything is solo)
    /// solo themselves or related to a solo layer through their groups.
    public func visibleLayers(at t: Double) -> [Layer] { layers.filter { isShown($0, at: t) } }

    public func isShown(_ l: Layer, at t: Double) -> Bool {
        guard l.isVisible(at: t) else { return false }
        if let g = l.group, let gl = layers.first(where: { $0.id == g }), !isShown(gl, at: t, soloCheck: false) { return false }
        return isShown(l, at: t, soloCheck: true)
    }

    private func isShown(_ l: Layer, at t: Double, soloCheck: Bool) -> Bool {
        guard l.isVisible(at: t) else { return false }
        if let g = l.group, let gl = layers.first(where: { $0.id == g }), !isShown(gl, at: t, soloCheck: false) { return false }
        guard soloCheck, layers.contains(where: { $0.solo }) else { return true }
        let up = ancestors(of: l.id)
        return l.solo || up.contains { $0.solo } || descendants(of: l.id).contains { $0.solo }
    }

    public func ancestors(of id: UUID) -> [Layer] {
        var out: [Layer] = [], seen = Set([id])
        var cur = layers.first { $0.id == id }?.group
        while let g = cur, seen.insert(g).inserted, let gl = layers.first(where: { $0.id == g }) { out.append(gl); cur = gl.group }
        return out
    }

    public func descendants(of id: UUID) -> [Layer] {
        members(of: id).flatMap { [$0] + ($0.kind == .group ? descendants(of: $0.id) : []) }
    }

    /// Layers not inside a (still existing) group, bottom first.
    public var topLevel: [Layer] { layers.filter { l in l.group.map { g in !layers.contains { $0.id == g } } ?? true } }
    public func members(of group: UUID) -> [Layer] { layers.filter { $0.group == group } }

    /// List/timeline order: top layer first, each group followed by its members (indented).
    public var displayOrder: [(layer: Layer, depth: Int)] {
        func walk(_ ls: [Layer], _ d: Int) -> [(layer: Layer, depth: Int)] {
            ls.reversed().flatMap { l in [(l, d)] + (l.kind == .group ? walk(members(of: l.id), d + 1) : []) }
        }
        return walk(topLevel, 0)
    }

    /// Content-local → canvas, following parents. A missing parent or a cycle ends the chain.
    public func transform(of id: UUID, at t: Double) -> CGAffineTransform {
        var seen = Set<UUID>(), result = CGAffineTransform.identity
        var cur = layers.first { $0.id == id }
        while let l = cur, seen.insert(l.id).inserted {
            result = result.concatenating(l.localTransform(at: t))
            cur = (l.parent ?? l.group).flatMap { p in layers.first { $0.id == p } } // a group acts as parent
        }
        return result
    }

    /// Where a layer's anchor lands on the canvas.
    public func anchorPoint(of id: UUID, at t: Double) -> CGPoint {
        guard let l = layers.first(where: { $0.id == id }) else { return .zero }
        let s = l.naturalSize
        return CGPoint(x: l.v(.anchorX, t) * s.width, y: l.v(.anchorY, t) * s.height).applying(transform(of: id, at: t))
    }
    public struct InvalidValues: Error {}

    /// Rejects files that parse but would break playback (fps 0, negative duration).
    public init(data: Data) throws {
        self = try JSONDecoder().decode(Project.self, from: data)
        guard fps.isFinite, (1...240).contains(fps), duration.isFinite, duration > 0, duration <= 3600 else { throw InvalidValues() }
    }

    /// Changes fps and moves every keyframe and trim point onto the new frame grid.
    public mutating func setFPS(_ f: Double) {
        fps = f
        for i in layers.indices {
            let grid = self // snap reads fps only; a copy avoids overlapping access to `layers`
            layers[i].forEachTrack { track in for t in track.keys.keys.sorted() { track.moveKey(from: t, to: grid.snap(t)) } }
            layers[i].inPoint = snap(layers[i].inPoint)
            layers[i].outPoint = max(snap(layers[i].outPoint), layers[i].inPoint + 1 / f)
        }
    }
    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public var width: Double { aspect.size.w }
    public var height: Double { aspect.size.h }
    public var frameCount: Int { Int((duration * fps).rounded(.up)) }
    public func snap(_ t: Double) -> Double { min(max((t * fps).rounded() / fps, 0), duration) }

    /// A path layer from points in canvas space: sized to their bounds (handles included), anchored at the centre.
    public static func pathLayer(_ canvasPoints: [PathPoint], closed: Bool, in doc: Project) -> Layer {
        let xs = canvasPoints.flatMap { [$0.x, $0.x + $0.inX, $0.x + $0.outX] }
        let ys = canvasPoints.flatMap { [$0.y, $0.y + $0.inY, $0.y + $0.outY] }
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        var l = newLayer(.path, in: doc)
        l.width = max((xs.max() ?? 0) - minX, 1); l.height = max((ys.max() ?? 0) - minY, 1)
        l.points = canvasPoints.map { var p = $0; p.x -= minX; p.y -= minY; return p }
        l.closed = closed
        l.tracks[.x] = Track(minX + l.width / 2); l.tracks[.y] = Track(minY + l.height / 2)
        if !closed { l.stroke = Stroke(color: l.color, width: 6) }
        return l
    }

    public static func newLayer(_ kind: LayerKind, in doc: Project) -> Layer {
        let hue = Double(doc.layers.count) * 0.13
        let names: [LayerKind: String] = [.rectangle: "Persegi", .ellipse: "Lingkaran", .text: "Teks", .image: "Gambar",
                                          .star: "Bintang", .polygon: "Poligon", .triangle: "Segitiga", .line: "Garis",
                                          .group: "Grup", .path: "Path", .video: "Video", .audio: "Audio", .three: "3D", .html: "Animasi"]
        return Layer(
            name: "\(names[kind]!) \(doc.layers.count + 1)", kind: kind,
            color: kind == .text ? RGBA(1, 1, 1) : RGBA(0.2 + 0.6 * abs(sin(hue)), 0.83, 0.6 + 0.3 * abs(cos(hue))),
            width: kind == .group ? doc.width : 300, height: kind == .group ? doc.height : kind == .line ? 12 : 300, outPoint: doc.duration,
            tracks: [.x: Track(doc.width / 2), .y: Track(doc.height / 2), .scale: Track(1), .rotation: Track(0),
                     .opacity: Track(1), .anchorX: Track(0.5), .anchorY: Track(0.5), .reveal: Track(1)])
    }
}

/// The nearest candidate within `tol` of t, or t itself.
public func snapTime(_ t: Double, to candidates: [Double], within tol: Double) -> Double {
    guard let best = candidates.min(by: { abs($0 - t) < abs($1 - t) }), abs(best - t) <= tol else { return t }
    return best
}
