# PoniMotion Phase 4 — Media (video & audio) + Export Implementation Plan

> superpowers:executing-plans (Native). Running because the user said "kerjakan semuanya".

**Goal:** Video and audio layers like Alight Motion (trim, speed, reverse, volume with keyframes, extract audio), waveforms on the timeline, a project package folder for media, and complete export options.

**Architecture:** The model stays in `MotionCore` (media fields + source-time mapping, tested). Media is copied into `media/` inside a `.ponimotion` **package folder** (`project.json` + `media/`); old single-JSON `.ponimotion` files still open. Video frames come from `AVAssetImageGenerator` into a cache (preview: tolerance ±½ frame, export: exact). Preview audio uses one `AVPlayer` per audio layer, synced on play. Export mixes audio with `AVMutableComposition` + `AVAudioMix`, read via `AVAssetReaderAudioMixOutput` into the same writer as the video.

**Spec:** `docs/roadmap.md` Phase 4 + PLAN.md §3.2 (video/audio P0), §3.9, §3.11.

## Global Constraints
- Phase 1–3 files must still open; the new format = package folder (UTType conforms to `com.apple.package`)
- Media is never modified (non-destructive); everything is parameters
- Supported import formats: mov/mp4/m4v, mp3/m4a/wav/aac/aiff, png/jpg/heic

## Review Focus
1. Speed ≠ 1 / reverse / trim → the source time is correct at the clip's ends (no frame outside the media)
2. Saving an untitled project with media → media is copied into the package; the project can be moved to another folder and still open
3. Export with audio → A/V duration and sync match (audio isn't longer than the video)
4. A video longer than the project → clamped to the project's duration
5. Missing media (file deleted) → a "media hilang" placeholder, no crash

### Task 1: Core — media fields, source time, volume
- `LayerKind.video/.audio`; `Layer.media: String?` (file name in media/), `sourceIn`, `speed = 1`, `reversed`, `muted`, `mediaDuration`; `Prop.volume` (fallback 1)
- `Layer.sourceTime(at:)`, `Layer.maxOutPoint`; tests incl. reverse + speed + clamp

### Task 2: Package format + media store
- `Files`: save = package folder (project.json + media/ copied from the editor's media root); open = file (old) or package
- `MediaStore`: an untitled project's media root in Application Support/PoniMotion/Media/<session>; import = copy + read duration/size/hasAudio/hasVideo
- Selftest: save/open package round trip incl. media; open an old JSON file; move the package → still opens

### Task 3: Video layer + frame cache + preview audio
- Import ⌘I accepts video/audio; a video layer is sized to its source (max 1080 on the long side, fit), clamped to the project duration
- `VideoFrames` cache + prefetch on time change; SceneView draws the cached frame, or a placeholder when missing
- `AudioPreview`: AVPlayer per audio-bearing layer (video unless muted, audio), started/stopped with playback, rate = speed, volume from the track
- Selftest: a test video (generated with AVAssetWriter, 1 s red→blue) renders the right colour at t

### Task 4: Inspector & timeline for media
- Inspector "Media" card: source start, speed 0.1–10×, reverse, mute, volume (keyframeable), "Pisahkan audio" (makes an audio layer + mutes the video)
- Timeline: waveform on audio/video clips (peaks cached per file), trimming doesn't go past the media's end

### Task 5: Export options + audio mix
- Export sheet: format (MP4 H.264, MP4 HEVC, MOV ProRes 4444 transparent, GIF, PNG sequence, current frame PNG, audio M4A), resolution (50/100/200%), transparent background (alpha formats)
- Audio mix in MP4/MOV/M4A
- Selftests: export with audio (two tracks, duration ≈), GIF frame count, PNG sequence file count, single frame size, ProRes has alpha

### Task 5b: CapCut-style video editing (user request 2026-12-03)
- **Transitions** between clips: In/Out per layer (`Transition { kind, duration }`) rendered automatically (no keyframes): Fade/Cross-dissolve, Dip to black, Flash white, Slide ←→↑↓, Push, Zoom in/out, Spin, Blur, Wipe (←→ / circle), Glitch. In the timeline: a ⧓ badge between two adjacent clips, clicking it picks a transition, drag to change its duration
- **Editing**: freeze frame (split + hold), close gaps (ripple delete), crop (left/right/top/bottom, keyframeable), flip H/V
- **Filters**: one-click color presets (Hangat, Dingin, Vintage, Sinematik, B&W, Pudar, Vivid) = a combination of the existing color effects
- **Background blur fill**: a video that doesn't fit the ratio gets a blurred copy of itself behind it (a toggle on the video layer)
- Selftests: transition progress at the start/end of a clip, freeze frame, ripple delete, crop pixel

### Task 6: Localization, demo, review
