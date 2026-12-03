import Foundation
import CoreGraphics

/// CapCut-style clip transitions, applied automatically at a layer's start (in) or end (out).
public enum TransitionKind: String, Codable, CaseIterable {
    case fade, dipBlack, flashWhite, slideLeft, slideRight, slideUp, slideDown, zoomIn, zoomOut, spin, blur, wipeLeft, wipeRight, circle, glitch, rise, pop

    /// Indonesian source label.
    public var label: String {
        switch self {
        case .fade: "Pudar"
        case .dipBlack: "Lewat hitam"
        case .flashWhite: "Kilat putih"
        case .slideLeft: "Geser ke kiri"
        case .slideRight: "Geser ke kanan"
        case .slideUp: "Geser ke atas"
        case .slideDown: "Geser ke bawah"
        case .zoomIn: "Zoom masuk"
        case .zoomOut: "Zoom keluar"
        case .spin: "Putar"
        case .blur: "Blur"
        case .wipeLeft: "Sapu ke kiri"
        case .wipeRight: "Sapu ke kanan"
        case .circle: "Lingkaran"
        case .glitch: "Glitch"
        case .rise: "Naik halus"
        case .pop: "Pop"
        }
    }
}

public struct Transition: Codable, Equatable {
    public var kind: TransitionKind
    public var duration: Double
    public init(kind: TransitionKind, duration: Double = 0.5) { self.kind = kind; self.duration = duration }
}

/// What the active transitions do to a layer at one moment (applied on top of its own animation).
public struct TransitionState {
    public var opacity = 1.0, dx = 0.0, dy = 0.0, scale = 1.0, rotation = 0.0, blur = 0.0, brightness = 0.0
    /// Reveal mask: kind (wipeLeft/wipeRight/circle) and how much is shown, 0…1.
    public var wipe: (kind: TransitionKind, progress: Double)?
}

extension Layer {
    public func transitionState(at t: Double, canvas: CGSize) -> TransitionState {
        var s = TransitionState()
        let len = outPoint - inPoint
        func apply(_ tr: Transition, _ raw: Double, entering: Bool) {
            // rise/pop arrive fast and settle (ease-out, or overshoot), and leave by speeding up; the rest stay symmetric for crossfades
            let p = switch tr.kind {
            case .rise, .pop: entering ? (tr.kind == .pop ? Easing.back : .easeOut).apply(raw) : 1 - Easing.easeIn.apply(1 - raw)
            default: Easing.easeInOut.apply(raw)
            }
            let a = 1 - p, dir: Double = entering ? 1 : -1
            switch tr.kind {
            case .fade: s.opacity *= p
            case .dipBlack: s.brightness -= a
            case .flashWhite: s.brightness += a
            case .slideLeft: s.dx += a * canvas.width * dir      // travels left: in from the right, out to the left
            case .slideRight: s.dx -= a * canvas.width * dir
            case .slideUp: s.dy += a * canvas.height * dir
            case .slideDown: s.dy -= a * canvas.height * dir
            case .zoomIn: s.scale *= entering ? 1 - 0.7 * a : 1 + 0.7 * a; s.opacity *= p
            case .zoomOut: s.scale *= entering ? 1 + 0.7 * a : 1 - 0.7 * a; s.opacity *= p
            case .spin: s.rotation += a * 180 * -dir; s.scale *= 1 - 0.6 * a; s.opacity *= p
            case .blur: s.blur += a * 40; s.opacity *= p
            case .wipeLeft, .wipeRight, .circle: s.wipe = (tr.kind, p)
            case .glitch:
                s.dx += sin(t * 97) * a * 60; s.dy += cos(t * 71) * a * 20
                if Int(t * 24) % 3 == 0 { s.brightness += a * 0.4 }
                s.opacity *= p
            case .rise: s.dy += a * canvas.height * 0.06 * dir; s.opacity *= p
            case .pop: s.scale *= 0.5 + 0.5 * p; s.opacity *= min(max(p * 2, 0), 1)
            }
        }
        if let tin = transitionIn {
            let d = min(tin.duration, len / 2)
            if d > 0, t < inPoint + d { apply(tin, max(t - inPoint, 0) / d, entering: true) }
        }
        if let tout = transitionOut {
            let d = min(tout.duration, len / 2)
            if d > 0, t > outPoint - d { apply(tout, max(outPoint - t, 0) / d, entering: false) }
        }
        return s
    }
}

extension Project {
    /// Deletes a layer and pulls every later clip in the same container back by its length (CapCut "delete" on the main track).
    public mutating func rippleDelete(_ id: UUID) {
        guard let gone = layers.first(where: { $0.id == id }) else { return }
        let length = gone.outPoint - gone.inPoint
        let removed = Set([id] + descendants(of: id).map(\.id))
        layers.removeAll { removed.contains($0.id) }
        for i in layers.indices where layers[i].group == gone.group && layers[i].inPoint >= gone.outPoint - 1e-9 {
            layers[i].shift(by: -length)
        }
    }
}

extension Layer {
    /// Moves the start of the clip to `t` while every remaining frame stays where it was: a forward media clip
    /// skips into its media (never before its start), a reversed one keeps `sourceIn` (its left edge is the media's end).
    public mutating func trimIn(to t: Double) {
        guard kind == .video || kind == .audio else { inPoint = t; return }
        let s = max(speed, 0.0001)
        if reversed {
            let earliest = mediaDuration > 0 ? outPoint - (mediaDuration - sourceIn) / s : -Double.infinity
            inPoint = max(t, earliest)
        } else {
            let newIn = max(t, inPoint - sourceIn / s)
            sourceIn += (newIn - inPoint) * s
            inPoint = newIn
        }
    }
}
