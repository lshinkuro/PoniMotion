import SwiftUI
import MotionCore

/// Free images from Openverse (Creative Commons, no API key). Only licenses that allow commercial use and changes.
struct WebImage: Decodable, Identifiable, Hashable {
    let id: String
    let title: String?
    let url: URL
    let thumbnail: URL?
    let attribution: String?

    struct Page: Decodable { let results: [WebImage] }

    static func search(_ query: String, count: Int = 30) async throws -> [WebImage] {
        var c = URLComponents(string: "https://api.openverse.org/v1/images/")!
        c.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "page_size", value: "\(count)"),
                        URLQueryItem(name: "license_type", value: "commercial,modification"), URLQueryItem(name: "mature", value: "false")]
        let (data, resp) = try await URLSession.shared.data(from: c.url!)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw WebImageError.searchFailed }
        return try JSONDecoder().decode(Page.self, from: data).results
    }

    /// Downloads the full image (falls back to the thumbnail when the original host is gone) as PNG data.
    func download() async throws -> Data {
        for u in [url, thumbnail].compactMap({ $0 }) {
            if let d = try? await WebImage.fetch(u) { return d }
        }
        throw WebImageError.downloadFailed
    }

    /// Any image URL → PNG data, at most 2048 px on the long side.
    static func fetch(_ u: URL) async throws -> Data {
        var req = URLRequest(url: u, timeoutInterval: 30)
        req.setValue("PoniMotion", forHTTPHeaderField: "User-Agent") // some hosts reject requests without one
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard ((resp as? HTTPURLResponse)?.statusCode ?? 200) < 400, let png = imagePNG(data) else { throw WebImageError.downloadFailed }
        return png
    }
}

enum WebImageError: LocalizedError {
    case searchFailed, downloadFailed
    var errorDescription: String? {
        switch self {
        case .searchFailed: tr("Pencarian gambar gagal. Periksa koneksi internet.")
        case .downloadFailed: tr("Gambar tidak bisa diunduh.")
        }
    }
}

/// Search + paste-a-link sheet. Picking an image adds it as an image layer.
struct WebImagePicker: View {
    let editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var link = ""
    @State private var results: [WebImage] = []
    @State private var busy: String? // what is loading, shown next to the spinner
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "globe").foregroundStyle(Palette.accentFill)
                Text("Gambar dari internet").font(.system(size: 18, weight: .semibold, design: .serif))
                Spacer()
                if let busy { ProgressView().controlSize(.small); Text(busy).font(.callout).foregroundStyle(.secondary) }
            }
            TextField(tr("Cari gambar, mis. kopi, gunung, kota malam"), text: $query)
                .textFieldStyle(.roundedBorder).onSubmit(search)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(results) { r in
                        Button { add { try await r.download() } } label: {
                            AsyncImage(url: r.thumbnail ?? r.url) { img in img.resizable().scaledToFill() } placeholder: { Color.primary.opacity(0.06) }
                                .frame(height: 96).frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(r.attribution ?? r.title ?? "")
                    }
                }
            }
            .frame(height: 330)
            .overlay { if results.isEmpty && busy == nil { Text("Ketik kata kunci lalu tekan Return.").foregroundStyle(.secondary) } }
            HStack {
                TextField(tr("…atau tempel link gambar (https://…)"), text: $link).textFieldStyle(.roundedBorder).onSubmit(addLink)
                Button(tr("Tambah"), action: addLink).disabled(URL(string: link)?.scheme?.hasPrefix("http") != true)
            }
            if let error { Text(error).font(.callout).foregroundStyle(Color(hex: 0xF43F5E)) }
            HStack {
                Text("Dari Openverse — lisensi Creative Commons yang boleh dipakai komersial. Arahkan kursor ke gambar untuk kredit.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button(tr("Tutup")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 600)
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        busy = tr("Mencari…"); error = nil
        Task {
            do { results = try await WebImage.search(q) } catch { self.error = error.localizedDescription }
            if results.isEmpty && error == nil { error = tr("Tidak ada hasil.") }
            busy = nil
        }
    }

    private func addLink() {
        guard let u = URL(string: link.trimmingCharacters(in: .whitespaces)), u.scheme?.hasPrefix("http") == true else { return }
        add { try await WebImage.fetch(u) }
    }

    private func add(_ load: @escaping () async throws -> Data) {
        busy = tr("Mengunduh…"); error = nil
        Task {
            do { editor.add(.image, imageData: try await load()); dismiss() } catch { self.error = error.localizedDescription }
            busy = nil
        }
    }
}
