import SwiftUI
import UniformTypeIdentifiers
import MotionCore

struct LayerListView: View {
    @Bindable var editor: Editor
    @State private var renaming: UUID?
    @State private var draftName = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(tr("Layer")).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Menu { AddLayerButtons(editor: editor) } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).fixedSize().tip("Tambah layer")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if editor.doc.layers.isEmpty {
                Text("Belum ada layer. Tekan + untuk menambah.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
                Spacer()
            } else {
                let rows = editor.doc.displayOrder
                List(selection: selectionBinding) {
                    ForEach(rows, id: \.layer.id) { r in
                        Same(layer: r.layer, state: [editor.selection == r.layer.id, renaming == r.layer.id, r.depth], content: row(r.layer, depth: r.depth))
                            .equatable().tag(r.layer.id)
                            .draggable(r.layer.id.uuidString) // drop on another layer = take its place in the stack
                            .dropDestination(for: String.self) { items, _ in
                                guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
                                editor.reorder(id, to: r.layer.id)
                                return true
                            }
                    }
                }
                .listStyle(.sidebar)
            }
        }
    }

    /// ⌘-click adds to the selection; the last clicked layer is the one the inspector shows.
    private var selectionBinding: Binding<Set<UUID>> {
        Binding(get: { editor.selectedIDs }, set: { new in
            let added = new.subtracting(editor.selectedIDs)
            let primary = added.first ?? (editor.selection.flatMap { new.contains($0) ? $0 : nil }) ?? new.first
            editor.keepExtras = true
            editor.selection = primary
            editor.keepExtras = false
            editor.extraSelection = new.subtracting(primary.map { [$0] } ?? [])
        })
    }

    private func toggle(_ l: Layer, _ kp: WritableKeyPath<Layer, Bool>) {
        editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i][keyPath: kp].toggle() } }
    }

    private func row(_ l: Layer, depth: Int) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(l.label > 0 ? labelColors[l.label] : .clear).frame(width: 3, height: 18)
            IconBadge(icon: l.kind.icon, tint: editor.selection == l.id ? Palette.accent : nil)
            if l.mask { Image(systemName: "arrow.turn.left.down").font(.system(size: 10)).foregroundStyle(Palette.ink).tip("Klip ke layer di bawahnya") }
            if l.parent != nil { Image(systemName: "link").font(.system(size: 10)).foregroundStyle(.secondary).tip("Punya parent") }
            if renaming == l.id {
                TextField("", text: $draftName).textFieldStyle(.plain)
                    .onSubmit { commitRename(l) }
                    .onExitCommand { renaming = nil }
            } else {
                Text(l.name).lineLimit(1).opacity(l.hidden ? 0.4 : 1)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { draftName = l.name; renaming = l.id }) // must not block dragging
            }
            Spacer(minLength: 4)
            icon(l.solo ? "s.circle.fill" : "s.circle", on: l.solo, "Solo") { toggle(l, \.solo) }
            icon(l.locked ? "lock.fill" : "lock.open", on: l.locked, l.locked ? "Buka kunci" : "Kunci") { toggle(l, \.locked) }
            icon(l.hidden ? "eye.slash" : "eye", on: false, l.hidden ? "Tampilkan" : "Sembunyikan") { toggle(l, \.hidden) }
        }
        .padding(.leading, Double(depth) * 16)
        .contextMenu { menu(l) }
    }

    private func icon(_ name: String, on: Bool, _ tip: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 11)).foregroundStyle(on ? Palette.ink : .secondary) }
            .buttonStyle(.plain).tip(tip)
    }

    @ViewBuilder private func menu(_ l: Layer) -> some View {
        Button(tr("Ganti nama")) { draftName = l.name; renaming = l.id }
        Button(tr("Duplikat")) { editor.selection = l.id; editor.duplicateSelected() }
        Divider()
        Button(tr("Kelompokkan")) { if !editor.selectedIDs.contains(l.id) { editor.selection = l.id }; editor.groupSelected() }
        if l.kind == .group { Button(tr("Pisahkan grup")) { editor.selection = l.id; editor.ungroupSelected() } }
        if l.pathPoints() != nil { Button(tr("Ubah ke path")) { editor.selection = l.id; editor.convertSelectedToPath() } }
        Divider()
        Menu(tr("Label")) {
            ForEach(0..<labelColors.count, id: \.self) { c in
                Button { editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i].label = c } } } label: {
                    Label(c == 0 ? tr("Tanpa label") : labelNames[c], systemImage: c == l.label ? "checkmark.circle.fill" : "circle.fill")
                }
            }
        }
        if l.kind == .video { Button(tr("Bekukan frame")) { editor.selection = l.id; editor.freezeFrame() } }
        Divider()
        Button(tr("Hapus & rapatkan")) { editor.selection = l.id; editor.rippleDeleteSelected() }
        Button(tr("Hapus"), role: .destructive) { editor.selection = l.id; editor.deleteSelected() }
    }

    private func commitRename(_ l: Layer) {
        let name = draftName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { editor.edit { d in if let i = d.layers.firstIndex(where: { $0.id == l.id }) { d.layers[i].name = name } } }
        renaming = nil
    }
}

private let labelNames = ["", tr("Merah"), tr("Oranye"), tr("Kuning"), tr("Hijau"), tr("Biru"), tr("Ungu"), tr("Pink")]

/// Shared by the + menu and the Layer menu.
struct AddLayerButtons: View {
    let editor: Editor

    var body: some View {
        Button("Persegi") { editor.add(.rectangle) }.keyboardShortcut("1")
        Button("Lingkaran") { editor.add(.ellipse) }.keyboardShortcut("2")
        Button("Teks") { editor.add(.text) }.keyboardShortcut("3")
        Button("Bintang") { editor.add(.star) }.keyboardShortcut("4")
        Button("Poligon") { editor.add(.polygon) }.keyboardShortcut("5")
        Button("Segitiga") { editor.add(.triangle) }.keyboardShortcut("6")
        Button("Garis") { editor.add(.line) }.keyboardShortcut("7")
        Button("Pena (path bezier)") { editor.penMode = true }.keyboardShortcut("p", modifiers: [.command, .shift])
        Button("Gambar / Video / Audio…") { pickMedia(into: editor) }.keyboardShortcut("i")
        Button("Gambar dari internet…") { editor.showingWebImages = true }.keyboardShortcut("i", modifiers: [.command, .shift])
        Button("Ikon…") { editor.showingIcons = true }.keyboardShortcut("k", modifiers: [.command, .shift])
        Button("Objek 3D (three.js)") { editor.add(.three) }.keyboardShortcut("8")
        Button("Animasi kode (HTML/CSS)") { editor.add(.html) }.keyboardShortcut("9")
        Button("Stiker karakter & benda…") { editor.showingStickers = true }.keyboardShortcut("j", modifiers: [.command, .shift])
        Button("Rekam suara…") { editor.showingRecorder = true }.keyboardShortcut("r", modifiers: [.command, .shift])
    }
}

extension LayerKind {
    var icon: String {
        switch self {
        case .rectangle: "square.fill"
        case .ellipse: "circle.fill"
        case .text: "textformat"
        case .image: "photo"
        case .star: "star.fill"
        case .polygon: "hexagon.fill"
        case .triangle: "triangle.fill"
        case .line: "line.diagonal"
        case .group: "folder.fill"
        case .path: "scribble.variable"
        case .video: "film"
        case .audio: "waveform"
        case .three: "cube.fill"
        case .html: "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct ImportError: LocalizedError {
    let url: URL
    var errorDescription: String? { String(format: tr("Tidak bisa membaca gambar %@."), url.lastPathComponent) }
}

/// PNG data for an image file, shrunk so its longest side is at most `maxSide` (keeps the canvas and project file light).
func importImage(_ url: URL, maxSide: CGFloat = 2048) throws -> Data {
    guard let data = try? Data(contentsOf: url), let png = imagePNG(data, maxSide: maxSide) else { throw ImportError(url: url) }
    return png
}

/// Any image bytes (PNG, JPEG, HEIC, WebP…) → PNG, at most `maxSide` on the long side; nil if it isn't an image.
func imagePNG(_ data: Data, maxSide: CGFloat = 2048) -> Data? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
          let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
          let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceCreateThumbnailWithTransform: true,
              kCGImageSourceThumbnailMaxPixelSize: min(maxSide, max(w, h)),
          ] as CFDictionary)
    else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}

@MainActor func pickImage(into editor: Editor) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.png, .jpeg, .heic]
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { editor.add(.image, imageData: try importImage(url)) } catch { NSAlert(error: error).runModal() }
}
