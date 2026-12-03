import Foundation

public enum EffectCategory: String, CaseIterable { case blur, color, stylize, keying, distort, motion }

public struct ParamSpec {
    public let id: String, label: String, range: ClosedRange<Double>, def: Double
    init(_ id: String, _ label: String, _ range: ClosedRange<Double>, _ def: Double) { self.id = id; self.label = label; self.range = range; self.def = def }
}

public struct ColorSpec {
    public let id: String, label: String, def: RGBA
    init(_ id: String, _ label: String, _ def: RGBA) { self.id = id; self.label = label; self.def = def }
}

public enum EffectKind: String, Codable, CaseIterable {
    case gaussianBlur, directionalBlur, zoomBlur, sharpen
    case brightnessContrast, hueSaturation, exposure, vibrance, tint, blackWhite, invert, posterize, threshold
    case glow, dropShadow, outline, pixelate, vignette, noise, edges
    case rgbSplit, glitch, shine, halftone, gradientOverlay
    case chromaKey
    case twirl, bulge, kaleidoscope
    case wiggle, repeater
    case breathe, hop, sway, float, walk
    case puffy

    public var category: EffectCategory {
        switch self {
        case .gaussianBlur, .directionalBlur, .zoomBlur, .sharpen: .blur
        case .brightnessContrast, .hueSaturation, .exposure, .vibrance, .tint, .blackWhite, .invert, .posterize, .threshold: .color
        case .glow, .dropShadow, .outline, .pixelate, .vignette, .noise, .edges, .rgbSplit, .glitch, .shine, .halftone, .puffy: .stylize
        case .gradientOverlay: .color
        case .chromaKey: .keying
        case .twirl, .bulge, .kaleidoscope: .distort
        case .wiggle, .repeater, .breathe, .hop, .sway, .float, .walk: .motion
        }
    }

    /// Indonesian source label (the app translates it).
    public var label: String {
        switch self {
        case .gaussianBlur: "Blur Gaussian"
        case .directionalBlur: "Blur Arah"
        case .zoomBlur: "Blur Zoom"
        case .sharpen: "Pertajam"
        case .brightnessContrast: "Kecerahan & Kontras"
        case .hueSaturation: "Hue & Saturasi"
        case .exposure: "Eksposur"
        case .vibrance: "Vibrance"
        case .tint: "Tint"
        case .blackWhite: "Hitam Putih"
        case .invert: "Invert"
        case .posterize: "Posterize"
        case .threshold: "Threshold"
        case .glow: "Glow"
        case .dropShadow: "Bayangan"
        case .outline: "Garis Tepi"
        case .pixelate: "Pixelate"
        case .vignette: "Vignette"
        case .noise: "Noise"
        case .edges: "Tepi"
        case .rgbSplit: "RGB Split"
        case .glitch: "Glitch"
        case .shine: "Kilau"
        case .halftone: "Halftone"
        case .gradientOverlay: "Gradasi Warna"
        case .kaleidoscope: "Kaleidoskop"
        case .chromaKey: "Chroma Key"
        case .twirl: "Pusaran"
        case .bulge: "Gembung"
        case .wiggle: "Goyang"
        case .repeater: "Gandakan"
        case .breathe: "Napas"
        case .hop: "Lompat"
        case .sway: "Ayun"
        case .float: "Melayang"
        case .walk: "Jalan"
        case .puffy: "Gembung 3D"
        }
    }

    public var params: [ParamSpec] {
        switch self {
        case .gaussianBlur: [ParamSpec("radius", "Radius", 0...100, 10)]
        case .directionalBlur: [ParamSpec("radius", "Radius", 0...200, 20), ParamSpec("angle", "Sudut", -180...180, 0)]
        case .zoomBlur: [ParamSpec("amount", "Jumlah", 0...100, 20)]
        case .sharpen: [ParamSpec("sharpness", "Ketajaman", 0...2, 0.5)]
        case .brightnessContrast: [ParamSpec("brightness", "Kecerahan", -1...1, 0), ParamSpec("contrast", "Kontras", 0...3, 1)]
        case .hueSaturation: [ParamSpec("hue", "Hue", -180...180, 0), ParamSpec("saturation", "Saturasi", 0...3, 1), ParamSpec("lightness", "Terang", -1...1, 0)]
        case .exposure: [ParamSpec("ev", "EV", -5...5, 0.5)]
        case .vibrance: [ParamSpec("amount", "Jumlah", -1...1, 0.5)]
        case .tint: [ParamSpec("amount", "Jumlah", 0...1, 1)]
        case .blackWhite, .invert: [ParamSpec("amount", "Jumlah", 0...1, 1)]
        case .posterize: [ParamSpec("levels", "Level", 2...30, 6)]
        case .threshold: [ParamSpec("level", "Level", 0...1, 0.5)]
        case .glow: [ParamSpec("radius", "Radius", 0...100, 20), ParamSpec("intensity", "Intensitas", 0...3, 1)]
        case .dropShadow: [ParamSpec("distance", "Jarak", 0...200, 20), ParamSpec("angle", "Sudut", -180...180, 45),
                           ParamSpec("blur", "Blur", 0...100, 15), ParamSpec("opacity", "Opasitas", 0...1, 0.6)]
        case .outline: [ParamSpec("width", "Tebal", 0...50, 6)]
        case .pixelate: [ParamSpec("size", "Ukuran", 1...100, 16)]
        case .vignette: [ParamSpec("intensity", "Intensitas", 0...3, 1), ParamSpec("radius", "Radius", 0...2, 1)]
        case .noise: [ParamSpec("amount", "Jumlah", 0...1, 0.2)]
        case .edges: [ParamSpec("intensity", "Intensitas", 0...10, 2)]
        case .rgbSplit: [ParamSpec("amount", "Jarak", 0...100, 12), ParamSpec("angle", "Sudut", -180...180, 0)]
        case .glitch: [ParamSpec("amount", "Kekuatan", 0...200, 40), ParamSpec("slices", "Potongan", 1...40, 12), ParamSpec("speed", "Kecepatan", 0...30, 8)]
        case .shine: [ParamSpec("position", "Posisi", 0...1, 0), ParamSpec("speed", "Kecepatan", 0...3, 0.5), ParamSpec("width", "Lebar", 5...400, 60),
                      ParamSpec("angle", "Sudut", -90...90, 20), ParamSpec("intensity", "Intensitas", 0...1, 0.8)]
        case .halftone: [ParamSpec("size", "Ukuran titik", 2...60, 12), ParamSpec("angle", "Sudut", -90...90, 45)]
        case .gradientOverlay: [ParamSpec("amount", "Jumlah", 0...1, 0.8), ParamSpec("angle", "Sudut", -180...180, 90)]
        case .kaleidoscope: [ParamSpec("count", "Jumlah sisi", 2...24, 6), ParamSpec("angle", "Sudut", -180...180, 0)]
        case .chromaKey: [ParamSpec("tolerance", "Toleransi", 0...1, 0.25), ParamSpec("softness", "Kelembutan", 0...1, 0.1)]
        case .twirl: [ParamSpec("angle", "Sudut", -720...720, 180), ParamSpec("radius", "Radius", 0...2000, 300)]
        case .bulge: [ParamSpec("scale", "Skala", -1...1, 0.5), ParamSpec("radius", "Radius", 0...2000, 300)]
        case .wiggle: [ParamSpec("frequency", "Frekuensi", 0...20, 3), ParamSpec("position", "Posisi", 0...300, 30),
                       ParamSpec("rotation", "Rotasi", 0...90, 5), ParamSpec("seed", "Seed", 0...100, 1)]
        case .repeater: [ParamSpec("copies", "Jumlah", 1...50, 5), ParamSpec("offsetX", "Geser X", -1000...1000, 80),
                         ParamSpec("offsetY", "Geser Y", -1000...1000, 0), ParamSpec("rotation", "Rotasi", -180...180, 0),
                         ParamSpec("scale", "Skala", 0.1...2, 1), ParamSpec("opacityStep", "Pudar", 0...1, 0)]
        case .breathe: [ParamSpec("speed", "Kecepatan", 0...5, 0.5), ParamSpec("amount", "Jumlah", 0...0.5, 0.05)]
        case .hop: [ParamSpec("speed", "Kecepatan", 0...5, 1.5), ParamSpec("height", "Tinggi", 0...400, 40)]
        case .sway: [ParamSpec("speed", "Kecepatan", 0...5, 0.5), ParamSpec("angle", "Sudut", 0...90, 8)]
        case .float: [ParamSpec("speed", "Kecepatan", 0...5, 0.3), ParamSpec("distance", "Jarak", 0...300, 20)]
        case .walk: [ParamSpec("speed", "Kecepatan", 0...6, 2), ParamSpec("height", "Tinggi", 0...200, 14), ParamSpec("angle", "Sudut", 0...30, 5)]
        case .puffy: [ParamSpec("radius", "Kedalaman", 1...200, 60), ParamSpec("intensity", "Intensitas", 0...1, 0.6)]
        }
    }

    public var colors: [ColorSpec] {
        switch self {
        case .tint: [ColorSpec("dark", "Gelap", RGBA(0.05, 0.05, 0.2)), ColorSpec("light", "Terang", RGBA(0.2, 0.83, 0.6))]
        case .dropShadow: [ColorSpec("color", "Warna", RGBA(0, 0, 0))]
        case .outline: [ColorSpec("color", "Warna", RGBA(1, 1, 1))]
        case .chromaKey: [ColorSpec("key", "Warna kunci", RGBA(0, 1, 0))]
        case .gradientOverlay: [ColorSpec("color1", "Warna 1", RGBA(1, 0.42, 0.62)), ColorSpec("color2", "Warna 2", RGBA(0.55, 0.36, 0.96))]
        default: []
        }
    }
}

public struct Effect: Codable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: EffectKind
    public var enabled = true
    public var params: [String: Track]
    public var colors: [String: RGBA]

    public init(kind: EffectKind) {
        self.kind = kind
        params = Dictionary(uniqueKeysWithValues: kind.params.map { ($0.id, Track($0.def)) })
        colors = Dictionary(uniqueKeysWithValues: kind.colors.map { ($0.id, $0.def) })
    }

    public func v(_ id: String, _ t: Double) -> Double {
        params[id]?.value(at: t) ?? kind.params.first { $0.id == id }?.def ?? 0
    }
}

extension Effect {
    /// The idle ("alive") motion of this effect at layer-local time `t`: offset, extra rotation (degrees) and scale factor.
    func idle(_ t: Double) -> (dx: Double, dy: Double, rot: Double, scale: Double) {
        let f = v("speed", t), w = 2 * Double.pi * f * t
        switch kind {
        case .breathe: return (0, 0, 0, 1 + v("amount", t) * sin(w))
        case .hop: return (0, -v("height", t) * abs(sin(w / 2)), 0, 1)
        case .sway: return (0, 0, v("angle", t) * sin(w), 1)
        case .float: let d = v("distance", t); return (d * 0.5 * sin(w * 0.7 + 1), d * sin(w), 2 * sin(w * 0.5), 1)
        case .walk: return (0, -v("height", t) * abs(sin(w / 2)), v("angle", t) * sin(w / 2), 1)
        default: return (0, 0, 0, 1)
        }
    }
}

/// Smooth deterministic noise in -1…1 (cosine-interpolated hashed values), for wiggle.
func smoothNoise(_ x: Double, seed: Double) -> Double {
    func hash(_ i: Double) -> Double {
        let s = sin(i * 127.1 + seed * 311.7) * 43758.5453
        return (s - s.rounded(.down)) * 2 - 1
    }
    let i = x.rounded(.down), f = x - i
    let u = (1 - cos(f * .pi)) / 2
    return hash(i) * (1 - u) + hash(i + 1) * u
}

extension EffectKind {
    /// Effects that change where/how often the layer is drawn rather than its pixels.
    public var isTransform: Bool { category == .motion }
}
