import SwiftUI
import MotionCore

// Poni's shared building blocks (../baterai-safer/Sources/baterai-safer/UI.swift), trimmed to what PoniMotion uses.

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The one brand colour (a two-stop accent chosen in Tata Letak → Aksen); everything else stays neutral.
/// Views rebuild on change via `.id(accentID)` at the root.
enum Palette {
    static let accents: [(id: String, name: String, a: UInt32, b: UInt32)] = [
        ("champagne", "Champagne", 0xEBCF94, 0xC2974F), ("aurora", "Aurora", 0x34D399, 0x38BDF8),
        ("rose", "Rose", 0xF9B4C8, 0xE0607E), ("sapphire", "Sapphire", 0x9DB8FF, 0x5B6CF0),
    ]
    static var current: (id: String, name: String, a: UInt32, b: UInt32) {
        let id = UserDefaults.standard.string(forKey: "accent") ?? "champagne"
        return accents.first { $0.id == id } ?? accents[0]
    }
    static var accent: Color { Color(hex: current.a) }
    static var accent2: Color { Color(hex: current.b) }
    /// Accent for text and icons: the light stop on dark, a deepened second stop on light (champagne on cream is unreadable).
    static var ink: Color {
        let dark = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if dark { return accent }
        let b = current.b
        return Color(red: Double(b >> 16 & 0xFF) / 255 * 0.6, green: Double(b >> 8 & 0xFF) / 255 * 0.6, blue: Double(b & 0xFF) / 255 * 0.6)
    }
    static var accentFill: LinearGradient { LinearGradient(colors: [accent, accent2], startPoint: .topLeading, endPoint: .bottomTrailing) }
    static let onAccent = Color.black.opacity(0.85) // text and icons on an accent fill
    /// Light catching the top edge of an accent fill; stroke it over `Palette.accentFill`.
    static let sheen = LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0)], startPoint: .top, endPoint: .center)
    static let hairline = Color.primary.opacity(0.08)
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
            LinearGradient(colors: [Color(hex: 0x1C1C21), Color(hex: 0x0B0B0E)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Palette.accent.opacity(0.16), .clear], center: .topTrailing, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Palette.accent2.opacity(0.08), .clear], center: .bottomLeading, startRadius: 0, endRadius: 480)
        }
    }
}

/// The window backdrop behind the floating panels.
struct LuxBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            (scheme == .dark ? LinearGradient(colors: [Color(hex: 0x101013), Color(hex: 0x070709)], startPoint: .top, endPoint: .bottom)
                             : LinearGradient(colors: [Color(hex: 0xF1EEE8), Color(hex: 0xE4E0D8)], startPoint: .top, endPoint: .bottom))
            RadialGradient(colors: [Palette.accent.opacity(scheme == .dark ? 0.10 : 0.18), .clear], center: .top, startRadius: 0, endRadius: 700)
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
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }
}

struct Card<Content: View>: View {
    let title: String?, icon: String?
    let content: Content

    init(title: String? = nil, icon: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.icon = icon; self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                HStack(spacing: 6) {
                    if let icon { Image(systemName: icon).font(.system(size: 10, weight: .semibold)) }
                    Text(tr(title).uppercased()).font(.system(size: 10, weight: .semibold)).tracking(0.8)
                }
                .foregroundStyle(.secondary)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: shape)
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
