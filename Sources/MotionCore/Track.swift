import Foundation

public enum Prop: String, Codable, CaseIterable {
    case x, y, scale, scaleX, scaleY, rotation, rotationX, rotationY, skewX, skewY, opacity, anchorX, anchorY
    case reveal // text only: share of characters shown (typewriter)
    case volume // video/audio
    case cropLeft, cropRight, cropTop, cropBottom // share of the content hidden at each edge, 0…0.95
    case counter // text only: the number shown for {n} / {n1}

    /// Value when a layer has no track for this property (older files).
    public var fallback: Double { [.reveal, .volume, .scaleX, .scaleY].contains(self) ? 1 : 0 }
}

public enum Easing: String, Codable, CaseIterable {
    case linear, easeIn, easeOut, easeInOut, bounce, hold, easyEase, back, elastic, custom

    /// Control points for presets that are bezier curves; also where the graph editor's handles start from.
    public var bezier: [Double]? {
        switch self {
        case .linear: [0, 0, 1, 1]
        // exact bezier forms of p³, 1-(1-p)³ and smoothstep, so handles match the drawn curve
        case .easeIn: [1.0 / 3, 0, 2.0 / 3, 0]
        case .easeOut: [1.0 / 3, 1, 2.0 / 3, 1]
        case .easeInOut: [1.0 / 3, 0, 2.0 / 3, 1]
        case .easyEase: [0.33, 0, 0.67, 1]
        case .back: [0.34, 1.56, 0.64, 1]
        case .bounce, .elastic, .hold, .custom: nil
        }
    }

    public func apply(_ p: Double) -> Double {
        switch self {
        case .easyEase, .back, .custom: return cubicBezier(bezier ?? [0, 0, 1, 1], p)
        case .elastic:
            if p <= 0 || p >= 1 { return p <= 0 ? 0 : 1 }
            return pow(2, -10 * p) * sin((p * 10 - 0.75) * 2 * .pi / 3) + 1
        case .linear: return p
        case .easeIn: return p * p * p
        case .easeOut: return 1 - pow(1 - p, 3)
        case .easeInOut: return p * p * (3 - 2 * p)
        case .hold: return p < 1 ? 0 : 1
        case .bounce: // standard easeOutBounce
            let n = 7.5625, d = 2.75
            if p < 1 / d { return n * p * p }
            if p < 2 / d { let q = p - 1.5 / d; return n * q * q + 0.75 }
            if p < 2.5 / d { let q = p - 2.25 / d; return n * q * q + 0.9375 }
            let q = p - 2.625 / d; return n * q * q + 0.984375
        }
    }
}

/// y of a CSS-style cubic-bezier(x1, y1, x2, y2) at x = p. y may overshoot 0…1; x is monotonic.
public func cubicBezier(_ b: [Double], _ p: Double) -> Double {
    let x1 = b[0], y1 = b[1], x2 = b[2], y2 = b[3]
    func coord(_ s: Double, _ c1: Double, _ c2: Double) -> Double { 3 * (1 - s) * (1 - s) * s * c1 + 3 * (1 - s) * s * s * c2 + s * s * s }
    if p <= 0 { return 0 }
    if p >= 1 { return 1 }
    var s = p
    for _ in 0..<8 { // Newton
        let dx = 3 * (1 - s) * (1 - s) * x1 + 6 * (1 - s) * s * (x2 - x1) + 3 * s * s * (1 - x2)
        if abs(dx) < 1e-6 { break }
        s -= (coord(s, x1, x2) - p) / dx
    }
    if s < 0 || s > 1 || abs(coord(s, x1, x2) - p) > 1e-6 { // bisection fallback
        var lo = 0.0, hi = 1.0
        for _ in 0..<60 { s = (lo + hi) / 2; if coord(s, x1, x2) < p { lo = s } else { hi = s } }
    }
    return coord(s, y1, y2)
}

/// Graph-editor handles (time, value) of a segment from key `a` to key `b`.
public func handles(_ b: [Double], from a: (t: Double, v: Double), to z: (t: Double, v: Double))
    -> (out: (t: Double, v: Double), in: (t: Double, v: Double)) {
    let dt = z.t - a.t, dv = z.v - a.v
    return ((a.t + b[0] * dt, a.v + b[1] * dv), (a.t + b[2] * dt, a.v + b[3] * dv))
}

/// Inverse of `handles`. x is clamped to 0…1 (time can't run backwards); on a flat segment y can't be
/// derived, so `keeping`'s y values stay.
public func bezierFromHandles(out o: (t: Double, v: Double), in i: (t: Double, v: Double),
                              from a: (t: Double, v: Double), to z: (t: Double, v: Double), keeping old: [Double]) -> [Double] {
    let dt = z.t - a.t, dv = z.v - a.v
    func x(_ t: Double) -> Double { min(max((t - a.t) / dt, 0), 1) }
    func y(_ v: Double, _ fallback: Double) -> Double { abs(dv) < 1e-9 ? fallback : (v - a.v) / dv }
    return [x(o.t), y(o.v, old[1]), x(i.t), y(i.v, old[3])]
}

/// A keyframe; its easing shapes the segment that starts at it.
public struct Key: Codable, Equatable {
    public var value: Double
    public var easing: Easing = .easeInOut
    /// Control points when `easing == .custom` (dragged in the graph editor).
    public var bezier: [Double]?

    public init(value: Double, easing: Easing = .easeInOut, bezier: [Double]? = nil) {
        self.value = value; self.easing = easing; self.bezier = bezier
    }

    public func curve(_ p: Double) -> Double { easing == .custom ? cubicBezier(bezier ?? [0, 0, 1, 1], p) : easing.apply(p) }
}

/// One animatable property: a static value until the first keyframe is added.
public struct Track: Codable, Equatable {
    public var base: Double
    public var keys: [Double: Key] = [:]

    public init(_ base: Double) { self.base = base }

    public func value(at t: Double) -> Double {
        let sorted = keys.sorted { $0.key < $1.key }
        guard let first = sorted.first, let last = sorted.last else { return base }
        if t <= first.key { return first.value.value }
        if t >= last.key { return last.value.value }
        let i = sorted.firstIndex { $0.key > t }!
        let a = sorted[i - 1], b = sorted[i]
        let p = a.value.curve((t - a.key) / (b.key - a.key))
        return a.value.value + (b.value.value - a.value.value) * p
    }

    /// Auto-key: once a track is animated, editing writes a keyframe at `t`.
    public mutating func set(_ v: Double, at t: Double) {
        if keys.isEmpty { base = v } else { keys[t, default: Key(value: v)].value = v }
    }

    public mutating func toggleKey(at t: Double) {
        if let k = keys.removeValue(forKey: t) {
            if keys.isEmpty { base = k.value }
        } else {
            keys[t] = Key(value: value(at: t))
        }
    }

    public mutating func moveKey(from: Double, to: Double) {
        guard from != to, let k = keys.removeValue(forKey: from) else { return }
        keys[to] = k
    }

    public mutating func setEasing(_ e: Easing, at t: Double) { keys[t]?.easing = e }
}
