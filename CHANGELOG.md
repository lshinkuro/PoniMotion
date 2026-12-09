# Changelog

All notable changes to PoniMotion. Versions follow [semantic versioning](https://semver.org) (see README → Versioning);
the current version is in [`VERSION`](VERSION).

## [0.4.0] — 2026-12-09

### Added
- **Edit menu like Figma**: cut, copy and paste layers (groups included), select all / select inverse, copy and paste
  properties (look only), flip horizontal / vertical (⇧H / ⇧V), hide, lock (⇧⌘L) and align. ⌘C/⌘V/⌘A still act on text
  while you type.
- **Canvas right-click menu**: picks the layer under the pointer and offers the edit items plus duplicate, group,
  order and delete.
- **Smart guides**: a dragged layer's edges and centre snap to the canvas, other layers' edges and centres, and the layout grid.
- **Layout grids**: thirds, 12 columns with 6% margins, or a square grid, chosen from the grid button on the canvas.
- **Align**: left, centre, right, top, middle, bottom, to the canvas for one layer or to each other for several
  (Inspector → Transform, Edit menu, right-click).
- **Transitions on cuts**: a button on every cut between back-to-back clips adds a transition in one click. The outgoing clip
  plays on for 0.5 s so it's a real crossfade and later clips don't move; without footage to spare it fades out then in.
- **Keyframes**: click a selected key (or a clip-row key under the playhead) again to delete it; right-click a property,
  a key or a layer to turn its animation off, keeping the value at the playhead.

### Changed
- **Timeline**: the playhead can be dragged along its whole height, a click on empty space jumps there, it snaps to cuts,
  markers and keys (⌘ = free), trim handles are wider, and ruler labels space themselves out on long projects.
- **Look**: solid platinum primary buttons, one jewel accent for what's selected (Jade by default; Iris, Garnet, Amber),
  flat backdrop without glows, thinner panel rims, sentence-case titles, Avenir Next wordmark.
- **Speed**: clicking layers in big projects no longer redraws the whole canvas and layer list; image layers are decoded once.

## [0.3.0] — 2026-12-08

### Added
- **Gemini narration**: story mode can speak the narration with Gemini TTS (free API key from aistudio.google.com,
  8 voices, kept in the Keychain). Waits out per-minute quota; if Gemini fails the whole video falls back to the macOS voice.
- **Cinematic 3D**: the AI can make full-frame three.js worlds with camera moves (dolly, orbit, crane, fly-through)
  and is told to vary shots so no two scenes in a row look alike.

### Fixed
- Your own skills were cut at 20,000 characters in total, so later files never reached the AI; the limit is now 60,000.

## [0.2.0] — 2026-12-04

Everything built since 0.1.0 (the first build, released on GitHub on 2026-12-03).

### Added
- **Editor**: SwiftUI motion graphics editor for macOS with layers, keyframes on every property, easing presets,
  graph editor, groups, parenting, masks, blend modes, undo/redo, `.ponimotion` project packages, autosave and recent projects.
- **Layers**: text (fonts, style presets, background box, outline, line spacing, per-letter animation),
  shapes and bezier paths, images (with background removal), searchable SF Symbol icons, Fluent Emoji stickers,
  video and audio, HTML/CSS animation layers, and three.js 3D objects with editable code.
- **Transform**: 3D tilt with perspective, extrude, long shadow, skew, scale X/Y; anchor point with a 3×3 pivot grid
  and a draggable pivot on the canvas (the layer stays in place when the pivot moves).
- **Effects**: RGB split, glitch, shine, halftone, gradient overlay, kaleidoscope and more, plus idle motion effects,
  puffy 3D and trend style presets.
- **Video & audio**: cut, trim, speed, split, ripple delete, transitions (including rise and pop), voice recording
  from the microphone at the playhead, music import.
- **Timeline**: property rows, keyframe selection (click, shift, box) with move/ease/delete, layer switches,
  clip menu, work area with loop and export.
- **Layer list**: drag to reorder, Bring Forward / Send Backward.
- **AI (Claude)**: Animation, Story (narrated infographic video) and Edit modes; built-in motion-design,
  infographic and code-driven infographic skills; your own `.md` skills via the Skills menu or folder;
  works through Claude Code or an Anthropic API key.
- **Export**: MP4, HEVC, ProRes, GIF, PNG sequence, current frame, audio only (M4A).
- **Images from the web**, app icon (minimalist motion "P") and logo.
- **Versioning**: `VERSION` file, version written into the app and the DMG name (`PoniMotion-<version>.dmg`).

### Changed
- Faster editing: text measuring is cached, and only the timeline rows and controls that actually change are redrawn
  (playback and scrubbing no longer rebuild every row).
- AI panel opens in Edit mode when the project already has layers.

### Fixed
- Music going silent after pause: fragmented (DASH) downloads are remuxed on import; seeking works while playing.
- Story mode now says so when it ends without narration instead of closing silently.

## [0.1.0] — 2026-12-03

First build: SwiftUI motion graphics editor for macOS with layers, keyframes, a graph editor, effects, groups,
bezier paths, video/audio, export and AI animation through Claude.
