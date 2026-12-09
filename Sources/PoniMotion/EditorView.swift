import SwiftUI
import MotionCore

struct EditorView: View {
    @Bindable var editor: Editor
    @AppStorage(LayoutKey.layers) private var showLayers = true
    @AppStorage(LayoutKey.inspector) private var showInspector = true
    @AppStorage(LayoutKey.timeline) private var showTimeline = true
    @AppStorage(LayoutKey.inspectorLeft) private var inspectorLeft = false
    @AppStorage(LayoutKey.preset) private var preset = LayoutPreset.standard.rawValue

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            VSplitView {
                // Separate splits per side: an `if` pane in first position stopped receiving updates.
                if inspectorLeft {
                    HSplitView {
                        if showInspector { inspector }
                        if showLayers { layerList }
                        canvas
                    }
                } else {
                    HSplitView {
                        if showLayers { layerList }
                        canvas
                        if showInspector { inspector }
                    }
                }
                if showTimeline {
                    BottomPanel(editor: editor).luxPanel().padding(6)
                        .frame(minHeight: 150, idealHeight: (LayoutPreset(rawValue: preset) ?? .standard).timelineHeight, maxHeight: 700)
                }
            }
            .id(preset) // a preset rebuilds the splits with its sizes; dragging stays free afterwards
            .padding([.horizontal, .bottom], 6)
        }
        .background(LuxBackdrop())
        .dropDestination(for: URL.self) { urls, _ in importFiles(urls.filter(\.isFileURL), into: editor); return true }
        .task(id: editor.playing) { await play() }
        .onAppear { KeyMonitor.install(editor) }
        .task { // autosave loop
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                FileActions.autosave(editor)
            }
        }
        .navigationTitle(editor.fileURL?.deletingPathExtension().lastPathComponent ?? "PoniMotion")
    }

    private var layerList: some View { LayerListView(editor: editor).luxPanel().padding(6).frame(minWidth: 190, idealWidth: 240, maxWidth: 430) }
    private var canvas: some View {
        CanvasView(editor: editor).background(HeroBackground()).luxPanel(radius: 18).padding(6).frame(minWidth: 360, minHeight: 240)
    }

    private var inspector: some View { InspectorView(editor: editor).luxPanel().padding(6).frame(minWidth: 270, idealWidth: 330, maxWidth: 490) }

    @State private var showAI = false

    private var toolbar: some View {
        ZStack {
            HStack(spacing: 12) {
                Button { FileActions.goHome(editor) } label: { Image(systemName: "house.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).tip("Beranda").keyboardShortcut("h", modifiers: [.command, .shift])
                Text("PoniMotion").font(.custom("AvenirNext-Bold", size: 15)).tracking(1).foregroundStyle(Palette.accentFill)
                Live { // reading the project here would redraw the whole editor on every edit
                    Picker("", selection: Binding(get: { editor.doc.aspect }, set: { a in editor.edit { $0.aspect = a } })) {
                        ForEach(Aspect.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .frame(width: 84).tip("Rasio")
                    Picker("", selection: Binding(get: { editor.doc.fps }, set: { f in editor.edit { $0.setFPS(f) } })) {
                        ForEach([24.0, 30, 60], id: \.self) { Text("\(Int($0)) fps").tag($0) }
                    }
                    .frame(width: 84).tip("Frame per detik")
                }
                Spacer()
                Button { pickMedia(into: editor) } label: { Label(tr("Media"), systemImage: "film.stack") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).tip("Tambah video, gambar, atau audio (atau seret file ke sini)")
                Button { pickMedia(into: editor, musicOnly: true) } label: { Label(tr("Musik"), systemImage: "music.note") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).tip("Tambah musik latar")
                Button { showAI = true } label: {
                    Label(tr("AI"), systemImage: "sparkles").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.7), lineWidth: 1))
                        .foregroundStyle(Palette.ink)
                }
                .buttonStyle(.plain).tip("Buat animasi dengan AI").keyboardShortcut("k")
                PanelToggles()
                ExportButton(editor: editor)
            }
            // transport, centred
            HStack(spacing: 10) {
                Button { editor.time = editor.doc.playRange.lowerBound } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).tip("Ke awal")
                Button { editor.step(frames: -1) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
                Button { editor.playing.toggle() } label: {
                    Image(systemName: editor.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.onAccent)
                        .frame(width: 34, height: 26)
                        .background(Palette.accentFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.sheen, lineWidth: 1))
                }
                .buttonStyle(.plain).tip(editor.playing ? "Jeda" : "Putar")
                Button { editor.step(frames: 1) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(.plain).foregroundStyle(.secondary)
                Live { Text(timecode(editor.time, fps: editor.doc.fps)) }.font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.8)).frame(width: 74)
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .sheet(isPresented: $showAI) { AIPanel(editor: editor) }
        .sheet(isPresented: $editor.showingWebImages) { WebImagePicker(editor: editor) }
        .sheet(isPresented: $editor.showingIcons) { IconPicker(editor: editor) }
        .sheet(isPresented: $editor.showingStickers) { StickerPicker(editor: editor) }
        .sheet(isPresented: $editor.showingRecorder) { VoiceRecorder(editor: editor) }
    }

    /// Advances real time while playing, looping over the work area (or the whole project).
    private func play() async {
        guard editor.playing else { return }
        var last = Date.now
        while editor.playing, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = Date.now
            editor.time += now.timeIntervalSince(last)
            last = now
            let range = editor.doc.playRange
            if editor.time >= range.upperBound || editor.time < range.lowerBound { editor.time = range.lowerBound; AudioPreview.stop() }
            AudioPreview.tick(editor.doc, time: editor.time, root: editor.mediaRoot)
        }
        AudioPreview.stop()
        editor.time = editor.doc.snap(editor.time)
    }
}

extension Aspect {
    var label: String { ["16:9", "9:16", "1:1", "4:5"][Aspect.allCases.firstIndex(of: self)!] }
}

/// `mm:ss.ff` (ff = frame within the second).
func timecode(_ t: Double, fps: Double) -> String {
    let f = Int((t * fps).rounded()), s = f / Int(fps)
    return String(format: "%02d:%02d.%02d", s / 60, s % 60, f % Int(fps))
}

// Panels filled in by later tasks.
