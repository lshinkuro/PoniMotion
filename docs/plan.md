# Motion — rencana (motion graphics 2D untuk Mac, SwiftUI)

Editor motion graphics desktop dengan fitur sekelas Alight Motion, tapi app sendiri
(nama, ikon, dan desain original). UI ikut gaya **Poni** (`../baterai-safer`).

## Gaya UI (dari Poni)

Disalin dari `baterai-safer/Sources/baterai-safer/UI.swift` (hanya komponen yang dipakai, bukan dependency):

- `Palette` + accent mint / gradient aurora, teks di atas accent pakai `Palette.onAccent`
- `TabBar` kapsul dengan sheen → dipakai untuk tab inspector (Transform / Style / Efek)
- `Card` radius 18 continuous, `Palette.hairline` sebagai garis pemisah
- Panel gelap ala `Hero` (gradient near-black) untuk area canvas & timeline
- `Motion.snap` / `Motion.ease` (hormati Reduce Motion), `tip()` untuk tombol ikon
- Bahasa: Indonesia (sumber) + English, via `id.lproj` / `en.lproj`
- `scripts/bundle.sh` → `Motion.app` (+ `dmg.sh` nanti)

```
┌──────────────────────────────────────────────────────────────────┐
│ ● ● ●   Motion   [16:9 ▾] [30fps]          [▶]  00:02.10  [Export]│
├────────────┬───────────────────────────────────┬─────────────────┤
│ LAYER      │                                   │ (Transform│Style│Efek)│
│ ▢ Persegi  │                                   │  X      ◆ 960   │
│ ◯ Lingkaran│          CANVAS (preview)         │  Y      ◇ 540   │
│ T Teks     │        drag = geser layer         │  Skala  ◇ 1.0   │
│ 🖼 Gambar   │                                   │  Rotasi ◆ 45°   │
│ [+ Tambah] │                                   │  Opasitas ◇ 100%│
├────────────┴───────────────────────────────────┴─────────────────┤
│ TIMELINE   0s      1s      2s|     3s      4s      5s             │
│ Teks       [====◆=========◆=|=================]                   │
│ Persegi        [◆==========|======◆======]   (trim in/out)        │
└──────────────────────────────────────────────────────────────────┘
◆ = ada keyframe di waktu sekarang, ◇ = belum (klik untuk tambah)
```

## Fase

### Fase 0 — Inti (sudah ada)
- `MotionCore/Track`: keyframe + interpolasi ease, auto-key, toggle key (+ test)
- `SceneView`: render komposisi di waktu t (dipakai preview & export)
- `exportMP4`: render per frame → H.264 via AVAssetWriter

### Fase 1 — Editor MVP (bisa dipakai bikin video pendek)
1. Shell app gaya Poni: 3 panel + timeline seperti sketsa di atas
2. Project: rasio (16:9, 9:16, 1:1, 4:5), fps (24/30/60), durasi, warna background
3. Layer: persegi (radius sudut), lingkaran, teks (font, ukuran, warna), gambar
4. Transform keyframe: posisi, skala, rotasi, opasitas, anchor
5. Easing per keyframe: linear, ease in, ease out, ease in-out, bounce, hold
6. Timeline: scrub, play/pause (spasi), keyframe ◆ bisa diklik/digeser, trim in/out layer, urutan layer drag
7. Edit: undo/redo, duplikat, hapus, drag layer di canvas
8. Simpan/buka project `.motion` (JSON + folder aset)
9. Export MP4 dengan progress

### Fase 2 — Media
- Layer video (frame dari AVAssetImageGenerator / AVPlayerItemVideoOutput)
- Audio track + waveform di timeline, ikut ter-export
- Split clip, kecepatan (speed), loop

### Fase 3 — Efek & compositing (Core Image)
- Blur, glow, shadow, stroke, color adjust (brightness/contrast/saturation/hue)
- Chroma key, blending mode, mask (layer sebagai mask), motion blur
- Semua parameter efek bisa di-keyframe

### Fase 4 — Lanjutan
- Graph editor (kurva bezier custom), grouping + parenting
- Gambar vektor (pen tool), kamera 2D (pan/zoom)
- Preset animasi (fade in, pop, slide, typewriter), template
- Export GIF, PNG sequence, ProRes 4444 (transparan)

## Teknis
- Swift Package (seperti Poni), macOS 14+, `@Observable`, tanpa dependency pihak ketiga
- `MotionCore` (model, keyframe, easing — dites) terpisah dari `MotionApp` (UI, render, export)
- Setiap fase ditutup dengan `swift test` hijau + build `.app` yang bisa dibuka

## Di luar scope
- 3D, kolaborasi/cloud, akun, App Store (bisa nyusul seperti Poni Lite)
