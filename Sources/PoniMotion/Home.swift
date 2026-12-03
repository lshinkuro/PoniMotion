import SwiftUI
import CryptoKit
import MotionCore

private let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("PoniMotion")

// MARK: Recents

struct Recent: Codable, Equatable { var path: String; var date: Date }

enum Recents {
    private static let key = "recents"

    static func adding(_ url: URL, to list: [Recent]) -> [Recent] {
        Array(([Recent(path: url.path, date: .now)] + list.filter { $0.path != url.path }).prefix(24))
    }
    static func existing(_ list: [Recent]) -> [Recent] { list.filter { FileManager.default.fileExists(atPath: $0.path) } }

    static func load() -> [Recent] {
        (UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([Recent].self, from: $0) }) ?? []
    }
    static func add(_ url: URL) { store(adding(url, to: load())) }
    static func remove(_ path: String) { store(load().filter { $0.path != path }) }
    private static func store(_ l: [Recent]) { UserDefaults.standard.set(try? JSONEncoder().encode(l), forKey: key) }
}

// MARK: Thumbnails

@MainActor enum Thumbs {
    static func url(for path: String) -> URL {
        let h = SHA256.hash(data: Data(path.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        return supportDir.appendingPathComponent("Thumbs/\(h).png")
    }

    /// A small frame from a third of the way in (past most intro animations).
    static func write(_ doc: Project, for path: String) {
        let r = ImageRenderer(content: SceneView(doc: doc, time: doc.snap(min(1, doc.duration / 3))))
        r.scale = 360 / max(doc.width, doc.height)
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
        let u = url(for: path)
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: u)
    }
}

// MARK: Autosave

/// Untitled projects are autosaved to Application Support and offered again after a crash.
/// Projects with a file are autosaved to that file (FileActions.autosave).
@MainActor enum Autosave {
    static let defaultDir = supportDir.appendingPathComponent("Autosave")

    static func write(_ e: Editor, in dir: URL = defaultDir) {
        let url = e.autosaveURL ?? dir.appendingPathComponent("\(UUID().uuidString).ponimotion")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if (try? save(e.doc, to: url, mediaFrom: e.mediaRoot)) != nil { e.autosaveURL = url }
    }

    static func discard(_ e: Editor) {
        if let u = e.autosaveURL { try? FileManager.default.removeItem(at: u) }
        e.autosaveURL = nil
    }

    static func list(in dir: URL = defaultDir) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return files.filter { $0.pathExtension == "ponimotion" }.sorted { date($0) > date($1) }
    }
}

// MARK: Home screen

struct HomeView: View {
    let editor: Editor
    @State private var recents = Recents.existing(Recents.load())
    @State private var recovered = Autosave.list()

    var body: some View {
        ZStack {
            HeroBackground().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PoniMotion").font(.system(size: 34, weight: .bold)).foregroundStyle(Palette.accentFill)
                            Text("Animasi, efek, dan video dalam satu kanvas.").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { FileActions.open(editor) } label: { Label(tr("Buka…"), systemImage: "folder") }
                            .buttonStyle(.bordered)
                    }
                    section("Proyek baru") {
                        HStack(spacing: 14) {
                            ForEach(Aspect.allCases, id: \.self) { a in newCard(a) }
                        }
                    }
                    if !recovered.isEmpty {
                        section("Dipulihkan") { grid(recovered.map { ($0.path, $0.deletingPathExtension().lastPathComponent, nil as Date?) }, recovered: true) }
                    }
                    section("Terbaru") {
                        if recents.isEmpty {
                            Text("Belum ada proyek. Buat yang baru di atas.").foregroundStyle(.secondary)
                        } else {
                            grid(recents.map { ($0.path, URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent, $0.date) }, recovered: false)
                        }
                    }
                }
                .padding(32)
            }
        }
        .environment(\.colorScheme, .dark) // the home sits on Poni's near-black hero in every appearance
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr(title).uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.8).foregroundStyle(.secondary)
            c()
        }
    }

    private func newCard(_ a: Aspect) -> some View {
        let s = a.size, k = 70 / max(s.w, s.h)
        return Button { FileActions.newProject(editor, aspect: a) } label: {
            VStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Palette.accentFill, lineWidth: 2)
                    .frame(width: s.w * k, height: s.h * k)
                    .frame(height: 76)
                Text(a.label).font(.system(size: 13, weight: .semibold))
                Text(a.hint).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .frame(width: 130).padding(.vertical, 14)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func grid(_ items: [(path: String, name: String, date: Date?)], recovered: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], alignment: .leading, spacing: 16) {
            ForEach(items, id: \.path) { item in
                Button { FileActions.openRecent(editor, URL(fileURLWithPath: item.path), recovered: recovered) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            Color.black.opacity(0.35)
                            if let img = NSImage(contentsOf: Thumbs.url(for: item.path)) {
                                Image(nsImage: img).resizable().scaledToFit()
                            } else {
                                Image(systemName: "film").font(.system(size: 26)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        if let d = item.date {
                            Text(d, style: .relative).font(.system(size: 10)).foregroundStyle(.secondary)
                        } else {
                            Text("Belum disimpan").font(.system(size: 10)).foregroundStyle(Palette.ink)
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if recovered {
                        Button(tr("Buang"), role: .destructive) {
                            try? FileManager.default.removeItem(atPath: item.path); self.recovered = Autosave.list()
                        }
                    } else {
                        Button(tr("Tampilkan di Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
                        Button(tr("Hapus dari daftar")) { Recents.remove(item.path); recents = Recents.existing(Recents.load()) }
                    }
                }
            }
        }
    }
}

extension Aspect {
    var hint: String { [tr("YouTube"), tr("TikTok · Reels"), tr("Feed"), tr("Feed potret")][Aspect.allCases.firstIndex(of: self)!] }
}
