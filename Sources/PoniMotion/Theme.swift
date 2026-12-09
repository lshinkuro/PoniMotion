import SwiftUI
import MotionCore

// Poni's shared building blocks (../baterai-safer/Sources/baterai-safer/UI.swift), trimmed to what PoniMotion uses.

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Two roles, kept apart so the interface stays calm:
/// - `accentFill` / `onAccent`: primary buttons and active tabs, a solid platinum (graphite in light mode), no gradients.
/// - `accent` / `ink`: one jewel tone (chosen in Tata Letak → Aksen) for what is selected or live: selection box, playhead, keys.
/// Views rebuild on change via `.id(accentID)` at the root.
enum Palette {
    static let accents: [(id: String, name: String, a: UInt32, b: UInt32)] = [
        ("jade", "Jade", 0x8FD4B9, 0x4E9F84), ("iris", "Iris", 0xAEB0F7, 0x6F72DE),
        ("garnet", "Garnet", 0xE89AAC, 0xB4506B), ("amber", "Amber", 0xE6C489, 0xAE8440),
    ]
    static var current: (id: String, name: String, a: UInt32, b: UInt32) {
        let id = UserDefaults.standard.string(forKey: "accent") ?? "jade"
        return accents.first { $0.id == id } ?? accents[0]
    }
    static var accent: Color { Color(hex: current.a) }
    static var accent2: Color { Color(hex: current.b) }
    private static var dark: Bool { NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    /// Accent for text and icons: the light stop on dark, a deepened second stop on light (pale tones are unreadable there).
    static var ink: Color {
        if dark { return accent }
        let b = current.b
        return Color(red: Double(b >> 16 & 0xFF) / 255 * 0.7, green: Double(b >> 8 & 0xFF) / 255 * 0.7, blue: Double(b & 0xFF) / 255 * 0.7)
    }
    /// Primary fill: platinum on dark, graphite on light. A gradient type so existing `.opacity` / `AnyShapeStyle` uses keep working.
    static var accentFill: LinearGradient {
        let c = dark ? Color(hex: 0xE8E6E1) : Color(hex: 0x232326)
        return LinearGradient(colors: [c, c], startPoint: .top, endPoint: .bottom)
    }
    static var onAccent: Color { dark ? Color(hex: 0x161618) : Color(hex: 0xF4F3F0) } // text and icons on `accentFill`
    static let sheen = LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom) // no gloss: flat fills read cleaner
    static let hairline = Color.primary.opacity(0.07)
}

/// Translates a string that arrives at runtime; literals in `Text` translate themselves.
func tr(_ s: String) -> String { NSLocalizedString(s, comment: "") }

extension View {
    /// Tooltip that is also the VoiceOver name; for buttons that show only an icon.
    func tip(_ text: String) -> some View { help(tr(text)).accessibilityLabel(tr(text)) }
}

/// The app's two animation curves; nil (instant) when Reduce Motion is on.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var snap: Animation? { reduced ? nil : .spring(response: 0.32, dampingFraction: 0.8) } // taps, open/close
    static var ease: Animation? { reduced ? nil : .easeInOut(duration: 0.2) }                    // fades, value changes
}

struct TabBar<T: Hashable>: View {
    @Binding var selection: T
    let items: [(value: T, title: String, icon: String)]
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.value) { item in
                let on = selection == item.value
                Button { withAnimation(Motion.snap) { selection = item.value } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.icon).font(.system(size: 10, weight: .semibold))
                        Text(tr(item.title)).font(.system(size: 12, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(on ? Palette.onAccent : Color.secondary)
                    .background {
                        if on { Capsule().fill(Palette.accentFill).overlay(Capsule().strokeBorder(Palette.sheen, lineWidth: 1)).matchedGeometryEffect(id: "sel", in: ns) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

/// Near-black panel with a faint accent glow (Poni's `Hero`, without padding so it can host the canvas).
struct HeroBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1A1A1D), Color(hex: 0x141416)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The window backdrop behind the floating panels.
struct LuxBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            scheme == .dark ? Color(hex: 0x111113) : Color(hex: 0xE9E9EC)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// A floating panel: frosted surface, hairline gradient rim catching light from the top, soft shadow.
    func luxPanel(radius: Double = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .background(.regularMaterial, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }
}

struct Card<Content: View>: View {
    let title: String?, icon: String?
    let content: Content

    init(title: String? = nil, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 6) {
                    if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
                    Text(tr(title)).font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.025), in: shape)
        .overlay(shape.strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

/// Neutral rounded-square symbol (rows, lists).
struct IconBadge: View {
    let icon: String
    var size: CGFloat = 24
    var tint: Color?

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(tint ?? .secondary)
            .frame(width: size, height: size)
            .background((tint ?? .primary).opacity(tint == nil ? 0.07 : 0.16), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

/// Redraws `content` only when `layer` or `state` changes (a timeline row, not on every edit of another layer).
/// `content` is built by the parent, so it reads nothing observable itself.
struct Same<Content: View>: View, Equatable {
    var layer: Layer? = nil
    let state: [AnyHashable]
    let content: Content
    var body: some View { content }
    static func == (a: Self, b: Self) -> Bool { a.layer == b.layer && a.state == b.state }
}

/// Runs `content` in its own body, so what it reads (the playhead time) re-renders only this view.
struct Live<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}
