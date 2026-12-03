import Foundation
import MotionCore

/// One-click looks (CapCut "Filter"): a few colour effects with tuned values, added to the layer's stack.
enum FilterPreset: String, CaseIterable {
    case warm, cool, vintage, cinematic, mono, faded, vivid

    var label: String {
        switch self {
        case .warm: "Hangat"
        case .cool: "Dingin"
        case .vintage: "Vintage"
        case .cinematic: "Sinematik"
        case .mono: "Hitam Putih"
        case .faded: "Pudar"
        case .vivid: "Vivid"
        }
    }

    var effects: [Effect] {
        func e(_ k: EffectKind, _ p: [String: Double] = [:], _ c: [String: RGBA] = [:]) -> Effect {
            var x = Effect(kind: k)
            for (n, v) in p { x.params[n] = Track(v) }
            for (n, v) in c { x.colors[n] = v }
            return x
        }
        switch self {
        case .warm: return [e(.tint, ["amount": 0.25], ["dark": RGBA(0.1, 0.05, 0), "light": RGBA(1, 0.9, 0.75)]), e(.vibrance, ["amount": 0.2])]
        case .cool: return [e(.tint, ["amount": 0.25], ["dark": RGBA(0, 0.05, 0.12), "light": RGBA(0.82, 0.92, 1)]), e(.hueSaturation, ["saturation": 0.95])]
        case .vintage: return [e(.tint, ["amount": 0.45], ["dark": RGBA(0.15, 0.1, 0.05), "light": RGBA(1, 0.93, 0.8)]),
                               e(.brightnessContrast, ["contrast": 0.9]), e(.noise, ["amount": 0.15]), e(.vignette, ["intensity": 1])]
        case .cinematic: return [e(.brightnessContrast, ["contrast": 1.2]), e(.hueSaturation, ["saturation": 0.85]),
                                 e(.tint, ["amount": 0.3], ["dark": RGBA(0, 0.15, 0.2), "light": RGBA(1, 0.85, 0.7)]), e(.vignette, ["intensity": 0.8])]
        case .mono: return [e(.blackWhite), e(.brightnessContrast, ["contrast": 1.15])]
        case .faded: return [e(.brightnessContrast, ["contrast": 0.8, "brightness": 0.05]), e(.hueSaturation, ["saturation": 0.7])]
        case .vivid: return [e(.vibrance, ["amount": 0.6]), e(.hueSaturation, ["saturation": 1.25]), e(.brightnessContrast, ["contrast": 1.1])]
        }
    }
}

/// One-click looks for text and shapes: colour, gradient, outline, 3D depth, box and glow together.
enum StylePreset: String, CaseIterable {
    case plain, gold3D, retro, longShadow, neon, outline, label, gradient, comic
    case clay, paper, grain, voxel, isometric, doodle

    var label: String {
        switch self {
        case .plain: "Polos"
        case .gold3D: "Emas 3D"
        case .retro: "Retro 3D"
        case .longShadow: "Bayangan panjang"
        case .neon: "Neon"
        case .outline: "Garis saja"
        case .label: "Label kotak"
        case .gradient: "Gradasi"
        case .comic: "Komik"
        case .clay: "Clay / gembung"
        case .paper: "Potongan kertas"
        case .grain: "Editorial grain"
        case .voxel: "Voxel"
        case .isometric: "Isometrik"
        case .doodle: "Doodle papan tulis"
        }
    }

    /// Replaces the layer's look; effects an earlier preset adds are dropped first, other effects stay.
    func apply(to l: inout Layer) {
        l.fill = Fill(); l.stroke = Stroke(); l.depth = Depth(); l.textBox = TextBox()
        l.effects.removeAll { [.glow, .dropShadow, .puffy, .noise, .pixelate].contains($0.kind) }
        func fx(_ k: EffectKind, _ p: [String: Double]) {
            var e = Effect(kind: k)
            for (id, v) in p { e.params[id] = Track(v) }
            l.effects.append(e)
        }
        func still(_ p: Prop, _ v: Double) { if l.tracks[p]?.keys.isEmpty ?? true { l.tracks[p] = Track(v) } } // never wipes animation
        switch self {
        case .plain: l.color = RGBA(1, 1, 1)
        case .gold3D:
            l.color = RGBA(0.95, 0.87, 0.66); l.fill = Fill(kind: .linear, color2: RGBA(0.72, 0.54, 0.25), angle: 90)
            l.depth = Depth(amount: 18, angle: 60, color: RGBA(0.36, 0.24, 0.1))
        case .retro:
            l.color = RGBA(1, 0.95, 0.85); l.depth = Depth(amount: 14, angle: 45, color: RGBA(0.89, 0.34, 0.18))
        case .longShadow:
            l.color = RGBA(1, 1, 1); l.depth = Depth(amount: 140, angle: 45, color: RGBA(0, 0, 0, 0.45), fade: true)
        case .neon:
            l.color = RGBA(0.35, 0.95, 1)
            var g = Effect(kind: .glow); g.params["radius"] = Track(28); g.params["intensity"] = Track(1.6)
            l.effects.append(g)
        case .outline: l.color = RGBA(1, 1, 1, 0); l.stroke = Stroke(color: RGBA(1, 1, 1), width: 4)
        case .label: l.color = RGBA(1, 1, 1); l.textBox = TextBox(on: true)
        case .gradient: l.color = RGBA(1, 0.42, 0.62); l.fill = Fill(kind: .linear, color2: RGBA(0.55, 0.36, 0.96), angle: 0)
        case .comic:
            l.color = RGBA(1, 0.85, 0.1); l.stroke = Stroke(color: RGBA(0, 0, 0), width: 6)
            l.depth = Depth(amount: 10, angle: 45, color: RGBA(0, 0, 0))
        case .clay:
            l.color = RGBA(0.98, 0.7, 0.6)
            let size = l.kind == .text ? l.fontSize * 0.5 : min(l.width, l.height) // puffiness has to fit inside the strokes
            fx(.puffy, ["radius": min(max(size * 0.15, 4), 200)]); fx(.dropShadow, ["distance": 18, "angle": 70, "blur": 30, "opacity": 0.3])
        case .paper:
            fx(.dropShadow, ["distance": 6, "angle": 70, "blur": 8, "opacity": 0.35]); fx(.noise, ["amount": 0.08])
        case .grain:
            fx(.noise, ["amount": 0.35])
        case .voxel:
            fx(.pixelate, ["size": 20]); l.depth = Depth(amount: 16, angle: 45, color: RGBA(0, 0, 0, 0.5))
        case .isometric:
            // the classic isometric projection: squash, shear 30°, turn −30°, with the side extruded downwards
            still(.scaleY, 0.866); still(.skewX, 30); still(.rotation, -30)
            l.depth = Depth(amount: 24, angle: 90, color: RGBA(0, 0, 0, 0.45))
        case .doodle:
            l.color = RGBA(0.1, 0.1, 0.12)
            if l.kind == .text { l.fontName = "Marker Felt" }
        }
    }
}
