# PoniMotion Phase 2 — Effects, Graph Editor, Flexible Layout, Tools

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (the user chose Native). Steps use `- [ ]`.

**Goal:** Bring PoniMotion close to Alight Motion / basic After Effects: an effects stack you can keyframe, a graph editor with draggable bezier curves, a panel layout that can be changed and dragged, and the usual tools (more shapes, stroke/gradient, blend modes, masks, parenting, animation presets, wiggle, split).

**Architecture:** The data (bezier easing, effects, new layer properties) goes into `MotionCore` and stays readable for Phase 1 `.ponimotion` files (new fields use `decodeIfPresent`). Effects render through Core Image on the layer's raster (cached per content), then the transform is applied in SwiftUI. Preview and export share the same path. Layers without effects stay pure SwiftUI (fast).

**Tech Stack:** as in Phase 1 + Core Image (built-in `CIFilter`s, no Metal toolchain needed).

**Spec:** the user's request on 2026-12-02 + `docs/plan.md` (Phases 3–4).

## Global Constraints

- Effects and tools are **equivalents** with PoniMotion's own names and UI, not copies of After Effects / Alight Motion assets or UI
- Phase 1 files must still open (test with a Phase 1 JSON fixture)
- Every effect number parameter can be keyframed (same ◆ + easing as Transform)
- Poni style, Indonesian + English, macOS 14+, no third-party dependencies

## Review Focus

1. Opening a Phase 1 file → opens normally, no effects, default easing → test `testDecodesPhase1File`
2. Bezier handles dragged outside 0…1 (overshoot) → curve may go past the value (back/overshoot), x stays monotonic → test `testBezierOvershoot`
3. Glow/shadow/blur → not clipped by the layer's frame → selftest `effectExtendsBounds`
4. 10 layers × 3 effects in the preview → stays interactive (raster cache per content, CI context shared) → selftest timing < 50 ms/frame at 1080p
5. A parent layer deleted / circular parenting → the child keeps working, no infinite loop → test `testParentCycleIgnored`

---

### Task 1: Bezier easing + new presets (core)
- `Key` gets `bezier: [Double]?` (x1,y1,x2,y2, CSS cubic-bezier style; y may be <0 or >1). `Easing` gets `custom`, `easyEase` (0.33,0,0.67,1), `back`, `elastic`
- `Easing.apply` for bezier-based cases uses one cubic-bezier solver (Newton + bisection fallback)
- Tests: endpoints 0/1, `easyEase(0.5) == 0.5`, solver vs sample table ±1e-4, `testBezierOvershoot`, `testDecodesPhase1File` (Phase 1 JSON fixture in `Tests/MotionCoreTests/Fixtures`)

### Task 2: Effects + new layer properties model (core)
- `EffectKind` (enum, `CaseIterable`) with `category`, `params: [ParamSpec]` (`id`, `label`, `range`, `default`) and `colors: [ColorSpec]`
- `Effect { id, kind, enabled, params: [String: Track], colors: [String: RGBA] }`; `Layer.effects`, `blend: BlendMode`, `parent: UUID?`, `mask: MaskMode` (none / clip to the layer below), `fill: Fill` (solid / linear / radial gradient), `stroke: Stroke?`, `sides`, `innerRadius` (star/polygon), text `fontName`, `alignment`, `tracking`
- `Project.worldTransform(of:at:)` for parenting (cycle → stop at a repeated layer)
- Tests: round trip, defaults per `EffectKind`, `testParentCycleIgnored`, a child follows its parent's position + rotation

### Task 3: Flexible layout
- Panels: Layer, Canvas, Inspector, Timeline/Graph. All dividers can be dragged (`HSplitView`/`VSplitView`), including the timeline height
- **Window → Layout** menu: show/hide each panel (⌥⌘1–3), Inspector on the left/right, presets **Standar**, **Timeline Besar**, **Fokus Canvas**
- Choices saved (`@AppStorage`)
- Verify: a screenshot of each preset

### Task 4: Graph Editor
- TabBar above the timeline: **Timeline | Grafik**
- Property list on the left (the selected layer's animated tracks + effect parameters); the curve is drawn from `value(at:)`
- Drag a keyframe point = change time (snap) + value; drag a handle = `bezier` (easing → `custom`); double-click empty space = add a key
- Preset buttons: Linear, Easy Ease, Ease In, Ease Out, Back, Elastic, Bounce, Hold; "Fit" zoom
- Core test: `bezierFromHandles(...)`/`handles(from:)` round trip

### Task 5: Effects renderer (Core Image)
- `EffectRenderer.render(layer, t) -> CGImage` = layer raster (cache key: content + size) → `CIFilter` chain → padding so glow/shadow/blur aren't clipped
- Effects (24), grouped:
  - **Blur:** Gaussian Blur, Directional Blur, Zoom Blur, Sharpen
  - **Warna:** Brightness & Contrast, Hue/Saturation, Exposure, Vibrance, Tint, Black & White, Invert, Posterize, Threshold
  - **Stylize:** Glow, Drop Shadow, Outline, Pixelate, Vignette, Noise, Edges
  - **Keying:** Chroma Key
  - **Distort:** Twirl, Bulge/Pinch
  - **Gerak:** Wiggle (random position/rotation shake: frequency, amplitude, seed — changes the transform, not the pixels)
- `SceneView` + export use the same renderer
- Selftests: blur changes the edge pixels, chroma key makes green transparent, `effectExtendsBounds`, disabled effect = no-op, timing (Review Focus 4)

### Task 6: Effects UI
- Inspector tab **Efek**: "+ Efek" menu by category, list cards (enable toggle, reorder up/down, delete, collapse)
- Effect parameters use the same rows as Transform (slider, number, ◆, easing); color parameters use a `ColorPicker`

### Task 7: Shape & style tools
- New layers: Bintang, Poligon, Segitiga, Garis
- Fill: solid / linear / radial gradient (2 colors + angle); stroke (color, width) for shapes and text
- Text: font picker (system fonts), left/center/right alignment, letter spacing
- The `+` menu and the Layer menu get the new items

### Task 8: Compositing
- Blend modes: Normal, Multiply, Screen, Overlay, Add, Darken, Lighten, Difference, Color Dodge, Color Burn, Soft Light, Hard Light
- Clipping mask: a layer only shows inside the alpha of the layer below it (a "Mask" toggle in the layer list)
- Parenting: a "Parent" picker in the inspector; the canvas hit-test and outline follow the world transform

### Task 9: Animation tools
- Animation presets **Masuk/Keluar**: Fade, Slide (4 directions), Pop, Spin, Bounce in, Typewriter (text) → write keyframes at the start/end of the layer (undoable)
- Split layer at the playhead (⌘⇧D), copy/paste keyframes (⌘C/⌘V while a keyframe is selected in the timeline/graph)

### Task 10: Localization, demo, final review
- en.lproj for every new string; demo project with effects + graph curves + parenting; screenshot; one fresh reviewer

## Not in Phase 2 (next phase)
- Video & audio layers, freehand pen tool, motion blur, 2D camera, per-character text animators, free-floating panels (dock anywhere), export GIF/ProRes
