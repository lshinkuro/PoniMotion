import SwiftUI
import AVFoundation

/// Records the microphone and drops the take on the timeline at the playhead, as an audio layer.
struct VoiceRecorder: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var recorder: AVAudioRecorder?
    @State private var elapsed = 0.0
    @State private var level = 0.0
    @State private var message: String?
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("ponimotion-rekaman-\(UUID()).m4a")

    var body: some View {
        VStack(spacing: 16) {
            Text("Rekam suara").font(.system(size: 18, weight: .semibold, design: .serif))
            Text(String(format: "%d:%04.1f", Int(elapsed) / 60, elapsed.truncatingRemainder(dividingBy: 60)))
                .font(.system(size: 34, weight: .medium, design: .monospaced))
            ProgressView(value: level).tint(Palette.accent).frame(width: 220)
            Button { recorder == nil ? start() : stop() } label: {
                Image(systemName: recorder == nil ? "record.circle" : "stop.circle.fill")
                    .font(.system(size: 54)).foregroundStyle(.red)
            }
            .buttonStyle(.plain).keyboardShortcut(.space, modifiers: [])
            Text(message ?? tr("Spasi untuk mulai/berhenti. Rekaman masuk di posisi playhead."))
                .font(.system(size: 11)).foregroundStyle(message == nil ? .secondary : Color.red).multilineTextAlignment(.center)
            Button(tr("Batal")) { recorder?.stop(); recorder = nil; dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(width: 320)
        .onReceive(tick) { _ in
            guard let r = recorder else { return }
            r.updateMeters()
            elapsed = r.currentTime
            level = Double(max(0, min(1, (r.averagePower(forChannel: 0) + 50) / 50))) // −50…0 dB
        }
        .onDisappear { recorder?.stop(); try? FileManager.default.removeItem(at: file) }
    }

    private func start() {
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async {
                guard ok else { message = tr("Izin mikrofon ditolak. Aktifkan di System Settings > Privacy & Security > Microphone."); return }
                let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1,
                                               AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]
                guard let r = try? AVAudioRecorder(url: file, settings: settings), r.record() else { message = tr("Mikrofon tidak bisa dipakai."); return }
                r.isMeteringEnabled = true
                recorder = r; message = nil
            }
        }
    }

    private func stop() {
        recorder?.stop(); recorder = nil
        let at = editor.time
        Task {
            do {
                let info = try await MediaStore.importMedia(file, into: editor.mediaRoot)
                editor.addMedia(info, name: tr("Rekaman"), at: at)
                dismiss()
            } catch { message = tr("Rekaman gagal disimpan.") }
        }
    }
}
