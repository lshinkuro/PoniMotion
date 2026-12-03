import SwiftUI
import AVFoundation
import MapKit
import NaturalLanguage
import MotionCore

/// One narrated scene after voicing: where it sits on the timeline and its voice clip (nil if speech failed).
struct StoryLine {
    var text: String
    var start: Double
    var length: Double
    var voice: MediaInfo?
}

// MARK: Voice-over (macOS speech, offline, free)

enum Narrator {
    /// Best installed voice for the text's language (premium > enhanced > default), no novelty voices.
    static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        let lang = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? "id"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix(lang) && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.voiceTraits.contains(.isPersonalVoice)
        }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "id-ID")
    }

    /// Speaks `text` into a CAF file.
    @MainActor static func speak(_ text: String, to url: URL) async throws {
        let synth = AVSpeechSynthesizer()
        let u = AVSpeechUtterance(string: text)
        u.voice = voice(for: text)
        var file: AVAudioFile?
        var done = false
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            synth.write(u) { buffer in
                guard !done else { return }
                guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { // an empty buffer marks the end
                    done = true
                    file = nil // closes the file
                    _ = synth // keep the synthesizer alive until the end
                    c.resume()
                    return
                }
                do {
                    if file == nil { file = try AVAudioFile(forWriting: url, settings: pcm.format.settings, commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved) }
                    try file?.write(from: pcm)
                } catch { done = true; c.resume(throwing: error) }
            }
        }
    }

    /// Voices every scene and lays them end to end. A scene lasts its speech plus a short pause, or its estimate if speech failed.
    @MainActor static func voiceScenes(_ scenes: [AISpec.Scene], into root: URL) async -> [StoryLine] {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-voice-\(UUID())")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        var lines: [StoryLine] = [], t = 0.0
        for (i, s) in scenes.enumerated() {
            let url = tmp.appendingPathComponent("narasi-\(i + 1).caf")
            var info: MediaInfo?
            if !s.narration.isEmpty, (try? await speak(s.narration, to: url)) != nil {
                info = try? await MediaStore.importMedia(url, into: root)
            }
            let est = s.duration.isFinite ? min(max(s.duration, 1), 60) : 4
            let length = info.map { max($0.duration + 0.6, 1.5) } ?? est
            lines.append(StoryLine(text: s.narration, start: t, length: length, voice: info))
            t += length
        }
        return lines
    }
}

// MARK: Timing

extension AISpec {
    /// Moves every time from the model's estimated scene lengths onto the voiced ones (piecewise linear per scene).
    func retimed(to lines: [StoryLine]) -> AISpec {
        guard let scenes, !scenes.isEmpty, scenes.count == lines.count else { return self }
        var est: [Double] = [0]
        for s in scenes { est.append(est.last! + (s.duration.isFinite ? min(max(s.duration, 1), 60) : 4)) }
        func map(_ t: Double) -> Double {
            guard t.isFinite else { return t }
            for i in lines.indices where t < est[i + 1] || i == lines.count - 1 {
                let span = est[i + 1] - est[i]
                return t <= est[i + 1] ? lines[i].start + max(t - est[i], 0) * lines[i].length / span
                                       : lines[i].start + lines[i].length + (t - est[i + 1]) // past the last scene: plain shift
            }
            return t
        }
        var out = self
        let end = lines.last.map { $0.start + $0.length } ?? duration
        out.duration = max(map(duration), end)
        for i in out.layers.indices {
            out.layers[i].inPoint = map(layers[i].inPoint)
            out.layers[i].outPoint = layers[i].outPoint >= duration ? out.duration : map(layers[i].outPoint) // "until the end" stays so
            for k in out.layers[i].keyframes.indices { out.layers[i].keyframes[k].time = map(layers[i].keyframes[k].time) }
        }
        return out
    }
}

// MARK: Captions

enum Captions {
    /// Splits narration into lines of at most `maxChars` (whole words), timed by their share of characters within the voiced part.
    static func chunks(_ line: StoryLine, maxChars: Int = 30) -> [(text: String, start: Double, end: Double)] {
        var groups: [String] = []
        for w in line.text.split(whereSeparator: \.isWhitespace) {
            if let last = groups.last, last.count + 1 + w.count <= maxChars { groups[groups.count - 1] += " " + w } else { groups.append(String(w)) }
        }
        guard !groups.isEmpty else { return [] }
        let spoken = line.voice.map { min($0.duration, line.length) } ?? line.length
        let total = Double(groups.map(\.count).reduce(0, +))
        var t = line.start
        return groups.enumerated().map { i, g in
            let end = i == groups.count - 1 ? line.start + line.length : t + spoken * Double(g.count) / total
            defer { t = end }
            return (g, t, end)
        }
    }

    static func layers(_ lines: [StoryLine], in d: Project) -> [Layer] {
        let size = (min(d.width, d.height) * 0.05).rounded()
        let fit = Int(d.width * 0.85 / (size * 0.55)) // rough average glyph width of the bold system font
        return lines.flatMap { chunks($0, maxChars: fit) }.map { c in
            var l = Project.newLayer(.text, in: d)
            l.name = tr("Teks") + ": " + String(c.text.prefix(24))
            l.text = c.text
            l.fontSize = size
            l.color = RGBA(1, 1, 1)
            l.tracks[.x] = Track(d.width / 2); l.tracks[.y] = Track(d.height * 0.88)
            l.inPoint = d.snap(c.start); l.outPoint = max(d.snap(c.end), l.inPoint + 1 / d.fps)
            var shadow = Effect(kind: .dropShadow) // readable over photos
            shadow.params["distance"] = Track(0); shadow.params["blur"] = Track(12); shadow.params["opacity"] = Track(0.9)
            l.effects = [shadow]
            return l
        }
    }
}

// MARK: Icons and maps (become image layers)

enum StoryVisuals {
    /// An SF Symbol drawn in one colour as PNG, or nil if the name doesn't exist.
    @MainActor static func icon(_ name: String, color: RGBA, size: CGFloat = 512) -> Data? {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a)]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(img.size.width.rounded(.up)), pixelsHigh: Int(img.size.height.rounded(.up)),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Apple Maps snapshot centred on a place, with a pin. Needs internet.
    @MainActor static func map(_ place: String, size: CGSize, dark: Bool) async -> Data? {
        guard let mark = try? await CLGeocoder().geocodeAddressString(place).first, let loc = mark.location else { return nil }
        let radius = (mark.region as? CLCircularRegion)?.radius ?? 50_000
        let span = min(max(radius * 3, 20_000), 4_000_000)
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: span, longitudinalMeters: span * size.width / max(size.height, 1))
        o.size = size
        o.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        guard let snap = try? await MKMapSnapshotter(options: o).start() else { return nil }
        let img = snap.image
        let out = NSImage(size: img.size)
        out.lockFocus()
        img.draw(at: .zero, from: .zero, operation: .copy, fraction: 1)
        let r = min(size.width, size.height) * 0.035, c = CGPoint(x: size.width / 2, y: size.height / 2)
        NSColor.white.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - r * 1.4, y: c.y - r * 1.4, width: r * 2.8, height: r * 2.8)).fill()
        NSColor(srgbRed: 0.96, green: 0.25, blue: 0.37, alpha: 1).setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)).fill()
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation else { return nil }
        return imagePNG(tiff)
    }
}
