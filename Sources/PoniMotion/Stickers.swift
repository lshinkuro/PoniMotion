import SwiftUI
import MotionCore

/// People, animals, buildings, food and other objects from Microsoft's Fluent Emoji (MIT licence), in four looks of the
/// same drawing. Fetched from the jsDelivr CDN on first use and cached in Application Support.
enum Stickers {
    enum Style: String, CaseIterable {
        case clay, cartoon, flat, line

        var label: String {
            switch self {
            case .clay: "3D Clay"
            case .cartoon: "Kartun"
            case .flat: "Datar"
            case .line: "Garis"
            }
        }
        fileprivate var folder: String { ["3D", "Color", "Flat", "High Contrast"][Self.allCases.firstIndex(of: self)!] }
        fileprivate var suffix: String { ["3d", "color", "flat", "high_contrast"][Self.allCases.firstIndex(of: self)!] }
        fileprivate var ext: String { self == .clay ? "png" : "svg" }
    }

    struct Item: Hashable {
        let name: String, base: String, toned: Bool
    }

    static let items: [Item] = catalog.split(separator: "\n").map { line in
        let parts = line.trimmingCharacters(in: .whitespaces).split(separator: "|").map(String.init)
        let toned = parts[0].hasSuffix("*"), name = toned ? String(parts[0].dropLast()) : parts[0]
        return Item(name: name, base: parts.count > 1 ? parts[1] : name.lowercased().replacingOccurrences(of: " ", with: "_"), toned: toned)
    }

    /// Exact name (any case), else the shortest name holding every word of the query.
    static func find(_ query: String) -> Item? {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if let exact = items.first(where: { $0.name.lowercased() == q }) { return exact }
        return search(q).min { $0.name.count < $1.name.count }
    }

    static func search(_ query: String) -> [Item] {
        let words = query.lowercased().split(separator: " ")
        return words.isEmpty ? items : items.filter { i in words.allSatisfy { i.name.lowercased().contains($0) } }
    }

    static func url(_ i: Item, _ s: Style) -> URL {
        let dir = i.name + (i.toned ? "/Default" : "") + "/" + s.folder
        let file = i.base + "_" + s.suffix + (i.toned ? "_default" : "") + "." + s.ext
        let path = ("assets/" + dir + "/" + file).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
        return URL(string: "https://cdn.jsdelivr.net/gh/microsoft/fluentui-emoji@main/" + path)!
    }

    private static let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PoniMotion/Stickers", isDirectory: true)

    /// The sticker as a 512 px PNG (vector looks are rasterised at that size).
    @MainActor static func png(_ i: Item, _ s: Style) async throws -> Data {
        let file = cache.appendingPathComponent(s.rawValue + "/" + i.base + ".png")
        if let d = try? Data(contentsOf: file) { return d }
        let (data, resp) = try await URLSession.shared.data(from: url(i, s))
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let img = NSImage(data: data),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { throw URLError(.cannotDecodeContentData) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { throw URLError(.cannotDecodeContentData) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: file)
        return png
    }
}

/// Searchable sticker library; a click downloads the sticker in the chosen look and adds it as an image layer.
struct StickerPicker: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var style = Stickers.Style.clay
    @State private var loading: Stickers.Item?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Stiker").font(.system(size: 18, weight: .semibold, design: .serif))
                Spacer()
                Button(tr("Tutup")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                TextField(tr("Cari (bahasa Inggris, mis. doctor, house, rocket)"), text: $query).textFieldStyle(.roundedBorder)
                Picker("", selection: $style) { ForEach(Stickers.Style.allCases, id: \.self) { Text(tr($0.label)).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 260)
            }
            if failed { Text("Gagal mengunduh stiker. Periksa koneksi internet.").font(.system(size: 11)).foregroundStyle(.red) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                    ForEach(Stickers.search(query), id: \.self) { i in
                        Button { add(i) } label: {
                            // thumbnails always show the clay look: it's a PNG AsyncImage can decode
                            AsyncImage(url: Stickers.url(i, .clay)) { $0.resizable().scaledToFit() } placeholder: { ProgressView().controlSize(.small) }
                                .padding(6).frame(width: 64, height: 64)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .opacity(loading == i ? 0.4 : 1)
                        }
                        .buttonStyle(.plain).help(i.name).disabled(loading != nil)
                    }
                }
            }
            Text("Stiker dari Fluent Emoji oleh Microsoft (lisensi MIT).").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 620, height: 560)
    }

    private func add(_ i: Stickers.Item) {
        loading = i; failed = false
        Task {
            if let d = try? await Stickers.png(i, style) { editor.addSticker(d, name: i.name); dismiss() } else { failed = true }
            loading = nil
        }
    }
}
