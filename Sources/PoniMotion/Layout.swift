import SwiftUI

/// Panel arrangement, remembered between launches. Every divider can also be dragged.
enum LayoutPreset: String, CaseIterable {
    case standard, bigTimeline, focus

    var label: String { ["Standar", "Timeline Besar", "Fokus Canvas"][LayoutPreset.allCases.firstIndex(of: self)!] }
    var timelineHeight: Double { [230, 400, 170][LayoutPreset.allCases.firstIndex(of: self)!] }
}

enum LayoutKey {
    static let layers = "layout.layers", inspector = "layout.inspector", timeline = "layout.timeline"
    static let inspectorLeft = "layout.inspectorLeft", preset = "layout.preset"
}

/// Applies a preset: which panels show and how tall the timeline starts.
func applyLayout(_ p: LayoutPreset) {
    let d = UserDefaults.standard
    d.set(p != .focus, forKey: LayoutKey.layers)
    d.set(p != .focus, forKey: LayoutKey.inspector)
    d.set(true, forKey: LayoutKey.timeline)
    d.set(p.rawValue, forKey: LayoutKey.preset)
}

struct LayoutCommands: Commands {
    @AppStorage(LayoutKey.layers) private var layers = true
    @AppStorage(LayoutKey.inspector) private var inspector = true
    @AppStorage(LayoutKey.timeline) private var timeline = true
    @AppStorage(LayoutKey.inspectorLeft) private var inspectorLeft = false
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("accent") private var accent = "champagne"

    var body: some Commands {
        CommandMenu("Tata Letak") {
            Toggle("Panel Layer", isOn: $layers).keyboardShortcut("1", modifiers: [.command, .option])
            Toggle("Inspector", isOn: $inspector).keyboardShortcut("2", modifiers: [.command, .option])
            Toggle("Timeline", isOn: $timeline).keyboardShortcut("3", modifiers: [.command, .option])
            Toggle("Inspector di kiri", isOn: $inspectorLeft)
            Divider()
            ForEach(LayoutPreset.allCases, id: \.self) { p in Button(p.label) { applyLayout(p) } }
            Picker(tr("Aksen"), selection: $accent) {
                ForEach(Palette.accents, id: \.id) { Text($0.name).tag($0.id) }
            }
            Picker(tr("Tampilan"), selection: $appearance) {
                Text(tr("Ikuti sistem")).tag("system")
                Text(tr("Gelap")).tag("dark")
                Text(tr("Terang")).tag("light")
            }
            Divider()
            Button(tr("Perbesar")) { zoomCanvas(2) }.keyboardShortcut("=")
            Button(tr("Perkecil")) { zoomCanvas(0.5) }.keyboardShortcut("-")
            Button(tr("Pas di layar")) { UserDefaults.standard.set(0.0, forKey: CanvasKey.zoom) }.keyboardShortcut("0")
        }
    }
}

/// Small toggles for the toolbar (same settings as the menu).
struct PanelToggles: View {
    @AppStorage(LayoutKey.layers) private var layers = true
    @AppStorage(LayoutKey.inspector) private var inspector = true
    @AppStorage(LayoutKey.timeline) private var timeline = true

    var body: some View {
        HStack(spacing: 2) {
            toggle($layers, "sidebar.left", "Panel Layer")
            toggle($timeline, "rectangle.bottomthird.inset.filled", "Timeline")
            toggle($inspector, "sidebar.right", "Inspector")
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private func toggle(_ on: Binding<Bool>, _ icon: String, _ name: String) -> some View {
        Button { withAnimation(Motion.snap) { on.wrappedValue.toggle() } } label: {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 20)
                .foregroundStyle(on.wrappedValue ? Palette.ink : .secondary)
        }
        .buttonStyle(.plain)
        .tip(name)
    }
}

/// Steps canvas zoom from the current value (fit counts as 50%).
func zoomCanvas(_ factor: Double) {
    let d = UserDefaults.standard, z = d.double(forKey: CanvasKey.zoom)
    d.set(min(max((z > 0 ? z : 0.5) * factor, 0.1), 8), forKey: CanvasKey.zoom)
}
