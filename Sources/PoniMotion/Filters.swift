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
