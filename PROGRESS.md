# Minamise — Progress Report

**Date:** 2026-07-17 (P0 + P1 + P2)  
**Project:** /Users/Adam/Documents/ffmpeg-ios  
**Target:** iOS 17+, Swift 5.9, SwiftUI, MVVM  
**Tests:** 29 unit tests passing (`MinamiseTests` on iPhone 16 Pro sim)

---

## Architecture

- **HardwareEncoder** — Native `AVAssetReader` → `AVAssetWriter` for H.264/HEVC. No FFmpeg. Cooperative cancel, LPCM→AAC audio, orientation via `preferredTransform`.
- **FFmpegEngine** — Vendored FFmpegKit for AV1, audio (MP3 / OGG·Opus / FLAC), images via UIImage+ImageIO. Session-scoped cancel only.
- **MediaEncoderProtocol** — `encode` → `AsyncStream<EncodingProgress>` + `cancel()`. Progress carries typed `EncodingPhase`.
- **MinamiseViewModel** — `@MainActor` ObservableObject. File/Photos import, encode orchestration, auto-save, holds `activeEngine` for cancel.
- **ContentView** — Native SwiftUI `Form` + `NavigationStack`. HIG-native (no neon/glass).
- **AboutView** — Proprietary app copyright + minimal FFmpegKit LGPL third-party notice.

### Video encoding

| Profile | Codec | Engine | Container | Photos-compatible |
|---|---|---|---|---|
| High Efficiency | HEVC | HardwareEncoder | .mp4 | ✅ hvc1 via AVAssetWriter |
| Max Compatibility | H.264 | HardwareEncoder | .mp4 | ✅ avc1 via AVAssetWriter |
| Experimental (AV1) | AV1 | FFmpegEngine (libaom-av1) | .mp4 | ❌ Software-only; UI battery warning |

### Image conversion (UIImage+ImageIO, no FFmpeg)

| Profile | Format |
|---|---|
| Convert to PNG | .png |
| Convert to JPEG | .jpg |
| Convert to HEIC | .heic |

### Audio

| Profile | Codec | Engine | Extension |
|---|---|---|---|
| Extract Audio (MP3) | libmp3lame | FFmpegKit | .mp3 |
| Convert to OGG (Opus) | libopus | FFmpegKit | .ogg |
| Convert to FLAC | flac | FFmpegKit | .flac |
| Convert to MP3 | libmp3lame | FFmpegKit | .mp3 |

---

## FFmpeg / Vendor

- **Integration:** vendored xcframeworks in `Vendor/` (not CocoaPods).
- **Linked in:** `project.yml` (xcodegen).
- **Codecs present (nm-verified 2026-07-17):** libaom-av1, libmp3lame, libopus, flac.
- **Docs:** `Vendor/README.md` (status), `Vendor/BUILD.md` (rebuild).
- **Not in FFmpeg path:** H.264/HEVC (HardwareEncoder), images (ImageIO), libvorbis (unbuildable → Opus).

---

## Files

| File | Status |
|---|---|
| MediaEncoderProtocol.swift | ✅ Protocol + `EncodingPhase` / `EncodingResult` / `cancel()` |
| EncodingProfile.swift | ✅ 10 presets, quality slider gating, `stripMetadata` |
| HardwareEncoder.swift | ✅ Orientation fix, LPCM audio, cancel, even dims, start checks |
| FFmpegEngine.swift | ✅ Session cancel, strip metadata flags, ImageIO path |
| MediaImporter.swift | ✅ Security-scoped stage, file-based Photos import, cleanup |
| MinamiseViewModel.swift | ✅ MVVM, activeEngine cancel, typed phase handling |
| ContentView.swift | ✅ HIG-native UI, AV1 warning, About |
| MinamiseApp.swift | ✅ `@main` |
| AppInfo.swift | ✅ Proprietary copyright + FFmpegKit LGPL notice |
| EncodeLifecycle.swift | ✅ Idle timer + background task during encode |
| MinamiseTests/* | ✅ 29 unit tests (profile, commands, media type, progress) |

---

## Bugs Fixed

| # | Bug | Status |
|---|---|---|
| B1 | "Convert to MP3" output Opus, not MP3 | ✅ libmp3lame |
| B2 | OGG bitrate 0k at "Highest Quality" | ✅ Opus 24–256k |
| B3 | OGG mislabeled "Vorbis" | ✅ "OGG (Opus)" |
| B4 | HEIC quality slider ~9% range | ✅ crfRange 0…100 |
| B5 | FLAC slider semantics | ✅ Verified + comments |
| B6 | replaceOriginal + Photos deleted resultURL | ✅ `keepFile` |
| B7 | `FFmpegKit.cancel()` killed all sessions | ✅ Session-id cancel only |
| B8 | probeDurationSeconds semaphore deadlock | ✅ async `AVAsset.load` |
| B9 | Extract Audio dead quality slider | ✅ `hasQualitySlider` |
| B10 | Audio files showed Extract Audio | ✅ Filtered in UI |
| B11 | estimateSize division by zero | ✅ Guard range |
| B12 | HardwareEncoder used FFmpeg videotoolbox | ✅ Native AVAssetWriter |
| B13 | extractAudio unplayable in VLC | ✅ MP3 via lame |
| B14 | HEVC Photos error 3302 | ✅ hvc1 via AVAssetWriter |
| B15 | Hardware orientation double-applied transform | ✅ naturalSize + transform only (P0) |
| B16 | Hardware audio used compressed samples for AAC writer | ✅ LPCM reader settings (P0) |
| B17 | Cancel only stopped UI Task, not encoder | ✅ `cancel()` + activeEngine (P0) |
| B18 | `stripMetadata` toggle was UI-only | ✅ FFmpeg flags + HW metadata clear (P0) |
| B19 | Photos import via `Data.self` failed on large videos | ✅ FileRepresentation staging (P1) |
| B20 | Success/failure detected via `"Error:"` string prefix | ✅ `EncodingPhase` (P1) |

---

## Features / reliability

| # | Item | Status |
|---|---|---|
| M1 | `cleanupStaleFiles()` (>1h staged files) | ✅ |
| M2 | FileExporter specific UTTypes | ✅ |
| M3 | AV1 warning banner | ✅ |
| M4 | Quality section hidden when no CRF range | ✅ |
| M5 | Protocol `cancel()` + OSAllocatedUnfairLock state | ✅ P0 |
| M6 | Typed `EncodingPhase` + `EncodingResult` helpers | ✅ P1 |
| M7 | Photos file-based `Transferable` import | ✅ P1 |
| M8 | PNG quality slider hidden (`crfRange 0...0`) | ✅ P2 |
| M9 | `EncodeLifecycle` idle timer + background task | ✅ P2 |
| M10 | About: proprietary app + FFmpegKit LGPL only | ✅ |
| M11 | Unit test target + 29 tests | ✅ P2 |

---

## Known Issues / To-Do

### Follow-ups
- [ ] Unlimited background AV1 is impossible on iOS without special entitlements; keep app foregrounded for multi-hour jobs
- [ ] For App Store / static LGPL: keep `Vendor/` replaceable and FFmpegKit source link live (already in About)
- [ ] Photos cannot hold audio-only — correctly routes to fileExporter
- [ ] libvorbis unbuildable — Opus-in-OGG instead
- [ ] Image conversion progress is coarse (0 → 0.5 → 1)
- [ ] AVFoundation Sendable warnings in HW pump closures (harmless under Swift 5)
- [ ] Simulator LaunchServices / FigApplicationStateMonitor noise (harmless)

---

## Key Decisions

1. **Native AVAssetWriter for H.264/HEVC** — not FFmpeg `hevc_videotoolbox`.
2. **UIImage+ImageIO for images** — FFmpeg lacks reliable HEIC without libheif.
3. **libaom-av1 for AV1** — no iPhone hardware AV1 encode.
4. **Opus instead of Vorbis** — build + quality.
5. **MP3 via libmp3lame** — in Vendor binary.
6. **Vendored xcframeworks** — CocoaPods upstream retired / 404.
7. **Session-scoped FFmpeg cancel only** — never global `FFmpegKit.cancel()`.
8. **Orientation pattern A** — writer size = naturalSize (even), transform = preferredTransform.
9. **Photos import prefers FileRepresentation** — avoids loading multi‑GB videos into RAM as `Data`.

---

## Recent work log

### 2026-07-17 — Code audit + P0 + P1

**Audit:** Hybrid architecture sound; Vendor README was stale (claimed minimal codecs; binary has aom/lame/opus/flac).

**P0 fixed:**
1. Hardware orientation (no double transform)
2. Hardware LPCM → AAC audio path
3. Real cancel (HW pumps + FFmpeg session id + ViewModel `activeEngine`)
4. `stripMetadata` wired (FFmpeg `-map_metadata -1`, HW empty metadata, ImageIO pixel-only)

**P1 fixed:**
5. `startWriting` / `startReading` / `canAdd` checks (with P0 HardwareEncoder)
6. Even video dimensions (with P0)
7. Photos file-based import
8. Typed `EncodingPhase` (replaces string-prefix error detection)
9. `import AVFoundation` in ViewModel (with P0)

**Docs:** `PROGRESS.md`, `Vendor/README.md`, `Vendor/BUILD.md` aligned with binary + code.

### 2026-07-17 — P2

**P2 fixed:**
1. PNG quality slider hidden (lossless; no UIImage compression knob)
2. `EncodeLifecycle` — disable idle timer + `beginBackgroundTask` for long encodes
3. About notices refined; later switched app to **proprietary** (FFmpegKit LGPL notice retained)
4. Unit tests: 29 passed (`EncodingProfile`, `FFmpegEngine.command`, media-type detect, `EncodingProgress`/`EncodingResult`)

**Project:** `xcodegen` regenerates `Minamise` + `MinamiseTests` from `project.yml`.

### License model (current)

| Component | License |
|---|---|
| Minamise app code | Proprietary — all rights reserved |
| FFmpegKit / FFmpeg in `Vendor/` | LGPL-3.0 — notice + library source link required |

### Monetization

- **All features free** — no paywalls, no tip-gated codecs/profiles.
- **Optional tips** via StoreKit 2 consumable IAPs (`TipStore` + `SupportView`).
- Product IDs: `com.adamnewbold.minamise.tip.{small,medium,large}`.
- Local testing: `Configuration.storekit` (scheme run config).
- App Store Connect: create matching **Consumable** IAPs before release.

### Share Extension

- Target: `MinamiseShare` (embedded in app).
- Appears in system share sheet for **images / movies / files** (Photos, Files).
- Copies media into App Group `group.com.adamnewbold.minamise` inbox, opens `minamise://import`.
- Main app stages file into Documents and loads the normal encode UI.
- **Does not** download from social URLs (X/IG/TikTok).

### Batch + strip-only

- Multi-select Files + Photos (up to 50).
- Sequential queue (`BatchJob`) with per-item status and overall progress.
- Profile **Strip Metadata Only** — stream-copy (A/V) or ImageIO rewrite (stills); no quality slider.
- Advanced **Strip Metadata** still applies during compress presets.
- Mixed-type batches default to strip-only; compress profiles require homogeneous media.
- Replace Original disabled for multi-item batches.
