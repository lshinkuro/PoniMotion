# PoniMotion Fase 1 — Editor MVP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Mac app, PoniMotion, for making short 2D motion videos: shape, text and image layers, keyframes with easing, a timeline, undo, saving projects, and MP4 export.

**Architecture:** `MotionCore` (no UI) holds the whole document model, keyframes, easing and undo history, all `Codable` and tested with XCTest. `PoniMotion` (SwiftUI, macOS 14) holds one `@Observable` `Editor` store, the views (layer list / canvas / inspector / timeline) and the renderer, which is shared between preview and export. UI styling is copied from Poni (`../baterai-safer/Sources/baterai-safer/UI.swift`).

**Tech Stack:** Swift 6.4 toolchain, swift-tools-version 5.10 (Swift 5 language mode), SwiftUI, AVFoundation, XCTest. No third-party dependencies.

**Spec:** `docs/plan.md` (Fase 1 section + Gaya UI)

## Global Constraints

- App name: **PoniMotion**; bundle id `io.github.lshinkuro.PoniMotion`; executable `PoniMotion`
- macOS 14+, Apple Silicon; no third-party dependencies
- UI text in Indonesian (source), with English in `Resources/en.lproj/Localizable.strings`; `tr()` for runtime strings, as in Poni
- Poni style: `Palette` (default accent mint `0x34D399`, gradient aurora `0x34D399→0x38BDF8`), `TabBar` capsule + sheen, `Card` radius 18 continuous, `Palette.hairline`, dark `Hero` gradient `0x232427→0x0F1011`, `Motion.snap`/`Motion.ease`, `tip()`
- Aspect ratios: 16:9 (1920×1080), 9:16 (1080×1920), 1:1 (1080×1080), 4:5 (1080×1350); fps 24/30/60; default 16:9, 30 fps, 5 s
- Easing: linear, easeIn, easeOut, easeInOut, bounce, hold
- Keyframe times are always snapped to frames: `(t*fps).rounded()/fps`
- Not a git repo: no commit steps (the user has not asked for git)

## Review Focus

1. Undo after dragging a slider/canvas → returns to the value from **before** the drag in a single undo, not frame by frame → test `testCoalescedEdits` (Task 2)
2. Opening a broken/foreign `.ponimotion` file → an error alert, no crash → test `testDecodeGarbageThrows` (Task 1)
3. Deleting the selected layer while the inspector is open → selection moves, no index crash → selftest `deleteSelectedClearsInspector` (Task 4)
4. Duration that isn't a multiple of a frame (e.g. 2.5 s @ 24fps) / project with no layers → export still produces a valid MP4 with `ceil(duration*fps)` frames → selftest `exportEmpty` (Task 7)
5. Large image (e.g. 6000px photo) → canvas stays smooth; image is shrunk to max 2048px at import → selftest `importDownscale` (Task 6)

---

### Task 1: Core model — easing, keyframes, layers, document (Codable)

**Files:**
- Modify: `Package.swift` (name `PoniMotion`, executable target `PoniMotion`, rename `Sources/MotionApp` → `Sources/PoniMotion`)
- Modify: `Sources/MotionCore/Track.swift`
- Create: `Sources/MotionCore/Document.swift`
- Test: `Tests/MotionCoreTests/TrackTests.swift`, `Tests/MotionCoreTests/DocumentTests.swift`

**Interfaces:**
- Produces:
  - `enum Easing: String, Codable, CaseIterable { linear, easeIn, easeOut, easeInOut, bounce, hold }` with `func apply(_ p: Double) -> Double`
  - `struct Key: Codable, Equatable { var value: Double; var easing: Easing = .easeInOut }` (the easing applies to the segment **after** that key)
  - `struct Track: Codable, Equatable` — `base`, `keys: [Double: Key]`, `value(at:)`, `set(_:at:)`, `toggleKey(at:)`, `moveKey(from:to:)`, `setEasing(_:at:)`
  - `enum Prop: String, Codable, CaseIterable { x, y, scale, rotation, opacity, anchorX, anchorY }`
  - `struct RGBA: Codable, Equatable { r, g, b, a: Double }`
  - `enum LayerKind: String, Codable { rectangle, ellipse, text, image }`
  - `struct Layer: Codable, Identifiable, Equatable` — `id: UUID`, `name`, `kind`, `color: RGBA`, `text`, `fontSize = 120`, `cornerRadius = 0`, `width = 300`, `height = 300`, `imageData: Data?` (PNG), `inPoint = 0`, `outPoint: Double`, `hidden = false`, `tracks: [Prop: Track]`; `func v(_ p: Prop, _ t: Double) -> Double`; `func isVisible(at t: Double) -> Bool` (`!hidden && inPoint <= t < outPoint`); `var keyTimes: [Double]` (sorted, unique)
  - `enum Aspect: String, Codable, CaseIterable { wide, tall, square, portrait }` with `var size: (w: Double, h: Double)` per Global Constraints
  - `struct Document: Codable, Equatable` — `aspect = .wide`, `fps = 30.0`, `duration = 5.0`, `background = RGBA(0,0,0,1)`, `layers: [Layer] = []`; `var width/height`; `func snap(_ t: Double) -> Double` (clamp 0…duration); `var frameCount: Int` (`ceil(duration*fps)`); `static func newLayer(_ kind: LayerKind, in doc: Document) -> Layer` (centered, anchor 0.5/0.5, out = duration); `func encoded() throws -> Data`; `init(data: Data) throws`

- [ ] **Step 1: Write the failing tests**
  - `TrackTests`: the three existing tests stay valid (update `keys[t]` → `keys[t]?.value`), add:
    - `testEasingCurves`: for each `Easing`, `apply(0) == 0`, `apply(1) == 1`; `linear.apply(0.25) == 0.25`; `easeIn.apply(0.5) < 0.5`; `easeOut.apply(0.5) > 0.5`; `hold.apply(0.99) == 0`; `bounce.apply(0.9)` within `0...1`
    - `testSegmentUsesStartKeyEasing`: keys 0→0 (`.linear`), 2→100 ⇒ `value(at: 0.5) == 25`
    - `testMoveKey`: key at 1 (value 10) `moveKey(from:1,to:2)` ⇒ `keys[1] == nil`, `keys[2]?.value == 10`; moving onto an existing key overwrites it
  - `DocumentTests`:
    - `testRoundTrip`: doc with one layer of each kind (image with `Data([1,2,3])`) + 2 keys ⇒ `Document(data: doc.encoded()) == doc`
    - `testDecodeGarbageThrows`: `XCTAssertThrowsError(try Document(data: Data("hello".utf8)))`
    - `testSnapAndFrames`: fps 24, duration 2.5 ⇒ `frameCount == 60`, `snap(1.01) == 1.0`, `snap(-1) == 0`, `snap(9) == 2.5`
    - `testVisibility`: in 1, out 2 ⇒ visible at 1, not at 2, not at 0.5; `hidden` ⇒ never

- [ ] **Step 2: Run to confirm they fail** — `swift test` ⇒ compile errors (`Easing`, `Document` don't exist yet)

- [ ] **Step 3: Implement.** Curves: easeIn `p³`, easeOut `1-(1-p)³`, easeInOut `p²(3-2p)`, hold `p < 1 ? 0 : 1`, bounce = standard easeOutBounce (n1 7.5625, d1 2.75). `Track.value(at:)` stays the existing sorted-segment search, only `p` goes through `a.easing.apply`. Codable for `[Prop: Track]` and `[Double: Key]` uses the default encoding (array of pairs) — no need for custom coding.

- [ ] **Step 4: Run** — `swift test` ⇒ all `MotionCoreTests` PASS

### Task 2: Undo/redo history

**Files:**
- Create: `Sources/MotionCore/History.swift`
- Test: `Tests/MotionCoreTests/HistoryTests.swift`

**Interfaces:**
- Produces: `struct History<T>` — `mutating func record(_ before: T, coalesce key: String? = nil, now: Date = .now)`, `mutating func undo(_ current: T) -> T?`, `mutating func redo(_ current: T) -> T?`, `var canUndo/canRedo: Bool`; at most 200 steps. `record` with the same `coalesce` key within 0.6 s of the previous record is ignored (so a slider drag = 1 undo step). A new `record` clears the redo stack.

- [ ] **Step 1: Tests** — `testUndoRedo` (1→2→3, undo ⇒ 2, undo ⇒ 1, redo ⇒ 2), `testCoalescedEdits` (record "x" at t=0, t=0.1, t=0.2 with before values 1,2,3 ⇒ one undo returns 1), `testNewEditClearsRedo`, `testLimit` (250 records ⇒ 200 undos are possible, the 201st `nil`)
- [ ] **Step 2: Run** `swift test --filter HistoryTests` ⇒ FAIL (doesn't exist yet)
- [ ] **Step 3: Implement** in `History.swift`
- [ ] **Step 4: Run** ⇒ PASS

### Task 3: App shell, Poni theme, Editor store, bundle

**Files:**
- Create: `Sources/PoniMotion/Theme.swift` — copy from Poni `UI.swift`: `Color(hex:)`, `Theme`, `Palette` (keep only `accent`, `accent2`, `accentFill`, `onAccent`, `sheen`, `hairline`, `cycle`; accent fixed to aurora, no settings), `Motion`, `tip()`, `tr()`, `TabBar` (made generic: `TabBar<T: Hashable>(selection: Binding<T>, items: [(T, String, String)])` — value, title, SF Symbol), `Card`, `Hero`
- Create: `Sources/PoniMotion/Editor.swift`
- Create: `Sources/PoniMotion/App.swift` (`@main`, `WindowGroup`, `.preferredColorScheme(.dark)`, activation policy `.regular`, min window 1200×760)
- Modify: `Sources/PoniMotion/Model.swift` → delete (replaced by `MotionCore.Document` + `Editor`)
- Create: `Resources/Info.plist` (from Poni's: name/display `PoniMotion`, executable `PoniMotion`, `LSMinimumSystemVersion` 14.0, **no** `LSUIElement`, no usage descriptions; add `CFBundleDocumentTypes` for extension `ponimotion`)
- Create: `Resources/id.lproj/Localizable.strings` (empty, source), `Resources/en.lproj/Localizable.strings`
- Create: `scripts/bundle.sh` (from Poni's, without MediaRemote/lottie/icon parts) → `.build/PoniMotion.app`, ad-hoc sign
- Create: `Makefile` — `check: swift test && swift build && .build/debug/PoniMotion selftest`; `app: swift build -c release && scripts/bundle.sh`

**Interfaces:**
- Consumes: `Document`, `Layer`, `History` (Task 1–2)
- Produces: `@Observable final class Editor` —
  - `var doc: Document`, `var time: Double`, `var playing: Bool`, `var selection: UUID?`, `var fileURL: URL?`
  - `var selectedIndex: Int?`
  - `func edit(_ coalesce: String? = nil, _ change: (inout Document) -> Void)` — the **only** way to change `doc` (records history)
  - `func undo()`, `func redo()`, `func add(_ kind: LayerKind, imageData: Data? = nil)`, `func duplicateSelected()`, `func deleteSelected()` (selection → the layer below it, or nil)
  - `func setValue(_ p: Prop, _ v: Double, layer: UUID)` (auto-key at `doc.snap(time)`, coalesce `"\(layer)\(p)"`)
- `PoniMotion selftest` (argument at `main`): runs app-level checks without a window, prints `selftest ok` / exits 1 on failure — later tasks add checks here.

- [ ] **Step 1: Selftest first** — `Selftest.swift` with `deleteSelectedClearsInspector`: add 2 layers, select the top one, `deleteSelected()` ⇒ `selection == doc.layers[0].id`, `selectedIndex == 0`; delete again ⇒ `selection == nil`, `selectedIndex == nil`
- [ ] **Step 2: Run** `make check` ⇒ FAIL (no `Editor` yet)
- [ ] **Step 3: Implement** Theme, Editor, App (window still empty: `Hero` with the text "PoniMotion"), Info.plist, bundle.sh, Makefile
- [ ] **Step 4: Run** `make check` ⇒ `selftest ok`; `make app && open .build/PoniMotion.app` ⇒ a dark window titled PoniMotion appears in the Dock (verify with a screenshot)

### Task 4: Canvas — render, preview, drag, playback

**Files:**
- Modify: `Sources/PoniMotion/SceneView.swift` (uses `Layer` from core: `RGBA` → `Color`, `imageData` → `NSImage`, `cornerRadius`, `fontSize`, anchor via `.position` offset by `(0.5-anchorX)*w`, `isVisible(at:)`, `doc.background`)
- Create: `Sources/PoniMotion/CanvasView.swift`
- Create: `Sources/PoniMotion/EditorView.swift` (layout: `HSplitView` layer list | canvas | inspector, timeline at the bottom; top toolbar: aspect picker, fps picker, play button + time `mm:ss.ff`, Export button with accent fill)

**Interfaces:**
- Consumes: `Editor`
- Produces: `SceneView(doc: Document, time: Double)` — the frame size is `doc.width×doc.height` (export uses it as is); `CanvasView(editor:)`

- [ ] **Step 1:** `CanvasView`: `SceneView` scaled to fit (aspect-fit, `Hero`-style dark background around it), the selected layer gets an accent outline; dragging on the canvas ⇒ `editor.setValue(.x/.y, …)` with delta ÷ scale, coalesced; clicking a layer on the canvas selects the topmost visible layer under the cursor (bbox hit-test from `x,y,width,height,scale`)
- [ ] **Step 2:** Playback: `.task(id: editor.playing)` loop ~60 Hz adding real elapsed time, looping to 0 at `duration`; space = play/pause (`.keyboardShortcut(.space, modifiers: [])`)
- [ ] **Step 3:** Selftest `sceneRendersSize`: `ImageRenderer(SceneView(doc 9:16, time 0))` with `scale = 1` ⇒ `cgImage.width == 1080 && height == 1920`
- [ ] **Step 4: Run** `make check` ⇒ ok (manual verification of the canvas waits for Task 6, because adding layers comes from the layer list)

### Task 5: Inspector — Transform / Style, keyframes, easing

**Files:**
- Create: `Sources/PoniMotion/InspectorView.swift`

**Interfaces:**
- Consumes: `Editor.setValue`, `Editor.edit`, `TabBar`, `Card`
- Produces: `InspectorView(editor:)`

- [ ] **Step 1:** Poni `TabBar` with 2 tabs: Transform (`move.3d`), Style (`paintpalette.fill`). With no selection: `Card` "Pilih layer untuk mengedit"
- [ ] **Step 2:** Transform: per `Prop` one row = label + slider + numeric field + key button (◆ `diamond.fill` accent if there's a key at `snap(time)`, ◇ `diamond` otherwise; click ⇒ `toggleKey`) + easing menu (enabled only if there's a key at that time). Ranges: x −w…2w, y −h…2h, scale 0…5, rotation −720…720, opacity 0…1 (shown as %), anchor 0…1. Labels: X, Y, Skala, Rotasi, Opasitas, Anchor X, Anchor Y
- [ ] **Step 3:** Style: name, color (`ColorPicker` ↔ `RGBA`), width/height (shape & image), corner radius (rectangle), text + font size (text). All through `editor.edit` with a coalesce key per field
- [ ] **Step 4:** Project section (at the bottom, no layer needed): background color, duration (1…60 s stepper 0.5)
- [ ] **Step 5: Run** `make check` ⇒ ok

### Task 6: Layer list, commands, image import

**Files:**
- Create: `Sources/PoniMotion/LayerListView.swift`
- Create: `Sources/PoniMotion/Commands.swift` (`CommandMenu`/`CommandGroup`: Undo ⌘Z, Redo ⇧⌘Z, Duplicate ⌘D, Delete ⌫ (disabled when a text field is focused — use the menu, not a global key handler), Add Rectangle/Ellipse/Text ⌘1/⌘2/⌘3, Import Image ⌘I)

**Interfaces:**
- Consumes: `Editor.add/duplicateSelected/deleteSelected/undo/redo`
- Produces: `importImage(_ url: URL, maxSide: CGFloat = 2048) throws -> Data` (PNG)

- [ ] **Step 1: Selftest** `importDownscale`: create a 6000×4000 PNG in a temp dir ⇒ `importImage` ⇒ decode ⇒ longest side `== 2048`, aspect preserved (±1 px); a 500×500 image stays at 500
- [ ] **Step 2:** Implement `importImage` (CGImageSource thumbnail `kCGImageSourceThumbnailMaxPixelSize`)
- [ ] **Step 3:** List: top layer at the top (reverse of `doc.layers`), kind icon (`IconBadge` style), name, eye toggle `hidden`; drag reorder (`onMove`, index mapped back from reversed); a `+` button with a menu Persegi/Lingkaran/Teks/Gambar…; image ⇒ `NSOpenPanel` (`.png .jpeg .heic`)
- [ ] **Step 4: Run** `make check` ⇒ ok; `make app`, open: add a rectangle, drag it on the canvas, ⌘Z returns it to its start position in **one** step

### Task 7: Timeline

**Files:**
- Create: `Sources/PoniMotion/TimelineView.swift`

**Interfaces:**
- Consumes: `Editor`, `Layer.keyTimes`, `Track.moveKey`
- Produces: `TimelineView(editor:)`

- [ ] **Step 1:** Ruler with second labels; click/drag on the ruler ⇒ `time = doc.snap(...)`; accent playhead across all rows
- [ ] **Step 2:** One row per layer (same order as the layer list), a bar `inPoint…outPoint` colored by the layer color at 35% opacity; dragging the left/right edge of the bar ⇒ trims in/out (snap, min 1 frame, coalesced); clicking a row ⇒ selects it
- [ ] **Step 3:** Keyframe ◆ for the selected layer: click ⇒ `time = t`; drag ⇒ `moveKey` on **all** tracks that have a key at that time (snap, coalesced)
- [ ] **Step 4: Run** `make check` ⇒ ok; manual: 2 keyframes on X, play ⇒ the layer moves with easing

### Task 8: Save/open + MP4 export with progress

**Files:**
- Create: `Sources/PoniMotion/Files.swift` (save/open)
- Modify: `Sources/PoniMotion/Export.swift` (use `doc.frameCount`, `SceneView(doc:time:)`, `progress: (Double) -> Void` callback)
- Modify: `Sources/PoniMotion/Commands.swift` (New ⌘N, Open ⌘O, Save ⌘S, Save As ⇧⌘S, Export ⌘E)

**Interfaces:**
- Consumes: `Document.encoded()`, `Document(data:)`
- Produces: `exportMP4(_ doc: Document, to url: URL, progress: @escaping (Double) -> Void) async throws`

- [ ] **Step 1: Selftest** `exportEmpty`: doc 1:1, fps 24, duration 2.5, no layers ⇒ export to temp ⇒ `AVURLAsset` duration ≈ 2.5 s (±1 frame), video track 1080×1080. `exportOneLayer`: one rectangle with 2 keys ⇒ file > 0 bytes, progress reported 1.0 at the end
- [ ] **Step 2: Run** `make check` ⇒ FAIL (old signature)
- [ ] **Step 3: Implement** the export changes; Files: `NSSavePanel`/`NSOpenPanel` with type `ponimotion` (`UTType(exportedAs: "io.github.lshinkuro.ponimotion", conformingTo: .json)` — add `UTExportedTypeDeclarations` to Info.plist); failed open ⇒ an `.alert` with the error message; window title = file name. Export: sheet with a `ProgressView` + Cancel (cancel the task, delete the half-written file)
- [ ] **Step 4: Run** `make check` ⇒ `selftest ok`; manual: save, close, open again ⇒ same; export MP4 ⇒ plays in QuickTime

### Task 9: Localization + final check

**Files:**
- Modify: `Resources/en.lproj/Localizable.strings` (all Indonesian UI strings from Tasks 3–8)

- [ ] **Step 1:** `grep -rhoE 'Text\("[^"]+"|tr\("[^"]+"' Sources/PoniMotion` ⇒ every string has an English entry
- [ ] **Step 2:** `make check && make app`; open with `-AppleLanguages "(en)"` ⇒ the UI is in English
- [ ] **Step 3:** End-to-end demo: 9:16 project, text + image + rectangle, 3 animations with different easing, trim one layer, export ⇒ check in QuickTime; screenshot the editor to compare with Poni's style
