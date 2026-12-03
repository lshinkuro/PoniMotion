import AppKit

/// Design know-how added to the AI's instructions: a built-in infographic skill for story mode,
/// plus any Markdown files the user drops into the Skills folder (used in every mode).
enum Skills {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PoniMotion/Skills", isDirectory: true)

    static let infographic = """
        # Skill: infographic video
        Structure: hook (a striking number or question, first 3 s) → context (where/when: map or timeline) → key facts →
        impact in numbers → what happened next / lessons → closing line. One idea per scene.
        Layout: a fixed 3–4 colour palette for the whole video (one dark background, one accent for numbers, one for warnings).
        Use a grid: margins ≥ 6% of the canvas, titles top-left or centred in the top third, the main visual in the middle.
        Keep the bottom 20% free for captions. At most ~8 words of on-screen text per scene besides numbers.
        Numbers are the heroes: big counters (fontSize ≥ 10% of the canvas height) with a small label under them,
        counting up over 1–2 s with easyEase. Compare quantities with bars (rectangles whose scale or width grows) or icon rows.
        Timelines: a line that draws across (scale from 0) with dots and dates popping in one after another.
        Places: show a map early, then zoom (scale 1 → 1.3) towards the pin. Use icons for people, buildings, waves, warnings.
        Motion: every element enters (pop with back easing, slide 60–120 px with easyEase, or reveal for titles),
        stagger related elements by 0.1–0.2 s, and clears before the next scene (fade or slide out in the last 0.3 s).
        Keep something moving at all times: slow drift (scale 1 → 1.05) on photos and maps, subtle wiggle on icons.
        Photos: dim them with a dark rectangle (opacity 0.5–0.7) so text stays readable.
        Sources: if the facts come from somewhere, end with a small "Sumber: …" text in the final scene.
        """

    /// The user's own skills, newest last, capped so a huge file can't crowd out the request.
    static func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "md" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func user() -> String {
        let text = files().compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n\n")
        return String(text.prefix(20_000))
    }

    static func prompt(story: Bool) -> String {
        let mine = user()
        return (story ? "\n\n" + infographic : "") + (mine.isEmpty ? "" : "\n\n# The user's own skills (follow them)\n" + mine)
    }

    /// Copies chosen .md files into the Skills folder (same name replaces the old copy). Returns how many were added.
    @discardableResult static func add(_ urls: [URL]) -> Int {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return urls.filter { $0.pathExtension.lowercased() == "md" }.filter { u in
            let dest = folder.appendingPathComponent(u.lastPathComponent)
            guard u.standardizedFileURL != dest.standardizedFileURL else { return true }
            try? FileManager.default.removeItem(at: dest)
            return (try? FileManager.default.copyItem(at: u, to: dest)) != nil
        }.count
    }

    @MainActor static func pick() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.allowedContentTypes = [.init(filenameExtension: "md")!]
        p.message = tr("Pilih file skill (.md)")
        if p.runModal() == .OK { add(p.urls) }
    }

    /// Opens the Skills folder in Finder, creating it with a how-to the first time (a .txt, so it isn't sent to the AI).
    static func reveal() {
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? """
                Setiap file .md di folder ini ikut dibaca AI saat membuat animasi (mode Animasi maupun Cerita).
                Contoh isi file "gaya-saya.md":

                # Gaya saya
                - Pakai palet warna: navy #0F172A, emas #EBCF94, putih #FFFFFF.
                - Judul selalu rata kiri dengan font besar.
                - Akhiri video dengan logo "Kopi Senja".
                """.write(to: folder.appendingPathComponent("BACA SAYA.txt"), atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(folder)
    }
}
