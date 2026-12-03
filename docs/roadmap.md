# PoniMotion Roadmap (merged with PLAN.md "Kinetik")

Merges the current state of PoniMotion (Phases 1–2 done) with the PLAN.md the user sent on 2026-12-03.
✅ = done · 🟡 = partly done · ❌ = not yet. Priorities P0/P1/P2 follow PLAN.md.

## Differences from PLAN.md to decide on

| Topic | PLAN.md | PoniMotion now | Proposal |
|---|---|---|---|
| Platform | iOS/iPadOS first, Mac later | **macOS** (SwiftUI, Swift Package) | Stay on Mac first (the original goal); iPad once the engine is stable |
| Name | "Kinetik" (placeholder) | **PoniMotion** | Keep PoniMotion |
| Render | Custom Metal compositor | SwiftUI + Core Image (CI effects, raster cache) | Move to Metal once video layers + motion blur land (Phase 5) |
| Undo | Command pattern | Project snapshots + one undo step per gesture | Keep snapshots (simple, already tested); add per-step labels |
| File | `.kinetik` package folder + media | `.ponimotion` single JSON, images embedded, `version: 2`, Phase 1 files still open | Switch to a package folder once video/audio exist (large media) |
| Tests | Swift Testing + snapshots | XCTest (38) + `selftest` (pixel checks) | Keep; add reference-PNG snapshots |
| Monetization | StoreKit 2, paywall | – | Out of scope until there's an App Store plan |

PLAN.md mentions some new API names (WWDC26 Document API `WritableDocument`, `visibilityPriority`, `BGContinuedProcessingTask`). They haven't been checked against the installed SDK, so check them before use.

## Feature status

### 3.1 Project & canvas
| Feature | P | Status |
|---|---|---|
| Ratios 9:16, 16:9, 1:1, 4:5 | P0 | ✅ |
| 21:9, custom, 720p–4K resolution | P0 | ❌ |
| fps 24/30/60 | P0 | ✅ (25/50 ❌) |
| Solid background | P0 | ✅ · gradient/transparent ❌ |
| Duration | P0 | ✅ · loop region ❌ |
| Project list + thumbnails, duplicate, rename | P0 | ❌ (only Open/Save) |
| Autosave & recovery | P0 | 🟡 unsaved-changes prompt, no autosave yet |
| Templates, shareable package, guides/grid/safe area | P1 | ❌ |

### 3.2 Layer types
| Layer | P | Status |
|---|---|---|
| Video | P0 | ❌ |
| Image | P0 | ✅ PNG/JPG/HEIC (GIF ❌) |
| Audio | P0 | ❌ |
| Text | P0 | ✅ installed fonts · TTF/OTF import ❌ |
| Shapes: rect, ellipse, polygon, star, line | P0 | ✅ |
| Free bezier path / pen | P0 | ❌ |
| Group (nested, effects at group level) | P0 | ❌ |
| Solid/gradient | P0 | ✅ via rectangle + gradient |
| Parenting | P1 | ✅ (null layer ❌) |
| Camera, adjustment layer, freehand | P1 | ❌ |

### 3.3 Transform & properties
| Feature | Status |
|---|---|
| Position X/Y, uniform scale, 2D rotation, anchor, opacity | ✅ |
| Z, separate X/Y scale, 3D rotation, flip, crop | ❌ |
| Corner radius, solid/linear/radial fill, stroke width + color | ✅ |
| Stroke dash/cap/join, inner shadow | ❌ |
| **Color keyframes** | ❌ (only numbers can be keyframed) |
| Drag on canvas | ✅ · resize/rotate handles, snap to guides ❌ |

### 3.4 Keyframes & animation
| Feature | P | Status |
|---|---|---|
| ◆ on every property, linear/hold/bezier | P0 | ✅ |
| Presets ease/back/bounce/elastic | P0 | ✅ (expo ❌) |
| Value graph editor + bezier handles | P0 | ✅ · speed graph ❌ |
| Copy/paste keyframes | P0 | 🟡 same layer/another layer at the playhead; across properties ❌ |
| Select many keys, scale timing | P1 | ❌ |
| Motion path on the canvas | P1 | ❌ |
| In/out presets (fade, slide, pop, spin, bounce, typewriter) | P1 | ✅ · loop presets ❌ |
| Wiggle | P1 | ✅ |
| Expressions, audio-reactive | P2 | ❌ |

### 3.5 Effects (24 done; target v1.0 = 40)
| Category | Done | Not yet |
|---|---|---|
| Blur | Gaussian, directional, zoom, sharpen | Lens blur |
| Motion | Wiggle | **Velocity motion blur**, shake/swing presets |
| Stylize | Glow, drop shadow, outline, pixelate, vignette, noise, edges, posterize | Neon, halftone |
| Distort | Twirl, bulge | Wave, mirror, kaleidoscope, displacement |
| Glitch | – | **RGB split, chromatic aberration, scanline, block glitch, VHS** |
| Color | Brightness/contrast, hue/sat, exposure, vibrance, tint, B&W, invert, threshold | Curves, levels, LUT .cube, gradient map |
| Keying | Chroma key | Luma key, spill suppression |
| Transition / Time / Generate | – | Fade/wipe/zoom transitions, echo/trail, light leak, particles |
| Effect browser with preview | – | ❌ (currently a text menu) |

### 3.6 Compositing
| Feature | Status |
|---|---|
| 12 blend modes | ✅ · subtract, hue, saturation, color, luminosity ❌ |
| Clip to layer below | ✅ |
| Shape mask, alpha/luma matte, inverted, feather, track matte | ❌ |

### 3.7 Text
✅ font, size, tracking, alignment, gradient, stroke (approximated), shadow (effect), typewriter
❌ line height, TTF/OTF import, **per-character/word animators**, wave/bounce text, text on path, auto caption

### 3.8 Timeline
✅ multi-layer, trim, split, duplicate, delete, reorder (layer list), draggable keyframes
❌ **zoom/horizontal scroll**, **snap** (playhead/keyframe/marker), speed, speed ramp, reverse, freeze, markers/beats, **◀ ▶ frame stepping**, low-res preview while scrubbing, drag a clip to shift it in time

### 3.9 Audio · 3.10 AI
❌ all of it (volume/fade, waveform, voice-over, beat detection, background removal, tracking, captions, stabilization)

### 3.11 Export
✅ MP4 H.264 at project resolution, progress + cancel
❌ HEVC, resolution/bitrate options, GIF, PNG sequence, alpha video (HEVC alpha / ProRes 4444), single frame, audio, share sheet

### 3.12 UX
✅ undo/redo (200, one step per gesture), keyboard shortcuts, layer hide, reorder, Inspector, ID/EN, flexible layout (dividers, toggles, presets)
❌ lock, solo, label colors, rename in the list, light mode, onboarding/sample project, VoiceOver check

## Proposed next phases

| Phase | Contents | Why this order |
|---|---|---|
| **3: UI overhaul** | Project home (grid + thumbnails, templates, autosave), canvas handles (resize/rotate, snap, guides/safe area), timeline zoom + horizontal scroll + snap + ◀▶ + clip drag, grid effect browser with previews, lock/solo/label colors, light mode | The user isn't happy with the current look; this is what gets touched every minute |
| **4: Media** | Video & audio layers (trim, speed, reverse, volume), waveform, project package folder, export HEVC/resolution/GIF/PNG sequence/alpha/single frame | Core Alight Motion feature (P0) |
| **5: Metal engine** | Metal compositor, velocity motion blur, masks/mattes/feather, group & adjustment layers, separate X/Y scale, 3D/camera | Needed once video + many layers have to stay at 60 fps |
| **6: Text & effects to 40** | Per-character animators, wave text, line height, font import, glitch pack, curves/levels/LUT, transitions, echo, color keyframes, motion path | Content / reaching parity |
| **7: Extras** | AI on-device, beat detection, expressions, iPad version, App Store + StoreKit (if wanted) | Differentiators |
