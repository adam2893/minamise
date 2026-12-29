# Minamise — Progress Report

**Last updated:** 18 Oct 2026  
**Project:** `/Users/Adam/Documents/ffmpeg-ios`  
**Canonical status:** see [STATUS.md](STATUS.md)

| Field | Value |
|-------|--------|
| Target | iOS 18+, Swift 5.9+, SwiftUI, MVVM |
| Tests | **136** unit tests (`MinamiseTests`) |
| Marketing version | **1.21.0** (`project.yml`) |
| Latest TestFlight | **1.20.0 (36)** — 1.21.0 blocked by GitHub Actions billing |
| CI | Unit tests on push/PR (`.github/workflows/ci.yml`) |
| App Review | **1.0.0 submitted** |
| Next major feature | **Ship 1.21.0** after restoring GitHub Actions billing |

---

## Architecture (current)

| Component | Role |
|-----------|------|
| **HardwareEncoder** | `AVAssetReader` → `AVAssetWriter` (VideoToolbox) for H.264/HEVC. Copies source `AVMetadataItem`s when strip is off. |
| **FFmpegEngine** | Vendored FFmpegKit: AV1 (`libaom-av1`), audio (MP3/Opus/FLAC), strip-only stream copy. Session-scoped cancel. |
| **ImageIOTranscoder** | Stills + RAW/ProRAW → JPEG/PNG/HEIC. **Preserves EXIF/GPS** unless strip on (`CGImageDestinationAddImageFromSource`). |
| **MediaEncoderProtocol** | `encode` → `AsyncStream<EncodingProgress>` + `cancel()`; typed `EncodingPhase`. |
| **MinamiseViewModel** | Import, batch queue, multi-output, destinations, tips-adjacent UX state. |
| **ContentView** | Native `Form` / `NavigationStack` (HIG). |
| **MinamiseShare** | Share extension → App Group inbox → `minamise://import`. |
| **PhotoLibraryProbe** | 1.1 spike helpers (not user-facing yet). |
| **LibraryCleaner (1.1)** | PhotoKit scan, candidate list, selection, HEVC/HEIC staging + save, opt-in delete, localized UI. |
| **Shortcuts (1.2)** | `MinamiseFileIntent` + App Shortcuts action; shared `MediaEngineFactory`. |
| **Share import (1.3)** | App Group manifest array, legacy fallback, batch merge, queue append. |
| **Saving (1.4)** | Persisted save destination; Photos auto-save or Files exporter; system remembers last folder. |
| **HDR (1.5)** | Format-description detection; profile warning; strip-only path preserves HDR. |
| **Language (1.6)** | About → Language writes `AppleLanguages`; applies on next launch; Settings stays in sync. |
| **ETA + notice (1.7)** | Wall-clock ETA + encoder speed in the action bar; local completion banner when the app is in the background. |
| **HDR warnings (1.8)** | Library checks selected videos before encoding; Shortcut asks for confirmation; both explain SDR flattening. |
| **Savings (1.9)** | GroupBox dashboard with a linear Gauge (saved ÷ processed input) and LabeledContent rows. |
| **Queue rows (1.10)** | Swipe-to-delete, result-byte delta beside the source size, per-row progress and status glyphs. |
| **Before/After (1.11)** | Material knob with arrows + first-run drag hint; material labels kept. |
| **Empty states (1.12)** | Library uses ContentUnavailableView before first scan and after an empty scan, with Scan Now/Again. |
| **Toolbar (1.13)** | One About icon; Appearance moved into About with the same persisted setting. |
| **Motion (1.14)** | `subtleAnimation` modifier: snappy transitions for queue/progress, disabled by Reduce Motion. |
| **iPad (1.15)** | `readableWidth` keeps main forms at a 720 pt centered column. |
| **Accessibility (1.16)** | `AccessibilityUITests`: XCUITest audit (filtered advisories) + Accessibility XXXL hittability check. |
| **Localization (1.17)** | Key parity, non-empty values, printf-specifier parity; per-locale main-screen UI snapshots. |
| **German (1.18)** | `de.lproj` (348 keys), picker entry, parity tests and snapshot language list. |
| **Italian (1.19)** | `it.lproj` (348 keys), picker entry, parity tests and snapshot language list. |
| **Turkish (1.20)** | `tr.lproj` (348 keys), picker entry, parity tests and snapshot language list. |
| **Russian (1.21)** | `ru.lproj` (348 keys), picker entry, parity tests and snapshot language list — committed, upload pending. |
| **Vendor/** | LGPL FFmpegKit xcframeworks (not CocoaPods). |

### Video

| Profile | Codec | Engine | Container |
|---------|-------|--------|-----------|
| High Efficiency | HEVC | HardwareEncoder | .mp4 |
| Max Compatibility | H.264 | HardwareEncoder | .mp4 |
| Experimental (AV1) | AV1 | FFmpegEngine | .mp4 |
| Make GIF | palette | FFmpegEngine (in-filter) | .gif |

### Image

| Profile | Notes |
|---------|--------|
| Convert to JPEG / PNG / HEIC | ImageIO; RAW/DNG detected as image |
| Strip Metadata Only | Universal tool |

### Audio

| Profile | Engine |
|---------|--------|
| Extract MP3 / M4A / WAV | FFmpegKit |
| Convert MP3 / OGG(Opus) / FLAC | FFmpegKit |

---

## Release history (engineering)

| Version | Highlights |
|---------|------------|
| **1.0.0** | First App Review submission — full 1.0 feature set |
| **1.0.1** | RAW/ProRAW treated as images; convert profiles in picker; share extension RAW types |
| **1.0.2** | Fix: metadata no longer always stripped on image convert; video metadata copy when strip off |
| **1.0.3** | UI polish (Options screen, sticky action bar, thumbnails), 8-language localization, iOS 18 minimum, GIF estimate fix |
| **1.1.0** | Library Cleaner (Photos scan, select, balanced HEVC/HEIC, save new assets, opt-in delete), fully localized |
| **1.2.0** | Shortcuts / App Intents “Minamise File” action: preset, trim, strip metadata; returns a file |
| **1.3.0** | Share extension accepts up to 10 items; pending batches merge and append to the queue |
| **1.4.0** | Save destination setting (Match Source / Photos / Files); auto-save to Photos |
| **1.5.0** | HDR10 / HLG / Dolby Vision detection and SDR-flattening warning; strip-only preserves HDR |
| **1.6.0** | In-app language picker for all nine localizations; system per-app language remains authoritative |
| **1.7.0** | ETA + speed during encodes; local completion notification for background finishes |
| **1.8.0** | HDR warnings in Library Cleaner (pre-encode) and Shortcuts (confirmation dialog) |
| **1.9.0** | Savings dashboard rebuilt as a GroupBox with Gauge + LabeledContent rows |
| **1.10.0** | Queue rows: swipe-to-delete plus saved/lost size delta |
| **1.11.0** | Before/After draggable knob and one-time compare hint |
| **1.12.0** | Library empty states with ContentUnavailableView and inline scan actions |
| **1.13.0** | Toolbar simplified to About; Appearance picker lives in About |
| **1.14.0** | Reduce Motion aware queue and progress transitions |
| **1.15.0** | iPad readable-width column for main forms |
| **1.16.0** | Accessibility UI audit and large-text smoke test |
| **1.17.0** | Localization key/format parity tests and per-locale UI snapshots |
| **1.18.0** | German UI localization (10 shipped languages including English) |
| **1.19.0** | Italian UI localization (11 shipped languages including English) |
| **1.20.0** | Turkish UI localization (12 shipped languages including English) |
| **1.21.0** | Russian UI localization (13 languages including English) — **not yet uploaded**; GitHub Actions billing blocked |

### Notable fixes (lifetime)

- Hardware path for H.264/HEVC (not FFmpeg videotoolbox software melt)
- ImageIO for stills (not FFmpeg zlib/PNG-disabled build)
- Session-scoped FFmpeg cancel only
- `stripMetadata` wired for FFmpeg flags + HW + ImageIO
- TestFlight build sync from ASC (`latest_testflight_build_number`)
- CI on Xcode 26 for ASC SDK requirement

---

## Store / localization

- **Text locales:** en-US, en-AU, ja, zh-Hans, ko, th, id, pt-BR, fr-FR, es-ES  
- **Screenshots:** en-US + en-AU (iPhone 6.9" + iPad 13"); do **not** duplicate PNGs per language  
- **Upload:** `fastlane upload_metadata` (text); screenshots via `upload_screenshots` sparingly  
- **Tips IAP:** three consumables, READY_TO_SUBMIT  

---

## 1.1 status

| Artifact | State |
|----------|--------|
| Product/eng spec | `docs/SPEC_1.1_LIBRARY_CLEANER.md` — draft ready to build |
| API spike notes | `docs/SPIKE_PHOTOS_LIBRARY.md` |
| Probe code | `Minamise/Library/PhotoLibraryProbe.swift` |
| UI / scanner | Shipped in 1.1.0 (build 16) |
| Device spike checklist | Open (physical device) |

---

## Open engineering backlog

**P0 — device QA**  
- Library Cleaner: video save, delete originals, limited-library picker  
- Shortcuts action, multi-item share, Photos auto-save prompt, HDR warning on a real HDR file

**P1 — next features**  
- ETA + completion local notification for long encodes  
- HDR warning in Library Cleaner + Shortcuts

**P2**  
- de/it/tr/ru locales; per-locale snapshot tests  
- Accessibility audit (VoiceOver, Dynamic Type, Reduce Motion)  
- SVT-AV1 encoder (vendor rebuild); iOS 26 visual QA  

---

## How to verify locally

```bash
xcodegen generate
xcodebuild test -project Minamise.xcodeproj -scheme Minamise \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' -only-testing:MinamiseTests
```

Binary distribution: **GitHub Actions → TestFlight** only (see `docs/GITHUB_ACTIONS.md`).
