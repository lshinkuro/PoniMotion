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
    case chromaKey
    case twirl, bulge
    case wiggle, repeater

    public var category: EffectCategory {
        switch self {
        case .gaussianBlur, .directionalBlur, .zoomBlur, .sharpen: .blur
        case .brightnessContrast, .hueSaturation, .exposure, .vibrance, .tint, .blackWhite, .invert, .posterize, .threshold: .color
        case .glow, .dropShadow, .outline, .pixelate, .vignette, .noise, .edges: .stylize
        case .chromaKey: .keying
        case .twirl, .bulge: .distort
        case .wiggle, .repeater: .motion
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
        case .chromaKey: "Chroma Key"
        case .twirl: "Pusaran"
        case .bulge: "Gembung"
        case .wiggle: "Goyang"
        case .repeater: "Gandakan"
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
        case .chromaKey: [ParamSpec("tolerance", "Toleransi", 0...1, 0.25), ParamSpec("softness", "Kelembutan", 0...1, 0.1)]
        case .twirl: [ParamSpec("angle", "Sudut", -720...720, 180), ParamSpec("radius", "Radius", 0...2000, 300)]
        case .bulge: [ParamSpec("scale", "Skala", -1...1, 0.5), ParamSpec("radius", "Radius", 0...2000, 300)]
        case .wiggle: [ParamSpec("frequency", "Frekuensi", 0...20, 3), ParamSpec("position", "Posisi", 0...300, 30),
                       ParamSpec("rotation", "Rotasi", 0...90, 5), ParamSpec("seed", "Seed", 0...100, 1)]
        case .repeater: [ParamSpec("copies", "Jumlah", 1...50, 5), ParamSpec("offsetX", "Geser X", -1000...1000, 80),
                         ParamSpec("offsetY", "Geser Y", -1000...1000, 0), ParamSpec("rotation", "Rotasi", -180...180, 0),
                         ParamSpec("scale", "Skala", 0.1...2, 1), ParamSpec("opacityStep", "Pudar", 0...1, 0)]
        }
    }

    public var colors: [ColorSpec] {
        switch self {
        case .tint: [ColorSpec("dark", "Gelap", RGBA(0.05, 0.05, 0.2)), ColorSpec("light", "Terang", RGBA(0.2, 0.83, 0.6))]
        case .dropShadow: [ColorSpec("color", "Warna", RGBA(0, 0, 0))]
        case .outline: [ColorSpec("color", "Warna", RGBA(1, 1, 1))]
        case .chromaKey: [ColorSpec("key", "Warna kunci", RGBA(0, 1, 0))]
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
    public var isTransform: Bool { self == .wiggle || self == .repeater }
}
