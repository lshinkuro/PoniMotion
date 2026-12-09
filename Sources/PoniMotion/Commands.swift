import SwiftUI
import MotionCore

struct EditorCommands: Commands {
    let editor: Editor

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Project baru") { FileActions.new(editor) }.keyboardShortcut("n")
            Button("Buka…") { FileActions.open(editor) }.keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Simpan") { FileActions.save(editor) }.keyboardShortcut("s")
            Button("Simpan sebagai…") { FileActions.save(editor, as: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Urungkan") { editor.undo() }.keyboardShortcut("z").disabled(!editor.canUndo)
            Button("Ulangi") { editor.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!editor.canRedo)
        }
        CommandGroup(replacing: .pasteboard) { EditMenuItems(editor: editor) }
        CommandMenu("Layer") {
            AddLayerButtons(editor: editor)
            Divider()
            Button("Naikkan") { editor.moveSelected(by: 1) }.keyboardShortcut("]").disabled(editor.selection == nil)
            Button("Turunkan") { editor.moveSelected(by: -1) }.keyboardShortcut("[").disabled(editor.selection == nil)
            Button("Ke paling depan") { editor.moveSelected(by: 10_000) }.keyboardShortcut("]", modifiers: [.command, .shift]).disabled(editor.selection == nil)
            Button("Ke paling belakang") { editor.moveSelected(by: -10_000) }.keyboardShortcut("[", modifiers: [.command, .shift]).disabled(editor.selection == nil)
            Divider()
            Button("Duplikat") { editor.duplicateSelected() }.keyboardShortcut("d").disabled(editor.selection == nil)
            Button("Kelompokkan") { editor.groupSelected() }.keyboardShortcut("g").disabled(editor.selection == nil)
            Button("Pisahkan grup") { editor.ungroupSelected() }.keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(editor.selectedIndex.map { editor.doc.layers[$0].kind != .group } ?? true)
            Button("Ubah ke path") { editor.convertSelectedToPath() }
                .disabled(editor.selectedIndex.map { editor.doc.layers[$0].pathPoints() == nil } ?? true)
            Button("Bekukan frame") { editor.freezeFrame() }
                .disabled(editor.selectedIndex.map { editor.doc.layers[$0].kind != .video } ?? true)
            Button("Hapus & rapatkan") { editor.rippleDeleteSelected() }.keyboardShortcut(.delete, modifiers: [.command, .shift])
                .disabled(editor.selection == nil)
            Button("Potong di playhead") { editor.splitSelected() }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(editor.selection == nil)
            Divider()
            // ⌥⌘C/V: plain ⌘C/V must keep working in text fields
            Button("Salin keyframe") { editor.copyKeys() }.keyboardShortcut("c", modifiers: [.command, .option]).disabled(editor.selection == nil)
            Button("Tempel keyframe") { editor.pasteKeys() }.keyboardShortcut("v", modifiers: [.command, .option]).disabled(editor.keyClipboard.isEmpty)
            Divider()
            // ⌘⌫, not plain ⌫: a bare menu shortcut would swallow backspace in text fields.
            Button("Hapus") { editor.deleteSelected() }.keyboardShortcut(.delete).disabled(editor.selection == nil)
        }
        CommandMenu("Efek") {
            ForEach(EffectCategory.allCases, id: \.self) { c in
                Menu(tr(c.label)) {
                    ForEach(EffectKind.allCases.filter { $0.category == c }, id: \.self) { k in
                        Button(tr(k.label)) { editor.addEffect(k) }.help(tr(k.blurb))
                    }
                }
            }
            Divider()
            Menu(tr("Filter cepat")) { ForEach(FilterPreset.allCases, id: \.self) { f in Button(tr(f.label)) { editor.applyFilter(f) } } }
        }
    }
}

/// Figma-style edit items, shared by the Edit menu and the canvas right-click menu.
/// `prepare` runs before each layer action (the canvas uses it to pick the layer under the pointer).
struct EditMenuItems: View {
    let editor: Editor
    var prepare: () -> Void = {}

    var body: some View {
        // ⌘C/X/V/A stay enabled even with nothing selected: in a text field they must still copy and paste text
        Button("Potong") { textOr(#selector(NSText.cut(_:))) { prepare(); editor.cutSelected() } }.keyboardShortcut("x")
        Button("Salin") { textOr(#selector(NSText.copy(_:))) { prepare(); editor.copySelected() } }.keyboardShortcut("c")
        Button("Tempel") { textOr(#selector(NSText.paste(_:))) { prepare(); editor.paste() } }.keyboardShortcut("v")
        Divider()
        Button("Pilih semua") { textOr(#selector(NSText.selectAll(_:))) { editor.selectAll() } }.keyboardShortcut("a")
        Button("Balik pilihan") { editor.selectAll(inverse: true) }.keyboardShortcut("a", modifiers: [.command, .shift])
        Divider()
        Button("Salin properti") { prepare(); editor.copyStyle() }.disabled(editor.selection == nil)
        Button("Tempel properti") { prepare(); editor.pasteStyle() }.disabled(!editor.hasStyle)
        Divider()
        Button("Balik horizontal (⇧H)") { prepare(); editor.setOnSelected(\.flipX) }.disabled(editor.selection == nil)
        Button("Balik vertikal (⇧V)") { prepare(); editor.setOnSelected(\.flipY) }.disabled(editor.selection == nil)
        Menu("Ratakan") {
            ForEach(Editor.Align.allCases, id: \.self) { a in
                Button { prepare(); editor.align(a) } label: { Label(tr(Self.alignNames[a]!.0), systemImage: Self.alignNames[a]!.1) }
            }
        }
        .disabled(editor.selection == nil)
        Button("Sembunyikan / tampilkan") { prepare(); editor.setOnSelected(\.hidden) }.disabled(editor.selection == nil)
        Button("Kunci / buka kunci") { prepare(); editor.setOnSelected(\.locked) }.keyboardShortcut("l", modifiers: [.command, .shift])
            .disabled(editor.selection == nil)
    }

    static let alignNames: [Editor.Align: (String, String)] = [
        .left: ("Rata kiri", "align.horizontal.left"), .centerX: ("Tengah horizontal", "align.horizontal.center"),
        .right: ("Rata kanan", "align.horizontal.right"), .top: ("Rata atas", "align.vertical.top"),
        .centerY: ("Tengah vertikal", "align.vertical.center"), .bottom: ("Rata bawah", "align.vertical.bottom"),
    ]

    /// A focused text field gets the standard action; otherwise the layer action runs.
    private func textOr(_ action: Selector, _ layers: () -> Void) {
        if NSApp.keyWindow?.firstResponder is NSText { NSApp.sendAction(action, to: nil, from: nil) } else { layers() }
    }
}

/// Right-click menu on the canvas, like Figma's: edit items plus order, group and delete.
struct CanvasMenu: View {
    let editor: Editor
    let prepare: () -> Void

    var body: some View {
        EditMenuItems(editor: editor, prepare: prepare)
        Divider()
        Button("Duplikat") { prepare(); editor.duplicateSelected() }
        Button("Kelompokkan") { prepare(); editor.groupSelected() }
        Button("Pisahkan grup") { prepare(); editor.ungroupSelected() }
        Divider()
        Button("Ke paling depan") { prepare(); editor.moveSelected(by: 10_000) }
        Button("Ke paling belakang") { prepare(); editor.moveSelected(by: -10_000) }
        Divider()
        Button("Hapus", role: .destructive) { prepare(); editor.deleteSelected() }
    }
}
