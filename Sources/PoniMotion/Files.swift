import SwiftUI
import UniformTypeIdentifiers
import MotionCore

extension UTType {
    static let ponimotion = UTType(exportedAs: "io.github.lshinkuro.ponimotion", conformingTo: .package) // a folder shown as one file
}

/// A project is a package folder: `project.json` + `media/` (video/audio copied in, never modified).
/// Older projects were a single JSON file; they still open, and saving turns them into a package.
func save(_ doc: Project, to url: URL, mediaFrom: URL? = nil) throws {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue { try fm.removeItem(at: url) } // old single file
    let media = mediaFolder(of: url)
    try fm.createDirectory(at: media, withIntermediateDirectories: true)
    try doc.encoded().write(to: url.appendingPathComponent("project.json"), options: .atomic)
    guard let mediaFrom, mediaFrom.standardizedFileURL != media.standardizedFileURL else { return }
    // every file, not just the ones in use: undo can bring back a layer deleted before saving
    for src in (try? fm.contentsOfDirectory(at: mediaFrom, includingPropertiesForKeys: nil)) ?? []
    where !fm.fileExists(atPath: media.appendingPathComponent(src.lastPathComponent).path) {
        try fm.copyItem(at: src, to: media.appendingPathComponent(src.lastPathComponent))
    }
}

func open(_ url: URL) throws -> Project {
    var isDir: ObjCBool = false
    FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
    return try Project(data: Data(contentsOf: isDir.boolValue ? url.appendingPathComponent("project.json") : url))
}

func mediaFolder(of project: URL) -> URL { project.appendingPathComponent("media", isDirectory: true) }

@MainActor enum FileActions {
    static func new(_ e: Editor) { goHome(e) }

    static func goHome(_ e: Editor) {
        guard confirmDiscard(e) else { return }
        Autosave.discard(e)
        e.load(Project(), url: nil)
        e.showingHome = true
    }

    static func newProject(_ e: Editor, aspect: Aspect) {
        var p = Project()
        p.aspect = aspect
        Autosave.discard(e)
        e.load(p, url: nil)
        e.showingHome = false
    }

    /// Opens a recent file, or a recovered autosave (which stays untitled and keeps autosaving to the same file).
    static func openRecent(_ e: Editor, _ url: URL, recovered: Bool) {
        do {
            let p = try PoniMotion.open(url)
            e.load(p, url: recovered ? nil : url)
            if recovered { e.markRecovered(from: url) } else { Recents.add(url) }
            e.showingHome = false
        } catch { NSAlert(error: error).runModal() }
    }

    /// Every 20 s while dirty: a saved project writes its own file, an untitled one goes to the autosave folder.
    static func autosave(_ e: Editor) {
        guard e.isDirty else { return }
        if let url = e.fileURL {
            if (try? PoniMotion.save(e.doc, to: url, mediaFrom: e.mediaRoot)) != nil { e.markSaved(url: url); Thumbs.write(e.doc, for: url.path) }
        } else {
            Autosave.write(e)
        }
    }

    /// Asks to save unsaved changes. false = the user cancelled, leave everything as it is.
    static func confirmDiscard(_ e: Editor) -> Bool {
        guard e.isDirty else { return true }
        let a = NSAlert()
        a.messageText = tr("Simpan perubahan?")
        a.informativeText = tr("Perubahan yang belum disimpan akan hilang.")
        a.addButton(withTitle: tr("Simpan"))
        a.addButton(withTitle: tr("Batal"))
        a.addButton(withTitle: tr("Jangan simpan"))
        switch a.runModal() {
        case .alertFirstButtonReturn: save(e); return !e.isDirty
        case .alertSecondButtonReturn: return false
        default: Autosave.discard(e); return true
        }
    }

    static func open(_ e: Editor) {
        guard confirmDiscard(e) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.ponimotion, .json] // .json: very old single-file projects
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { e.load(try PoniMotion.open(url), url: url); Recents.add(url); e.showingHome = false } catch {
            NSAlert(error: CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path, NSUnderlyingErrorKey: error])).runModal()
        }
    }

    static func save(_ e: Editor, as: Bool = false) {
        var url = e.fileURL
        if url == nil || `as` {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.ponimotion]
            panel.nameFieldStringValue = e.fileURL?.lastPathComponent ?? tr("Tanpa judul") + ".ponimotion"
            guard panel.runModal() == .OK else { return }
            url = panel.url
        }
        guard let url else { return }
        do {
            try PoniMotion.save(e.doc, to: url, mediaFrom: e.mediaRoot); e.markSaved(url: url)
            Recents.add(url); Thumbs.write(e.doc, for: url.path); Autosave.discard(e)
        } catch { NSAlert(error: error).runModal() }
    }
}

/// Toolbar button: asks where to save, then renders with a progress sheet that can be cancelled.
struct ExportButton: View {
    let editor: Editor
    @State private var progress: Double?
    @State private var job: Task<Void, Never>?
    @State private var failure: String?
    @State private var choosing = false
    @AppStorage("export.format") private var format = ExportFormat.mp4.rawValue
    @AppStorage("export.scale") private var scale = 1.0
    @AppStorage("export.transparent") private var transparent = false
    @State private var onlyWork = true

    var body: some View {
        Button { editor.playing = false; choosing = true } label: {
            Label(tr("Export"), systemImage: "square.and.arrow.up")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.onAccent)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Palette.accentFill, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.sheen, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("e")
        .sheet(isPresented: $choosing) { options }
        .sheet(isPresented: Binding(get: { progress != nil }, set: { if !$0 { progress = nil } })) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Mengekspor…").font(.headline)
                ProgressView(value: progress ?? 0).tint(Palette.accent)
                HStack {
                    Text("\(Int((progress ?? 0) * 100))%").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Batal") { job?.cancel() }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 360)
        }
        .alert(tr("Export gagal"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") {}
        } message: { Text(failure ?? "") }
    }

    private var fmt: ExportFormat { ExportFormat(rawValue: format) ?? .mp4 }

    private var options: some View {
        let d = editor.doc
        return VStack(alignment: .leading, spacing: 16) {
            Text("Export").font(.system(size: 20, weight: .semibold, design: .serif))
            Picker(tr("Format"), selection: $format) { ForEach(ExportFormat.allCases, id: \.self) { Text($0.label).tag($0.rawValue) } }
            if fmt != .m4a {
                Picker(tr("Resolusi"), selection: $scale) {
                    ForEach([0.5, 1, 2], id: \.self) { k in Text("\(Int(d.width * k))×\(Int(d.height * k))").tag(k) }
                }
                .pickerStyle(.segmented)
            }
            if fmt.supportsAlpha {
                Toggle(tr("Latar transparan"), isOn: $transparent).toggleStyle(.switch).tint(Palette.accent)
            }
            if let w = d.workArea, fmt != .frame {
                Toggle(String(format: tr("Hanya area kerja (%@ – %@)"), timecode(w.lowerBound, fps: d.fps), timecode(w.upperBound, fps: d.fps)), isOn: $onlyWork)
                    .toggleStyle(.switch).tint(Palette.accent)
            }
            Text(fmt == .frame ? String(format: tr("Frame di %@"), timecode(editor.time, fps: d.fps))
                 : String(format: tr("%.1f detik · %d fps"), d.duration, Int(d.fps)))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Batal")) { choosing = false }.keyboardShortcut(.cancelAction)
                Button(tr("Export…")) { choosing = false; DispatchQueue.main.async(execute: start) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private func start() {
        let panel = NSSavePanel()
        let base = editor.fileURL?.deletingPathExtension().lastPathComponent ?? tr("Tanpa judul")
        if let t = fmt.contentType { panel.allowedContentTypes = [t]; panel.nameFieldStringValue = base + "." + fmt.ext }
        else { panel.nameFieldStringValue = base + " frames" } // PNG sequence: a new folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let doc = onlyWork && fmt != .frame ? editor.doc.trimmedToWorkArea() : editor.doc, root = editor.mediaRoot
        let opts = ExportOptions(format: fmt, scale: fmt == .m4a ? 1 : scale, transparent: transparent, frameTime: editor.time)
        progress = 0
        job = Task {
            do { try await exportProject(doc, to: url, options: opts, mediaRoot: root) { progress = $0 } } catch is CancellationError {} catch {
                failure = error.localizedDescription
            }
            progress = nil
        }
    }
}
