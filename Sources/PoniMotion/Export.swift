import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import MotionCore

enum ExportError: LocalizedError {
    case render, writer(Error?)
    var errorDescription: String? {
        switch self {
        case .render: tr("Satu frame gagal dirender.")
        case .writer(let e): tr("Penulisan file gagal: ") + (e?.localizedDescription ?? "")
        }
    }
}

enum ExportFormat: String, CaseIterable {
    case mp4, hevc, prores, gif, png, frame, m4a

    var label: String {
        switch self {
        case .mp4: "MP4 (H.264)"
        case .hevc: "MP4 (HEVC)"
        case .prores: tr("MOV ProRes 4444 (transparan)")
        case .gif: "GIF"
        case .png: tr("PNG sequence (folder)")
        case .frame: tr("Frame saat ini (PNG)")
        case .m4a: tr("Audio saja (M4A)")
        }
    }
    var ext: String { ["mp4", "mp4", "mov", "gif", "", "png", "m4a"][ExportFormat.allCases.firstIndex(of: self)!] }
    var contentType: UTType? { ext.isEmpty ? nil : UTType(filenameExtension: ext) }
    var supportsAlpha: Bool { self == .prores || self == .png || self == .frame || self == .gif }
}

struct ExportOptions {
    var format = ExportFormat.mp4
    var scale = 1.0          // 0.5, 1, 2
    var transparent = false  // only for alpha-capable formats
    var frameTime = 0.0      // `.frame`: which moment
}

/// Exports the project in the chosen format. Video formats carry the mixed audio of every audible layer.
@MainActor
func exportProject(_ doc: Project, to url: URL, options o: ExportOptions, mediaRoot: URL?, progress: @escaping (Double) -> Void = { _ in }) async throws {
    try? FileManager.default.removeItem(at: url) // the save panel already confirmed overwriting
    let clear = o.transparent && o.format.supportsAlpha
    func frame(_ t: Double) async throws -> CGImage {
        await ThreeFrames.prepare(doc, at: t)
        let r = ImageRenderer(content: SceneView(doc: doc, time: t, mediaRoot: mediaRoot, exact: true, transparent: clear))
        r.scale = o.scale
        guard let cg = r.cgImage else { throw ExportError.render }
        return cg
    }
    switch o.format {
    case .mp4, .hevc, .prores:
        try await writeMovie(doc, to: url, format: o.format, scale: o.scale, mediaRoot: mediaRoot, frame: frame, progress: progress)
    case .m4a:
        try await writeAudioOnly(doc, to: url, mediaRoot: mediaRoot)
        progress(1)
    case .frame:
        try await png(frame(doc.snap(o.frameTime))).write(to: url)
        progress(1)
    case .png:
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let n = doc.frameCount
        for i in 0..<n {
            try Task.checkCancellation()
            try await png(frame(Double(i) / doc.fps)).write(to: url.appendingPathComponent(String(format: "frame_%05d.png", i + 1)))
            progress(Double(i + 1) / Double(n))
            try await Task.sleep(for: .milliseconds(1))
        }
    case .gif:
        let gfps = min(doc.fps, 15.0), n = Int((doc.duration * gfps).rounded(.up))
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, n, nil) else { throw ExportError.render }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in 0..<n {
            try Task.checkCancellation()
            CGImageDestinationAddImage(dest, try await frame(Double(i) / gfps),
                                       [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / gfps]] as CFDictionary)
            progress(Double(i + 1) / Double(n))
            try await Task.sleep(for: .milliseconds(1))
        }
        guard CGImageDestinationFinalize(dest) else { throw ExportError.render }
    }
}

/// Old entry point kept for callers that only need H.264.
@MainActor
func exportMP4(_ doc: Project, to url: URL, mediaRoot: URL? = nil, progress: @escaping (Double) -> Void = { _ in }) async throws {
    try await exportProject(doc, to: url, options: ExportOptions(), mediaRoot: mediaRoot, progress: progress)
}

private func png(_ cg: CGImage) throws -> Data {
    guard let d = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { throw ExportError.render }
    return d
}

// MARK: Movie

@MainActor
private func writeMovie(_ doc: Project, to url: URL, format: ExportFormat, scale: Double, mediaRoot: URL?,
                        frame: (Double) async throws -> CGImage, progress: (Double) -> Void) async throws {
    let w = Int((doc.width * scale).rounded()) & ~1, h = Int((doc.height * scale).rounded()) & ~1 // codecs want even sizes
    let writer = try AVAssetWriter(outputURL: url, fileType: format == .prores ? .mov : .mp4)
    let codec: AVVideoCodecType = format == .prores ? .proRes4444 : format == .hevc ? .hevc : .h264
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
    ])
    writer.add(input)
    let audio = try await AudioMix.make(doc, mediaRoot: mediaRoot)
    var audioInput: AVAssetWriterInput?
    if audio != nil {
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                                                                       AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
        writer.add(a); audioInput = a
    }
    guard writer.startWriting() else { throw ExportError.writer(writer.error) }
    writer.startSession(atSourceTime: .zero)
    let audioPump = audio.map { AudioMix.pump($0, into: audioInput!, writer: writer) } // runs alongside the video frames

    let n = doc.frameCount
    do {
        for i in 0..<n {
            try Task.checkCancellation()
            let cg = try await frame(Double(i) / doc.fps)
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &pb)
            guard let pb else { throw ExportError.render }
            CVPixelBufferLockBaseAddress(pb, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            ctx?.clear(CGRect(x: 0, y: 0, width: w, height: h))
            ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            CVPixelBufferUnlockBaseAddress(pb, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard adaptor.append(pb, withPresentationTime: CMTime(value: Int64(i), timescale: Int32(doc.fps))) else { throw ExportError.writer(writer.error) }
            progress(Double(i + 1) / Double(n))
            try await Task.sleep(for: .milliseconds(1)) // lets the progress sheet draw and Cancel respond
        }
    } catch {
        audioPump?.cancel()
        await audioPump?.task.value
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url) // no half-written file left behind
        throw error
    }
    input.markAsFinished()
    await audioPump?.task.value
    writer.endSession(atSourceTime: CMTime(value: Int64(n), timescale: Int32(doc.fps)))
    await writer.finishWriting()
    if writer.status != .completed { throw ExportError.writer(writer.error) }
}

@MainActor
private func writeAudioOnly(_ doc: Project, to url: URL, mediaRoot: URL?) async throws {
    guard let mix = try await AudioMix.make(doc, mediaRoot: mediaRoot) else { throw ExportError.writer(nil) }
    let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
    let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                                                                   AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
    writer.add(a)
    guard writer.startWriting() else { throw ExportError.writer(writer.error) }
    writer.startSession(atSourceTime: .zero)
    await AudioMix.pump(mix, into: a, writer: writer).task.value
    writer.endSession(atSourceTime: CMTime(seconds: doc.duration, preferredTimescale: 600))
    await writer.finishWriting()
    if writer.status != .completed { throw ExportError.writer(writer.error) }
}

// MARK: Audio mix

/// Every audible layer (audio, or video with sound; not muted or reversed) placed on a composition at its
/// time with its speed and volume curve, read back as one mixed stream cut to the project's length.
enum AudioMix {
    struct Mix { let reader: AVAssetReader; let output: AVAssetReaderAudioMixOutput }

    @MainActor static func make(_ doc: Project, mediaRoot: URL?) async throws -> Mix? {
        guard let root = mediaRoot else { return nil }
        let comp = AVMutableComposition()
        var params: [AVMutableAudioMixInputParameters] = []
        let shownEver = doc.layers.filter { l in (l.kind == .audio || (l.kind == .video && l.hasAudio)) && !l.muted && !l.reversed && !l.hidden && l.media != nil }
        for l in shownEver {
            let asset = AVURLAsset(url: root.appendingPathComponent(l.media!))
            guard let src = try await asset.loadTracks(withMediaType: .audio).first,
                  let dst = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let start = max(l.inPoint, 0), end = min(l.outPoint, doc.duration)
            guard end > start else { continue }
            let srcRange = CMTimeRange(start: CMTime(seconds: l.sourceTime(at: start), preferredTimescale: 600),
                                       duration: CMTime(seconds: (end - start) * l.speed, preferredTimescale: 600))
            let at = CMTime(seconds: start, preferredTimescale: 600)
            try dst.insertTimeRange(srcRange, of: src, at: at)
            if l.speed != 1 { dst.scaleTimeRange(CMTimeRange(start: at, duration: srcRange.duration), toDuration: CMTime(seconds: end - start, preferredTimescale: 600)) }
            let p = AVMutableAudioMixInputParameters(track: dst)
            var t = start // volume curve sampled every 0.1 s as linear ramps
            while t < end {
                let next = min(t + 0.1, end)
                p.setVolumeRamp(fromStartVolume: Float(min(max(l.v(.volume, t), 0), 1)), toEndVolume: Float(min(max(l.v(.volume, next), 0), 1)),
                                timeRange: CMTimeRange(start: CMTime(seconds: t, preferredTimescale: 600), end: CMTime(seconds: next, preferredTimescale: 600)))
                t = next
            }
            params.append(p)
        }
        guard !params.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = params
        let reader = try AVAssetReader(asset: comp)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: doc.duration, preferredTimescale: 600))
        let out = AVAssetReaderAudioMixOutput(audioTracks: comp.tracks(withMediaType: .audio),
                                              audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2,
                                                              AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsNonInterleaved: false])
        out.audioMix = mix
        reader.add(out)
        return Mix(reader: reader, output: out)
    }

    /// Feeds the mixed audio into a writer input on a background queue; the task ends when it's all written.
    static func pump(_ m: Mix, into input: AVAssetWriterInput, writer: AVAssetWriter) -> AudioPump {
        AudioPump(mix: m, input: input, writer: writer)
    }
}

/// Writes the mixed audio alongside the video. It always finishes: at the end of the audio, when the writer
/// stops accepting data (disk full, failure) or when the export is cancelled — so nothing waits on it forever.
final class AudioPump: @unchecked Sendable {
    private let mix: AudioMix.Mix, input: AVAssetWriterInput, writer: AVAssetWriter
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?
    private var finished = false
    private(set) var task: Task<Void, Never>!

    init(mix: AudioMix.Mix, input: AVAssetWriterInput, writer: AVAssetWriter) {
        self.mix = mix; self.input = input; self.writer = writer
        task = Task.detached { [self] in await withCheckedContinuation { c in self.start(c) } }
    }

    private func start(_ c: CheckedContinuation<Void, Never>) {
        lock.lock()
        if finished { lock.unlock(); c.resume(); return } // cancelled before it began
        continuation = c
        lock.unlock()
        guard mix.reader.startReading() else { finish(); return }
        input.requestMediaDataWhenReady(on: DispatchQueue(label: "ponimotion.audio")) { [self] in
            while input.isReadyForMoreMediaData {
                guard writer.status == .writing, let sb = mix.output.copyNextSampleBuffer(), input.append(sb) else { finish(); return }
            }
        }
    }

    func cancel() { mix.reader.cancelReading(); finish() }

    private func finish() {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let c = continuation
        lock.unlock()
        if writer.status == .writing { input.markAsFinished() }
        c?.resume()
    }
}
