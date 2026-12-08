import SwiftUI
import MotionCore

@main struct PoniMotionApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("accent") private var accent = "champagne"
    private var editor: Editor { delegate.editor }

    init() {
        if CommandLine.arguments.dropFirst().first == "ai-smoke" { // one real generation through Claude Code, for manual checks
            MainActor.assumeIsolated {
                let e = Editor(), done = DispatchSemaphore(value: 0)
                var p = Project(); p.aspect = .tall
                e.load(p, url: nil)
                Task {
                    do {
                        let prompt = CommandLine.arguments.dropFirst(2).first ?? "logo pop dengan teks"
                        let story = CommandLine.arguments.contains("--story")
                        var spec = try await ClaudeCodeAI.generate(AIClient.userMessage(prompt, doc: e.doc, replace: true, story: story),
                                                                   system: AIClient.system(for: e.doc, story: story), model: "claude-opus-5-5", webSearch: story)
                        var lines: [StoryLine] = []
                        if story, let scenes = spec.scenes { lines = try await Narrator.voiceScenes(scenes, into: e.mediaRoot); spec = spec.retimed(to: lines) }
                        spec.apply(to: e, replace: true, images: await spec.fetchImages(canvas: CGSize(width: e.doc.width, height: e.doc.height)), story: lines)
                        print("ok: \(e.doc.layers.filter { $0.kind == .image }.count) images, \(spec.summary) — \(e.doc.layers.count) layers, \(e.doc.layers.map { $0.keyTimes.count }.reduce(0, +)) keys")
                        try? save(e.doc, to: URL(fileURLWithPath: "/tmp/ai-smoke.ponimotion"), mediaFrom: e.mediaRoot)
                    } catch { print("error: \(error.localizedDescription)") }
                    done.signal()
                }
                while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: .now + 0.05) }
            }
            exit(0)
        }
        if CommandLine.arguments.dropFirst().first == "selftest" {
            let ok = MainActor.assumeIsolated { () -> Bool in
                var result = false
                let done = DispatchSemaphore(value: 0)
                Task { result = await Selftest.run(); done.signal() }
                while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: .now + 0.01) }
                return result
            }
            exit(ok ? 0 : 1)
        }
        NSApplication.shared.setActivationPolicy(.regular) // also a real app under `swift run`
    }

    var body: some Scene {
        Window("PoniMotion", id: "main") { // one project per window; one window for now
            Group { if editor.showingHome { HomeView(editor: editor) } else { EditorView(editor: editor) } }
                .id(accent + appearance) // accent/ink are static state; rebuild the views when either changes
                .frame(minWidth: 1200, minHeight: 760)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        }
        .commands { EditorCommands(editor: editor); LayoutCommands() }
    }
}

/// Owns the editor so Finder's "open this .ponimotion" reaches it.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let editor = Editor()

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        FileActions.confirmDiscard(editor) ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ app: NSApplication, open urls: [URL]) {
        guard let url = urls.first, FileActions.confirmDiscard(editor) else { return }
        do { editor.load(try PoniMotion.open(url), url: url); Recents.add(url); editor.showingHome = false } catch { NSAlert(error: error).runModal() }
    }
}
