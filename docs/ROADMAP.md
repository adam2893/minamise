# Minamise — Roadmap / TODO

**Updated:** 18 Oct 2026  
**Canonical status:** [STATUS.md](../STATUS.md) · **1.1 spec:** [SPEC_1.1_LIBRARY_CLEANER.md](SPEC_1.1_LIBRARY_CLEANER.md)

Guiding rules: free, on-device, no accounts or analytics, native SwiftUI, iOS 18 target,
vendor binaries stay LGPL-relinkable. Measure every performance item on a physical device
and record thermal state — simulator numbers are not useful.

---

## Now — 1.1 Library Cleaner (shipped to TestFlight)

- [x] Photos auth (full / limited) and system picker fallback
- [x] Fast resource scan with size estimates (see PhotoLibraryProbe spike)
- [x] Candidate list: large / inefficient items, select + review
- [x] Encode selected items with existing engines; save **new** assets
- [x] Optional delete originals — default off, explicit confirmation
- [x] Foreground queue + cancel; no silent full-library rewrite
- [x] Scanner heuristics, candidate model, auth + scan view model
- [x] Library tab UI (auth, scan, filters, candidate list, selection) — enabled in Release
- [x] Limited-library picker (Select More Photos…)
- [x] Staging + save-new-assets (balanced HEVC/HEIC, originals untouched)
- [x] Opt-in delete originals with confirmation dialog
- [x] Localized in all 8 app locales; singular/plural item count
- [ ] Device QA: video save, delete originals, limited-library picker
- [x] Ship 1.1.0 to TestFlight
- [ ] Review-safe resource size: adopt `PHAssetResource.dataSize` when the iOS 27 SDK is available; current fast scan keeps the existing KVC probe (already present in 1.0)

## Next — small, high leverage

- [x] **Shortcuts / App Intents**: "Minamise File" action with preset, trim, strip metadata; returns a file for Shortcuts to save — shipped in 1.2.0 (17)
- [x] **ETA + completion notification** for long encodes (local notification only) — shipped in 1.7.0 (23)
- [x] **Share extension**: accepts up to 10 items; pending batches merge and append to the queue — shipped in 1.3.0 (18)
- [x] **Default save destination**: Match Source / Photos / Files; auto-save to Photos; Files uses the system’s remembered folder — shipped in 1.4.0 (19)
- [x] **HDR policy**: detect HDR10 / HLG / Dolby Vision and warn before SDR re-encode; Strip Metadata Only preserves the original — shipped in 1.5.0 (20)
- [x] HDR warning in Library Cleaner + Shortcuts (follow-up) — shipped in 1.8.0 (24)
- [x] **de** locale — shipped in 1.18.0 (34)
- [x] **it** locale — shipped in 1.19.0 (35)
- [x] **tr** locale — shipped in 1.20.0 (36)
- [x] **ru** locale — implemented in 1.21.0; TestFlight upload blocked by GitHub Actions billing
- [x] Per-locale screenshot snapshots so truncation is caught before shipping — attached by `LocalizationSnapshotUITests` in 1.17.0 (33)
- [x] **In-app language picker** (About → Language) writes `AppleLanguages`; system per-app language stays in sync — shipped in 1.6.0 (22)

## UI polish — native, no custom chrome

The rule stays: standard SwiftUI components, semantic colors, system font. "Nicer" comes from
hierarchy, thumbnails, and motion — not gradients, glass cards, or a custom tab bar.

- [x] **Sticky bottom action bar** (`.safeAreaInset`) with Start/Cancel + compact progress
- [x] **Media thumbnails** in source + queue rows (ImageIO / AVAssetImageGenerator + cache)
- [x] **Progressive disclosure**: move Destination, Target Size, Multi-Output, Presets, Advanced into an Options screen
- [x] **Savings summary** as a `GroupBox` with a `Gauge` and `LabeledContent` rows — shipped in 1.9.0 (25)
- [x] **Progress**: ETA + speed, `.monospacedDigit()`, `.contentTransition(.numericText())`
- [x] **Queue rows**: swipe-to-delete, status symbols, per-row progress and size delta — shipped in 1.10.0 (26)
- [x] **Simplify the toolbar** to one menu (About + Appearance) or move Appearance into About — moved into About in 1.13.0 (29)
- [x] **Before/After**: draggable knob with a symbol + a one-time hint; keep the material labels — shipped in 1.11.0 (27)
- [x] **Subtle motion** for queue/progress updates, respecting Reduce Motion — shipped in 1.14.0 (30)
- [x] **Empty states** with `ContentUnavailableView` where a section has nothing to show — shipped in 1.12.0 (28)
- [x] **iPad check**: constrain the Form width or reconsider layout if it feels stretched — readable 720 pt column in 1.15.0 (31)
- [ ] Refresh App Store screenshots after the polish pass

## Performance backlog

### AV1 (software)
- [ ] **SVT-AV1 — requested (priority)**
  - [ ] Rebuild Vendor xcframeworks with \`--enable-libsvtav1\` (keep libaom as fallback)
  - [ ] Verify \`ff_libsvtav1_encoder\` and update the Vendor codec table
  - [ ] Route the AV1 profile to \`libsvtav1\` (\`-preset\` / \`-crf\`); keep libaom as fallback
  - [ ] Benchmark 1080p30 on device: speed, quality, thermal
  - [ ] Recheck the LGPL notice (SVT-AV1 itself is BSD-3)
- [ ] Tune libaom: `-cpu-used`, `-tiles`, `-threads`, `-lag-in-frames`; expose a "Faster" option
- [ ] Keep two-pass only for Target Size; one-pass CRF for normal use (already)
- [ ] Hardware AV1 decode (`-hwaccel videotoolbox`) spike — decode only; iPhones have no AV1 encode

### H.264 / HEVC (already VideoToolbox hardware)
- [ ] **Audio passthrough**: copy compressed AAC instead of LPCM → AAC re-encode
- [ ] **Smart passthrough**: if source codec/bitrate already meets the target, stream-copy instead of re-encode
- [ ] Benchmark concurrency: overlap audio/image jobs with video; only run 2 video jobs if measured faster
- [ ] Thermal-aware scheduling: reduce concurrency on `.serious` / `.critical`
- [ ] Benchmark reader-side scaling vs current writer-side scaling
- [ ] Consider `AVVideoAllowFrameReorderingKey = false` as an optional speed/quality trade
- [ ] Drop `+faststart` for local outputs (relocate moov only on export if needed)

### Audio / images / GIF
- [ ] **Codec passthrough** for extract/convert when codec + container already match (AAC→M4A, MP3→MP3)
- [ ] GIF: `stats_mode=diff`, lower fps / palette work only when needed; benchmark
- [ ] RAW images: downsample during decode; avoid full-size intermediate buffers
- [ ] Set `-threads 0` explicitly for software audio encoders

## Engineering

- [x] `ci.yml`: run the 107 unit tests on push/PR
- [x] Localization key-coverage test + one snapshot per locale — shipped in 1.17.0 (33)
- [x] Accessibility audit (VoiceOver, Dynamic Type, Reduce Motion) in UI tests — audited + XXXL smoke test in 1.16.0 (32)
- [ ] Swift 6 language-mode readiness without raising the iOS 18 target
- [ ] iOS 26 visual QA + refreshed App Store screenshots (system design is already inherited; no custom glass)
- [ ] Instruments signposts around decode / encode / mux; baseline table per codec + device

## Not doing

- Accounts, cloud processing, analytics SDKs, or a paywall
- A custom design system (system components + Liquid Glass come free with the iOS 26 SDK)
- A codec checklist for its own sake
- Silent/unattended full-library rewrite

## Vendor facts

Current `Vendor/libavcodec` includes **libaom-av1, libvpx-vp9, libmp3lame, libopus, FLAC**.
It does **not** include libsvtav1, x264, or x265. Rebuilding the xcframeworks takes ~60 minutes;
see [Vendor/BUILD.md](../Vendor/BUILD.md).
