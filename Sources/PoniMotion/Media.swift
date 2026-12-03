import SwiftUI
import AVFoundation
import MotionCore

struct MediaInfo { var name: String; var isVideo: Bool; var hasAudio: Bool; var duration: Double; var size: CGSize }

enum MediaStore {
    /// An untitled project's media folder (moved into the package on save).
    static func newRoot() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PoniMotion/Media/\(UUID().uuidString)", isDirectory: true)
    }

    /// Copies a video/audio file into the project's media folder (originals are never touched) and reads its facts.
    static func importMedia(_ src: URL, into root: URL) async throws -> MediaInfo {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let name = "\(UUID().uuidString).\(src.pathExtension.lowercased())"
        let dst = root.appendingPathComponent(name)
        try FileManager.default.copyItem(at: src, to: dst)
        if isFragmented(dst) {
            let fixed = try await remuxed(dst)
            defer { try? FileManager.default.removeItem(at: fixed) }
            return try await importMedia(fixed, into: root)
        }
        let asset = AVURLAsset(url: dst)
        let duration = try await asset.load(.duration).seconds
        let video = try await asset.loadTracks(withMediaType: .video).first
        let audio = try await asset.loadTracks(withMediaType: .audio).first
        var size = CGSize.zero
        if let video {
            let (n, t) = try await video.load(.naturalSize, .preferredTransform)
            let r = CGRect(origin: .zero, size: n).applying(t) // rotated phone videos
            size = CGSize(width: abs(r.width), height: abs(r.height))
        }
        return MediaInfo(name: name, isVideo: video != nil, hasAudio: audio != nil, duration: duration.isFinite ? duration : 0, size: size)
    }

    /// Fragmented MP4 (DASH downloads, often renamed .mp3/.m4a) has no seek index: playback stops when the preview
    /// or export starts past the first fragment. Detected by a top-level `moof` box.
    static func isFragmented(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        var at: UInt64 = 0
        for _ in 0..<64 { // the first boxes are enough: ftyp, moov, sidx, then moof
            try? h.seek(toOffset: at)
            guard let b = try? h.read(upToCount: 16), b.count >= 8 else { return false }
            var size = b.prefix(4).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            if size == 1, b.count == 16 { size = b[8..<16].reduce(UInt64(0)) { $0 << 8 | UInt64($1) } }
            let type = String(decoding: b[4..<8], as: UTF8.self)
            if type == "moof" { return true }
            guard size >= 8, type.allSatisfy({ $0.isASCII }) else { return false }
            at += size
        }
        return false
    }

    /// Rewrites the file as a regular, seekable MP4/M4A without re-encoding; the fragmented copy is removed.
    private static func remuxed(_ url: URL) async throws -> URL {
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let video = try await !asset.loadTracks(withMediaType: .video).isEmpty
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(video ? "mp4" : "m4a")")
        guard let ex = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileReadCorruptFile) }
        try await ex.export(to: out, as: video ? .mp4 : .m4a)
        return out
    }
}

/// Decoded video frames, cached per file and frame (generators are reused per file).
@MainActor enum VideoFrames {
    private static var generators: [String: AVAssetImageGenerator] = [:]
    private static var cache: [String: CGImage] = [:]
    private static var order: [String] = []
    private static var bytes = 0
    private static let budget = 300 << 20 // decoded frames kept in memory

    static func frame(_ url: URL, at seconds: Double, exact: Bool = false) -> CGImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let key = "\(url.path)#\(Int((seconds * 60).rounded()))#\(exact)"
        if let hit = cache[key] { return hit }
        let genKey = "\(url.path)#\(exact)"
        let gen = generators[genKey] ?? {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true
            g.maximumSize = exact ? CGSize(width: 4096, height: 4096) : CGSize(width: 1280, height: 1280) // preview frames stay light
            generators[genKey] = g
            return g
        }()
        let tol = exact ? CMTime.zero : CMTime(value: 1, timescale: 60)
        gen.requestedTimeToleranceBefore = tol; gen.requestedTimeToleranceAfter = tol
        // shortcut: synchronous decode per frame; switch to AVPlayerItemVideoOutput if long-GOP playback stutters
        guard let img = try? gen.copyCGImage(at: CMTime(seconds: seconds, preferredTimescale: 600), actualTime: nil) else { return nil }
        cache[key] = img; order.append(key); bytes += img.bytesPerRow * img.height
        while bytes > budget, !order.isEmpty {
            if let old = cache.removeValue(forKey: order.removeFirst()) { bytes -= old.bytesPerRow * old.height }
        }
        return img
    }
}

/// Preview sound: one player per audible layer, started/stopped as the playhead enters and leaves it.
@MainActor enum AudioPreview {
    private static var players: [UUID: AVPlayer] = [:]

    static func tick(_ doc: Project, time t: Double, root: URL) {
        let shown = Set(doc.visibleLayers(at: t).map(\.id))
        let audible = doc.layers.filter { ($0.kind == .audio || ($0.kind == .video && $0.hasAudio)) && !$0.muted && !$0.reversed && $0.media != nil }
        for id in Set(players.keys).subtracting(audible.map(\.id)) { players.removeValue(forKey: id)?.pause() } // muted/deleted/reversed meanwhile
        for l in audible {
            let name = l.media!
            if shown.contains(l.id) {
                let p = players[l.id] ?? {
                    let p = AVPlayer(url: root.appendingPathComponent(name))
                    players[l.id] = p
                    return p
                }()
                p.volume = Float(min(max(l.v(.volume, t), 0), 1))
                let want = l.sourceTime(at: t)
                if p.rate == 0 || abs(p.currentTime().seconds - want) > 0.15 { // started, or drifted after a scrub
                    p.seek(to: CMTime(seconds: want, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                    p.rate = Float(l.speed)
                }
            } else { players[l.id]?.pause() }
        }
    }

    static func stop() { players.values.forEach { $0.pause() }; players = [:] }
    static func position(_ id: UUID) -> Double? { players[id]?.currentTime().seconds }
}

@MainActor func pickMedia(into editor: Editor, musicOnly: Bool = false) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = musicOnly ? [.audio, .mp3, .wav, .aiff, .mpeg4Audio]
        : [.png, .jpeg, .heic, .webP, .movie, .mpeg4Movie, .quickTimeMovie, .audio, .mp3, .wav, .aiff, .mpeg4Audio]
    guard panel.runModal() == .OK else { return }
    importFiles(panel.urls, into: editor)
}

/// Images, videos and audio from the open panel or dropped from Finder, added in order.
@MainActor func importFiles(_ urls: [URL], into editor: Editor) {
    Task {
        for url in urls {
            do {
                let type = UTType(filenameExtension: url.pathExtension)
                if type?.conforms(to: .image) == true { editor.add(.image, imageData: try importImage(url)); continue }
                guard type?.conforms(to: .audiovisualContent) == true else { continue } // ignore other dropped files
                let name = url.deletingPathExtension().lastPathComponent
                editor.addMedia(try await MediaStore.importMedia(url, into: editor.mediaRoot), name: name)
            } catch { NSAlert(error: error).runModal() }
        }
    }
}

/// Peak levels (0…1) of a media file's sound, for drawing waveforms. Cached per file and bin count.
@MainActor enum Waveform {
    private static var cache: [String: [Double]] = [:]

    static func peaks(_ url: URL, bins: Int) -> [Double] {
        let key = "\(url.path)#\(bins)"
        if let hit = cache[key] { return hit }
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { cache[key] = []; return [] }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVNumberOfChannelsKey: 1,
        ])
        reader.add(out)
        reader.startReading()
        var samples: [Float] = []
        while let sb = out.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sb) {
            let n = CMBlockBufferGetDataLength(block) / 4
            var chunk = [Float](repeating: 0, count: n)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n * 4, destination: &chunk)
            samples += chunk
        }
        guard !samples.isEmpty else { cache[key] = []; return [] }
        let per = max(samples.count / bins, 1)
        let result = (0..<bins).map { b -> Double in
            let lo = min(b * per, samples.count), hi = min(lo + per, samples.count)
            return Double(samples[lo..<hi].map { abs($0) }.max() ?? 0)
        }
        cache[key] = result
        return result
    }
}
