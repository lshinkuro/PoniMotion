# PoniMotion Phase 3.5 — Group fixes, Bezier editing, AI Animation, Luxury UI

> superpowers:executing-plans (Native). From user feedback 2026-12-03: "grouping masih aneh, bezier ga bisa di edit, shape lain bisa jadi bezier, fitur AI (kalau punya token), tampilan lebih luxury". Phase 4 (video/audio) is paused after Task 1 and resumes afterwards.

## Global Constraints
- Old files still open; every edit = 1 undo step
- AI: Claude API over raw HTTP (Swift has no official SDK), model `claude-opus-5-5`, `output_config.format` json_schema (structured outputs), `fallbacks: "default"` + header `server-side-fallback-2026-07-01`, the user's API key stored in the Keychain, never in the project/UserDefaults
- No third-party dependencies

## Review Focus
1. Grouping/ungrouping doesn't move anything; group handles sit around the members and the pivot is their centre
2. Editing path points doesn't make the path jump (bounds normalized, world position preserved)
3. Converting to a path looks identical to the original shape
4. A wrong/missing/expired AI key → a clear message, no crash; refusal/max_tokens handled; invalid AI output never corrupts the project
5. The UI stays readable in both appearances after the restyle

### Task A: Groups — pivot at the members' centre, box around the members, handles not clipped
- `Project.worldBounds(of:at:)` (union of every member's corners, or the layer itself)
- `groupSelected` sets the anchor + x/y at the bbox centre (transform stays identity)
- Canvas: the selection overlay sits outside the canvas clip; a group's box = worldBounds

### Task B: Bezier editing
- When a path layer is selected: points + handles on the canvas; drag a point/handle; ⌥ = break symmetry; double-click a point = toggle smooth/corner; ⌫ = delete the selected point (if a point is selected); "Tambah titik" adds the midpoint after the selected point
- `Layer.normalizePath()` keeps the points' world positions when the bounds change

### Task C: Shape → bezier
- `Layer.pathPoints()` for rectangle (± corner radius), ellipse (kappa), star/polygon/triangle, line
- "Ubah ke path" (Layer menu + context menu) — fill/stroke/effects/animation carry over

### Task D: AI Animation
- `AISpec` (Codable) + `AISpec.apply(to:replace:)` → layers, keyframes, effects (validated: enums, ranges clamped)
- `AIClient`: POST /v1/messages, handles HTTP errors (401 = bad key, 429, 5xx), `stop_reason` refusal/max_tokens
- Keychain: save/read/delete the key
- UI: ✨ button in the toolbar → sheet: prompt, "ganti semua / tambahkan", Buat, progress, error; key settings (SecureField, model: Opus 5.5 / Sonnet 5.5)

### Task E: Luxury UI
- Accent presets incl. Champagne (gold) as the new default + Aurora/Rose/Sapphire (Tata Letak → Aksen)
- Floating panels on a deep backdrop: material + gradient border, gaps between panels, larger radii
- Toolbar: serif brand, transport as a centered glass capsule
- Screenshot verification, localization, fresh reviewer
