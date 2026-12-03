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
