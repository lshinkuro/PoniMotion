# PoniMotion Phase 3 — UI Overhaul Implementation Plan

> **For agentic workers:** superpowers:executing-plans (Native, as chosen by the user). The user said "kerjakan semuanya" (2026-12-03) = approval to run phases 3→7 in sequence.

**Goal:** Make the editor feel complete for everyday use: a project home screen, canvas handles + snapping, a zoomable timeline with clip drag/snap/markers, a richer layer list, an effect browser with previews, light mode.

**Spec:** `docs/roadmap.md` (Phase 3 row + the 3.1/3.3/3.8/3.12 sections), PLAN.md §10 (UI patterns).

## Global Constraints
- Poni style (Palette aurora, TabBar, Card, Motion.snap, tip), Indonesian + English
- Phase 1/2 files must still open (new fields via decodeIfPresent, test against fixture)
- Every drag = 1 undo step (beginGesture/endGesture)

## Review Focus
1. Autosave never overwrites a file the user didn't save themselves except at its own path; untitled projects are recovered after a crash → test `autosaveRecovers`
2. Snapping doesn't "stick" when the user wants a value off-grid (tolerance in screen pixels, not seconds/pixels of the project)
3. A locked layer can't be selected on the canvas or moved, but can still be selected from the list
4. Solo affects preview and export the same way
5. Timeline zoom/scroll keeps the playhead visible while playing

### Task 1: Core — markers, lock/solo/label, shift in time, snapping
- `Project.markers: [Double]`; `Layer.locked`, `solo`, `label: Int` (0 = none, 1…7 colors); all decodeIfPresent
- `Layer.shift(by:)` moves in/out and every key (transform + effects)
- `func snapTime(_ t: Double, to candidates: [Double], within tol: Double) -> Double`
- `Project.visibleLayers(at:)`: respects hidden, time range, solo
- Tests: defaults from phase1 fixture, shift, snapTime, solo

### Task 2: Project home + autosave/recovery
- Start screen when no project is open: "Proyek baru" cards per ratio (9:16, 16:9, 1:1, 4:5), recent grid with thumbnails (first frame) + name + date, Open…
- Recents in UserDefaults (path + last opened), thumbnails in `Application Support/PoniMotion/Thumbs/<hash>.png`, written on save
- Autosave every 20 s if dirty: has a path → save at its own path; untitled → `Application Support/PoniMotion/Autosave/<uuid>.ponimotion`, deleted once saved/closed cleanly; on launch it appears as "Dipulihkan"
- ⌘⇧H / a "Beranda" button back to home (asks to save first)

### Task 3: Canvas
- Selection handles: 4 corners = scale (uniform, about the anchor), top handle = rotate (⇧ = 15° steps), drag inside = move
- Snapping on move: to the canvas center/edges + other layers' anchors, guide lines shown, tolerance 6 screen px, ⌘ held = no snap
- Overlay toggles: grid (thirds + 10%), safe area (TikTok/Reels 9:16 UI zones)
- Canvas zoom: Fit / 50 / 100 / 200 % menu + ⌘= / ⌘- / ⌘0

### Task 4: Timeline
- Horizontal zoom (slider + pinch) and scroll; the playhead stays in view while playing
- Drag the clip body = shift the whole layer in time (keys follow)
- Snap trim/clip/keyframes to the playhead, markers, other layers' in/out, keyframes (8 px)
- ◀ ▶ (← →) steps 1 frame, ⇧← ⇧→ 10 frames, Home/End to start/end
- Markers: M = add at the playhead, shown on the ruler, click = jump, right-click = delete

### Task 5: Layer list
- Lock, solo, 7 label colors (bar on the timeline clip too), rename with a double-click
- Locked → not hit-tested and can't be dragged on the canvas; solo → only solo layers render (preview + export)

### Task 6: Effect browser
- "+ Tambah efek" opens a popover: search, category chips, grid of cards with a preview (a sample star rendered with that effect via EffectRenderer, cached)

### Task 7: Light mode, polish, localization, final review
- Appearance: System / Gelap / Terang (Tata Letak menu); the canvas stays dark-neutral
- Clip bars with the name + label color, more compact Inspector rows, en.lproj
- Screenshot + fresh reviewer
