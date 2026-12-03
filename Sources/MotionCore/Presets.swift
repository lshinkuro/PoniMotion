import Foundation
import CoreGraphics

/// One-click in/out animations; they write ordinary keyframes the user can edit afterwards.
public enum AnimPreset: String, CaseIterable {
    case fade, slideLeft, slideRight, slideUp, slideDown, pop, spin, bounce, typewriter

    public var label: String {
        switch self {
        case .fade: "Pudar"
        case .slideLeft: "Geser ke kiri"
        case .slideRight: "Geser ke kanan"
        case .slideUp: "Geser ke atas"
        case .slideDown: "Geser ke bawah"
        case .pop: "Pop"
        case .spin: "Putar"
        case .bounce: "Pantul"
        case .typewriter: "Mesin ketik"
        }
    }
}

extension Layer {
    /// Writes the preset at the layer's start (in) or end (out). The layer's current look is the "rest" state.
    public mutating func apply(_ p: AnimPreset, out: Bool, canvas: CGSize) {
        let dur = p == .typewriter ? max(0.5, Double(text.count) * 0.05) : 0.5
        let rest = out ? outPoint - dur : inPoint + dur, edge = out ? outPoint : inPoint
        let s = naturalSize, far = max(canvas.width, canvas.height) + max(s.width, s.height)

        func animate(_ prop: Prop, from away: (Double) -> Double, easing: Easing) {
            if tracks[prop] == nil { tracks[prop] = Track(prop.fallback) }
            let value = v(prop, rest)
            let first = out ? (rest, value) : (edge, away(value))
            let second = out ? (edge, away(value)) : (rest, value)
            tracks[prop]!.keys[first.0] = Key(value: first.1, easing: easing)
            tracks[prop]!.keys[second.0] = Key(value: second.1, easing: easing)
        }

        // in: from "away" to rest; out: rest to "away". Slide names are the direction of travel.
        let sign: Double = out ? -1 : 1
        switch p {
        case .fade: animate(.opacity, from: { _ in 0 }, easing: .easyEase)
        case .slideLeft: animate(.x, from: { $0 + far * sign }, easing: out ? .easeIn : .easeOut)
        case .slideRight: animate(.x, from: { $0 - far * sign }, easing: out ? .easeIn : .easeOut)
        case .slideUp: animate(.y, from: { $0 + far * sign }, easing: out ? .easeIn : .easeOut)
        case .slideDown: animate(.y, from: { $0 - far * sign }, easing: out ? .easeIn : .easeOut)
        case .pop: animate(.scale, from: { _ in 0 }, easing: out ? .easeIn : .back)
        case .spin:
            animate(.rotation, from: { $0 - 360 * sign }, easing: .easyEase)
            animate(.scale, from: { _ in 0 }, easing: .easyEase)
        case .bounce: animate(.y, from: { $0 - far * sign }, easing: out ? .easeIn : .bounce)
        case .typewriter: animate(.reveal, from: { _ in 0 }, easing: .linear)
        }
    }
}
