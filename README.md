<p align="center"><img src="docs/logo.png" width="160" alt="PoniMotion logo"></p>

# PoniMotion

Motion graphics and video editor for macOS, built in SwiftUI. Think of a small After Effects / Alight Motion for the Mac:
layers, keyframes and a graph editor, effects, groups, bezier paths, video/audio editing with transitions,
HTML/CSS and three.js 3D layers, export (MP4, HEVC, ProRes, GIF, PNG), images from the web,
and AI animation plus narrated story/infographic videos through Claude.

Current version: see [`VERSION`](VERSION) · what changed in each version: [`CHANGELOG.md`](CHANGELOG.md) ·
plans: [`docs/roadmap.md`](docs/roadmap.md).

## Install

1. Open `PoniMotion-<version>.dmg` and drag **PoniMotion** onto **Applications**.
2. The app is ad-hoc signed (no Apple Developer ID yet), so the first time on a Mac: right-click the app → **Open** → **Open**.
   If macOS still blocks it: System Settings → Privacy & Security → **Open Anyway**.
3. Requires macOS 14 (Sonoma) or later on Apple silicon (the DMG is built for arm64).

To update, drag the new version over the old one. Projects, skills and the media cache live outside the app
(see [Where files live](#where-files-live)), so nothing is lost.

## Features

### Canvas and project
- Ratios 9:16, 16:9, 1:1, 4:5; 24/30/60 fps; solid background; project duration.
- Smart guides: a dragged layer's edges and centre snap to the canvas, other layers and the layout grid (⌘ = no snap).
- Layout grids (thirds, 12 columns, square) and align left/centre/right/top/middle/bottom, to the canvas or to each other.
- Figma-style Edit menu and canvas right-click menu: cut/copy/paste layers, select all/inverse, copy/paste properties,
  flip, hide, lock, align.
- Projects are `.ponimotion` packages (a folder shown as one file) holding the project JSON and copies of its media.
- Untitled projects are autosaved and offered again after a crash; Home lists recent projects.

### Layers
- **Text** with installed fonts, quick style presets, background box, outline, line spacing and per-letter animation
  (fade, rise, drop, slide, pop, blur, spin, wave; forward/backward/centre/random, with exit).
- **Shapes and bezier paths**, **images** (PNG/JPG/HEIC, background removal), **icons** (searchable SF Symbols as vectors),
  **stickers** (Fluent Emoji: 3D clay, cartoon, flat, line).
- **Video and audio** with cut, trim, speed, split at playhead, ripple delete and transitions; record voice from the microphone.
  A button on each cut between back-to-back clips adds a transition in one click (a real crossfade, like CapCut).
- **HTML/CSS layers** (animated web content rendered frame by frame) and **3D objects** with three.js (editable code, AI-generated).
- **Groups**, parenting, masks (clip to the layer below), blend modes.

### Animation
- Keyframes on every property, easing presets and a graph editor; copy/paste keyframes.
- Anchor point: 3×3 pivot grid and a draggable pivot on the canvas.
- 3D tilt (rotate X/Y with perspective), extrude, long shadow, skew, scale X/Y.
- Animation presets and idle motion effects.

### Effects
Blur, glow, shadows, RGB split, glitch, shine, halftone, gradient overlay, kaleidoscope, colour filters and more
(Core Image), browsable in the effect browser.

### Timeline
Property rows, keyframe selection (click, shift-click, box) with move/ease/delete, layer switches, clip menu,
a work area with loop and export, and auto-follow of the playhead while playing. Drag the playhead anywhere along its line
or click empty space to jump; click a selected key again to delete it; right-click a property or layer to turn its animation off.

### AI (Claude)
- **Animation mode**: describe an animation, the AI builds the layers.
- **Story mode**: a narrated story or infographic video, with voice-over and captions. Scenes vary on purpose:
  2–3 of them are full-frame three.js worlds with a camera move (dolly, orbit, crane, fly-through), the rest alternate
  between charts, maps, photos and characters.
- **Narration voice** (story mode → *Suara narasi*): the macOS voice (offline, default) or one of 8 **Gemini TTS** voices.
  Gemini needs a free API key from [aistudio.google.com](https://aistudio.google.com) (saved in the Keychain). The free tier
  has small per-minute and per-day quotas: the app waits out the per-minute limit, and if Gemini fails the whole video
  uses the macOS voice instead, with a note saying why.
- **3D**: the AI writes three.js code for clay characters and objects, or for whole 3D worlds with a moving camera.
  Full-frame 3D layers take longer to preview and export.
- **Edit mode**: the AI edits the existing project (cut, trim, speed, move, delete, text, colour, transitions, keyframes, effects).
- **Skills**: built-in design skills (motion design, infographic, code-driven infographics) plus your own `.md` files
  (AI → Skills menu → Import, or drop them in the Skills folder).
- Two ways to connect: **Claude Code** already logged in on this Mac (no API key, billed to your Claude plan),
  or an **Anthropic API key** (key icon in the AI panel). Models: Claude Opus 5.5, Claude Sonnet 5.5.

### Export
MP4 (H.264), HEVC, ProRes, GIF, PNG sequence, the current frame as PNG, or audio only (M4A); the whole project or just the work area.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| New / Open / Save / Save As | ⌘N / ⌘O / ⌘S / ⇧⌘S |
| Undo / Redo | ⌘Z / ⇧⌘Z |
| Duplicate / Delete | ⌘D / ⌫ |
| Group / Ungroup | ⌘G / ⇧⌘G |
| Bring forward / Send backward | ⌘] / ⌘[ |
| To front / To back | ⇧⌘] / ⇧⌘[ |
| Split at playhead | ⇧⌘D |
| Ripple delete | ⇧⌘⌫ |
| Cut / Copy / Paste layers | ⌘X / ⌘C / ⌘V |
| Select all / Select inverse | ⌘A / ⇧⌘A |
| Flip horizontal / vertical | ⇧H / ⇧V |
| Lock / unlock | ⇧⌘L |
| Copy / paste keyframes | ⌥⌘C / ⌥⌘V |
| Home | ⇧⌘H |

The interface is in Indonesian; it switches to English when the macOS language is English.

## Where files live

| What | Path |
|---|---|
| Anthropic and Gemini API keys | macOS Keychain (service `io.github.lshinkuro.PoniMotion`) |
| Your own AI skills | `~/Library/Application Support/PoniMotion/Skills/` |
| Media of untitled projects | `~/Library/Application Support/PoniMotion/Media/` (moved into the project on save) |
| Sticker cache, autosave | `~/Library/Application Support/PoniMotion/` |

## Build from source

Requires macOS 14 and Xcode (Swift 5.10+).

```sh
make check   # unit tests + debug build + app self-test (renders frames, checks pixels and audio)
make app     # release build → .build/PoniMotion.app
make dmg     # release build → .build/PoniMotion-<version>.dmg
make run     # release build and open the app
```

Layout:

| Path | What |
|---|---|
| `Sources/MotionCore/` | Project model, keyframes, easing, layers, effects (no UI; fully unit-tested) |
| `Sources/PoniMotion/` | The SwiftUI app: editor, canvas, timeline, inspector, AI, export |
| `Tests/MotionCoreTests/` | XCTest suite for MotionCore |
| `Resources/` | Info.plist, app icon, localisations, three.js |
| `scripts/` | `bundle.sh` (wraps the binary into an .app), `dmg.sh` (disk image), `make-icon.sh` (icon from `icon-source.png`) |

## Versioning

PoniMotion uses [semantic versioning](https://semver.org): `MAJOR.MINOR.PATCH`.

- **PATCH** (0.2.0 → 0.2.1): bug fixes and speed-ups only.
- **MINOR** (0.2.0 → 0.3.0): new features; old projects still open.
- **MAJOR** (0.x → 1.0): a breaking change, such as a project format older versions can't read. 1.0 is the first stable release.

The version lives in one place, the [`VERSION`](VERSION) file. `make app` writes it into the app's Info.plist
(`CFBundleShortVersionString` and `CFBundleVersion`, shown in PoniMotion → About), and `make dmg` puts it in the
disk image name. Builds made directly with `scripts/bundle.sh` without an argument are marked `dev`.

### Making a release

1. Bump the number in `VERSION`.
2. Add a section for it at the top of `CHANGELOG.md` (Added / Changed / Fixed).
3. `make check` must pass.
4. `make dmg` → `.build/PoniMotion-<version>.dmg`.
5. Commit, then tag: `git tag v<version>` (for example `git tag v0.2.0`).
