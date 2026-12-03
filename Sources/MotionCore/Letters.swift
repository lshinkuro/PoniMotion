import Foundation
import CoreText

/// Per-letter animation for text layers (Alight Motion's text animator): each character enters
/// one after another from the layer's start, and optionally leaves before its end.
public struct LetterAnimation: Codable, Hashable {
    public enum Kind: String, Codable, CaseIterable { case none, fade, rise, drop, slide, pop, blur, spin, wave }
    public enum Order: String, Codable, CaseIterable { case forward, backward, center, random }
    public var kind = Kind.none
    public var stagger = 0.05  // seconds between letters
    public var duration = 0.5  // seconds per letter
    public var order = Order.forward
    public var exit = false    // also animate out, finishing at the layer's end
    public init(kind: Kind = .none, stagger: Double = 0.05, duration: Double = 0.5, order: Order = .forward, exit: Bool = false) {
        self.kind = kind; self.stagger = stagger; self.duration = duration; self.order = order; self.exit = exit
    }
}

/// How one letter is drawn at a moment, relative to its resting place.
public struct LetterState: Equatable {
    public var opacity = 1.0, dx = 0.0, dy = 0.0, scale = 1.0, rotation = 0.0, blur = 0.0
}

/// A character and where it rests inside the text box (top-left of its line, before alignment padding).
public struct LetterPlace: Equatable {
    public var index: Int // character offset in the whole text (newlines count), for the typewriter
    public var char: String
    public var x: Double
    public var y: Double
}

extension Layer {
    private var ctFont: CTFont {
        fontName.map { CTFontCreateWithName($0 as CFString, fontSize, nil) } ?? CTFontCreateUIFontForLanguage(.emphasizedSystem, fontSize, nil)!
    }

    /// Every visible character of `text` with its resting position (alignment applied within the widest line).
    public func letterPlaces(_ text: String) -> [LetterPlace] {
        let font = ctFont
        let lineHeight = CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
        let lines = text.components(separatedBy: "\n").map { s -> (String, CTLine) in
            let attr = NSAttributedString(string: s.isEmpty ? " " : s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font,
                                                                                 kCTKernAttributeName as NSAttributedString.Key: tracking])
            return (s, CTLineCreateWithAttributedString(attr))
        }
        let widths = lines.map { CTLineGetTypographicBounds($0.1, nil, nil, nil) }
        let box = ceil(widths.max() ?? 0) + 4
        var out: [LetterPlace] = [], index = 0
        for (n, (s, line)) in lines.enumerated() {
            let shift = switch alignment { case .leading: 0.0; case .center: (box - widths[n]) / 2; case .trailing: box - widths[n] }
            var u = 0
            for ch in s {
                let x = CTLineGetOffsetForStringIndex(line, u, nil)
                if !ch.isWhitespace { out.append(LetterPlace(index: index, char: String(ch), x: shift + x, y: Double(n) * (lineHeight + lineSpacing))) }
                u += ch.utf16.count; index += 1
            }
            index += 1 // the newline
        }
        return out
    }

    /// State of each of `n` letters at time t.
    public func letterStates(_ n: Int, at t: Double) -> [LetterState] {
        let a = letterAnim
        guard a.kind != .none, n > 0 else { return Array(repeating: LetterState(), count: n) }
        let rank: [Int] = switch a.order {
        case .forward: Array(0..<n)
        case .backward: (0..<n).map { n - 1 - $0 }
        case .center: (0..<n).map { Int(abs(Double($0) - Double(n - 1) / 2).rounded(.down)) }
        case .random:
            // deterministic shuffle: letters ordered by a hash of their index
            { let order = (0..<n).sorted { h($0) < h($1) }; var r = [Int](repeating: 0, count: n); for (k, i) in order.enumerated() { r[i] = k }; return r }()
        }
        let last = rank.max() ?? 0, dur = max(a.duration, 0.01), size = fontSize, local = t - inPoint
        return (0..<n).map { i in
            var p = min(max((local - Double(rank[i]) * a.stagger) / dur, 0), 1)
            if a.exit { p = min(p, min(max((outPoint - Double(last - rank[i]) * a.stagger - t) / dur, 0), 1)) }
            let e = 1 - pow(1 - p, 3) // ease out
            var s = LetterState(opacity: e)
            switch a.kind {
            case .none, .fade: break
            case .rise: s.dy = (1 - e) * size * 0.5
            case .drop: s.dy = -(1 - e) * size * 0.5
            case .slide: s.dx = (1 - e) * size * 0.8
            case .pop:
                let c1 = 1.70158, q = p - 1
                s.scale = 1 + (c1 + 1) * q * q * q + c1 * q * q // back ease: overshoots, then settles
                s.opacity = min(p * 3, 1)
            case .blur: s.blur = (1 - e) * size * 0.15
            case .spin: s.rotation = (1 - e) * -180; s.scale = e
            case .wave: s.dy = sin(local * 2 * .pi * 1.2 - Double(i) * 0.5) * size * 0.12
            }
            return s
        }
    }
}

private func h(_ i: Int) -> Double { let s = sin(Double(i) * 12.9898 + 4.1414) * 43758.5453; return s - s.rounded(.down) }
