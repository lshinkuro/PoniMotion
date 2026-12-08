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
        counting up over 1–2 s with easyEase. Charts, comparisons, timelines, step lists and data cards are \"html\" layers
        (HyperFrames-style HTML/CSS): bars that grow with staggered labels and count-up values, donuts and lines that draw,
        cards that rise in one after another — one html layer per chart or card, in the scene where it is narrated.
        Places: show a map early, then zoom (scale 1 → 1.3) towards the pin.
        Characters: use stickers for the people, animals, buildings, vehicles and objects of the story, in one sticker style for the whole video;
        give every character idle motion (breathe, sway, hop, float; walk with x keyframes to cross the frame) so no one stands frozen.
        The narrator or main character can be a \"three\" layer: a real 3D clay figure that waves, nods and walks.
        Cinematic 3D: open with a full-frame \"three\" world and a camera move (fly over the place, orbit the object, dolly into
        the scene), and use one again for the story's key moment; between them alternate charts, maps, photos and characters.
        Pick one visual style (clay, paper cutout, isometric, editorial grain, whiteboard doodle) that fits the topic. Icons for small symbols.
        Motion: every element enters (transitionIn \"rise\" or \"pop\", letter animations or reveal for titles),
        stagger related elements by 0.1–0.2 s, and clears before the next scene (fade or slide out in the last 0.3 s).
        Keep something moving at all times: slow drift (scale 1 → 1.05) on photos and maps, subtle wiggle on icons.
        Photos: dim them with a dark rectangle (opacity 0.5–0.7) so text stays readable.
        Sources: if the facts come from somewhere, end with a small "Sumber: …" text in the final scene.
        """

    static let motion = """
        # Skill: motion design (animation mode)
        Concept first: pick one idea and a mood, then a palette of 3–4 colours (one background, one main, one accent, one neutral)
        and at most two fonts that fit the mood. Never leave the default look: give main text a style, font, depth, outline or gradient.
        Depth of field: build 3 layers of space — background (gradient, big soft shapes, photo with dark overlay), midground (supporting
        shapes, icons, lines), foreground (the hero: logo or headline). Background elements move slowly, the hero moves most.
        Timing: nothing appears all at once. Stagger related elements by 0.08–0.2 s, vary durations (0.3–0.9 s), and give the hero
        the biggest moment. Use anticipation and overshoot (back / elastic for pops, easyEase for travel), and let things settle.
        Keep the frame alive: after entrances, add secondary motion — slow drift or rotation of shapes, gentle scale breathing (1 → 1.04),
        a shine sweep or glow pulse on the hero, wiggle on small accents. No frame should be completely still for more than a second.
        Composition: use the canvas edges and the rule of thirds; overlap elements; vary sizes strongly (a few big, many small).
        Stickers (people, animals, objects) with idle motion add life and story; one sticker style per video. For a hero character or object,
        a \"three\" layer (real 3D, animated joints) looks most alive. For an opening or a hero shot, a full-frame \"three\" world
        with a moving camera (orbit around the product, dolly through a set, crane up) gives depth that flat layers can't.
        Entrances: transitionIn \"rise\" (short rise with a fast ease-out) for text and cards, \"pop\" (overshoot) for icons and badges;
        avoid slides across the whole canvas except for scene changes. Kinetic typography, title cards, lower thirds and any chart
        are best as \"html\" layers (HTML/CSS keyframes, staggered, cubic-bezier(.16,1,.3,1)).
        Repeater and star/polygon shapes make quick patterns and particles; lines and thin rectangles make accents and underlines.
        Ending: exits are quicker than entrances, or hold a clean final frame with the main message for at least 1 s.
        """

    /// Built-in skill per mode, and the file name that overrides it when present in the Skills folder.
    static func builtin(story: Bool) -> (file: String, label: String, text: String) {
        story ? ("infografis.md", "Infografis", infographic) : ("animasi.md", "Animasi", motion)
    }
    static let overrideNames: Set<String> = ["infografis.md", "animasi.md"]

    /// The user's own skills (overrides of the built-ins left out), sorted by name.
    static func files() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "md" && !overrideNames.contains($0.lastPathComponent.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The user's version of a built-in skill, if they made one.
    static func override(story: Bool) -> URL? {
        let u = folder.appendingPathComponent(builtin(story: story).file)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Capped so a huge file can't crowd out the request.
    static func user() -> String {
        let text = files().compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n\n")
        return String(text.prefix(60_000))
    }

    static func prompt(story: Bool) -> String {
        let mine = user()
        let base = override(story: story).flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map { String($0.prefix(20_000)) }
            ?? builtin(story: story).text
        return "\n\n" + base + (mine.isEmpty ? "" : "\n\n# The user's own skills (follow them)\n" + mine)
    }

    /// Opens the user's copy of the built-in skill for editing, creating it from the built-in text first.
    static func editBuiltin(story: Bool) {
        let b = builtin(story: story), u = folder.appendingPathComponent(b.file)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: u.path) { try? b.text.write(to: u, atomically: true, encoding: .utf8) }
        NSWorkspace.shared.open(u)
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
                Dua nama khusus menggantikan skill bawaan: "infografis.md" (mode Cerita) dan "animasi.md" (mode Animasi).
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
