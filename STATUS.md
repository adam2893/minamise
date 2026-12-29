# Minamise — Project Status

**Last updated:** 18 Oct 2026  
**Repo:** https://github.com/adam2893/minamise (private)  
**ASC app:** `com.adamnewbold.minamise` (id `6795476404`)  
**Team:** Adam Newbold (`VAL87J8F7C`)

---

## Where we are now

| Item | Status |
|------|--------|
| **1.0.0** | **Submitted** to App Review (first public release) |
| **1.0.1** | Shipped to TestFlight earlier (RAW profile detection) |
| **1.0.2** | Earlier TestFlight build 12 (metadata preserve fix) |
| **1.0.3** | Earlier TestFlight build 15 (UI polish, localization, iOS 18 minimum) |
| **1.1.0** | Earlier TestFlight build 16 (Library Cleaner; localized) |
| **1.2.0** | Earlier TestFlight build 17 (Shortcuts / App Intents) |
| **1.3.0** | Earlier TestFlight build 18 (multi-item share) |
| **1.4.0** | Earlier TestFlight build 19 (save destination) |
| **1.5.0** | Earlier TestFlight build 20 (HDR warning) |
| **1.6.0** | Earlier TestFlight build 22 (in-app language picker) |
| **1.7.0** | Earlier TestFlight build 23 (ETA + completion notification) |
| **1.8.0** | Earlier TestFlight build 24 (HDR warnings in Library + Shortcuts) |
| **1.9.0** | Earlier TestFlight build 25 (savings Gauge dashboard) |
| **1.10.0** | Earlier TestFlight build 26 (queue row polish) |
| **1.11.0** | Earlier TestFlight build 27 (Before/After knob + hint) |
| **1.12.0** | Earlier TestFlight build 28 (empty states polish) |
| **1.13.0** | Earlier TestFlight build 29 (toolbar simplified; Appearance in About) |
| **1.14.0** | Earlier TestFlight build 30 (Reduce Motion aware transitions) |
| **1.15.0** | Earlier TestFlight build 31 (readable width on iPad) |
| **1.16.0** | Earlier TestFlight build 32 (accessibility UI audit) |
| **1.17.0** | Earlier TestFlight build 33 (localization coverage tests) |
| **1.18.0** | Earlier TestFlight build 34 (German localization) |
| **1.19.0** | Earlier TestFlight build 35 (Italian localization) |
| **1.20.0** | Earlier TestFlight build 36 (Turkish localization) |
| **1.21.0** | **Not uploaded** — Russian localization; **blocked by GitHub Actions billing** |
| Local marketing version in `project.yml` | `1.21.0` |
| Unit tests | **129** passing (`MinamiseTests`) |
| CI TestFlight | GitHub Actions `testflight.yml` (Xcode 27.2 / iOS 27 SDK) |
| CI unit tests | GitHub Actions `ci.yml` on push/PR (latest stable Xcode) |
| Local Mac upload | **Blocked** — Xcode 16.4 / iOS 18.5 SDK rejected by ASC |

### Product (1.0 feature set — shipped in binary)

- Hybrid encode: **HardwareEncoder** (H.264/HEVC) + **FFmpegEngine** (AV1, audio) + **ImageIO** (stills/RAW)
- Batch queue, multi-output, destinations, strip-metadata toggle
- Share extension → App Group inbox
- Optional tip jar (consumable IAPs; no unlocks)
- Diagnostics + MetricKit
- Native SwiftUI / HIG UI; proprietary app + FFmpegKit LGPL notice

### Store / ops

- Listing locales: `en-US`, `en-AU`, `ja`, `zh-Hans`, `ko`, `th`, `id`, `pt-BR`, `fr-FR`, `es-ES`
- Screenshots: **en-US + en-AU** only (iPhone 16 Pro Max + iPad Pro 13"); other languages are **text-only**
- Privacy / support: GitHub Pages (`adam2893.github.io/minamise/…`)
- Tips: `com.adamnewbold.minamise.tip.{small,medium,large}` — `READY_TO_SUBMIT`

### Known follow-ups (not blocking 1.0 if already in review)

- Prefer shipping **1.0.3** as first *update* after 1.0.0 approval
- IAP display polish (Small Tip name, descriptions, optional 1024 IAP image)
- Review contact phone in ASC / `fastlane/metadata/review_information/phone_number.txt`
- Device checklist for Photos spike (`docs/SPIKE_PHOTOS_LIBRARY.md`)

---

## Version map

| Marketing | Build (example) | Channel | Notes |
|-----------|-----------------|---------|--------|
| 1.0.0 | (submission binary) | App Review | First store submission |
| 1.0.1 | TF | TestFlight | RAW as image + convert profiles |
| 1.0.2 | 12 | Earlier TestFlight | Preserve EXIF/GPS when strip off; video metadata copy |
| 1.0.3 | 15 | Earlier TestFlight | Options screen, sticky action bar, thumbnails, 8-language localization, iOS 18 minimum, GIF estimate fix |
| 1.1.0 | 16 | Earlier TestFlight | Library Cleaner: scan, select, encode, save new assets, opt-in delete; localized |
| 1.2.0 | 17 | Earlier TestFlight | Shortcuts / App Intents “Minamise File” action |
| 1.3.0 | 18 | Earlier TestFlight | Share extension imports up to 10 items; queued/merged |
| 1.4.0 | 19 | Earlier TestFlight | Save destination: Match Source / Photos / Files |
| 1.5.0 | 20 | Earlier TestFlight | HDR10 / HLG / Dolby Vision detection + flattening warning |
| 1.6.0 | 22 | Earlier TestFlight | In-app language picker (system per-app language stays in sync) |
| 1.7.0 | 23 | Earlier TestFlight | ETA + speed in the action bar; local completion notification |
| 1.8.0 | 24 | Earlier TestFlight | HDR warning in Library Cleaner + Shortcuts confirmation |
| 1.9.0 | 25 | Earlier TestFlight | Savings dashboard: Gauge + LabeledContent rows |
| 1.10.0 | 26 | Earlier TestFlight | Queue rows: swipe-to-delete, per-row size delta |
| 1.11.0 | 27 | Earlier TestFlight | Before/After draggable knob + first-run hint |
| 1.12.0 | 28 | Earlier TestFlight | Library empty states with ContentUnavailableView + Scan Now |
| 1.13.0 | 29 | Earlier TestFlight | Appearance moved into About; single-icon toolbar |
| 1.14.0 | 30 | Earlier TestFlight | Subtle queue/progress motion that honours Reduce Motion |
| 1.15.0 | 31 | Earlier TestFlight | Readable 720 pt form column on iPad |
| 1.16.0 | 32 | Earlier TestFlight | XCUITest accessibility audit + Accessibility XXXL smoke test |
| 1.17.0 | 33 | Earlier TestFlight | Localization key-format parity tests + per-locale UI snapshots |
| 1.18.0 | 34 | Earlier TestFlight | German UI localization (10 languages incl. English) |
| 1.19.0 | 35 | Earlier TestFlight | Italian UI localization (11 languages incl. English) |
| 1.20.0 | 36 | Earlier TestFlight | Turkish UI localization (12 languages incl. English) |
| 1.21.0 | — | Repo only | Russian UI localization (13 languages incl. English); upload blocked by GitHub billing |

CI always bumps **build** from latest TestFlight via `latest_testflight_build_number`.

---

## Future plans

### Near term (after 1.0.0 decision)

1. Monitor App Review for 1.0.0.  
2. On **Ready for Sale**: release the 1.0 line, then submit **1.21.0** (or next version) with What’s New — after restoring GitHub Actions billing and uploading it.  
3. If still *Waiting for Review* and fixes are critical for day one: reject binary and resubmit **1.21.0** (product call).

### 1.1 — Library Cleaner (headline)

**Shipped:** 1.1.0 (build 16), localized; device QA still open.  
**Spec:** `docs/SPEC_1.1_LIBRARY_CLEANER.md`  
**Spike:** `docs/SPIKE_PHOTOS_LIBRARY.md` + `Minamise/Library/PhotoLibraryProbe.swift`

> Scan Photos → review large/inefficient items → minamise with existing engines → optional delete originals (default off).

MVP: full/limited Photos auth, fast resource scan, estimates, select → encode → save **new** assets, foreground queue.  
Not in 1.1.0: silent full-library rewrite, BGProcessing (later), Live Photo/RAW bulk by default.

### 1.2 — Shortcuts / App Intents

**Shipped:** 1.2.0 (build 17). “Minamise File” action with preset, trim, strip metadata; returns a file for Shortcuts to save.

### 1.3+ (backlog)

- BGProcessing when on power  
- In-place Photos content editing experiments  
- Live Photo / RAW bulk opt-in polish  
- Files/Downloads scanner  
- Live Activity / richer long-encode UX  
- ASO: richer screenshots, more locales as needed  

### Explicit non-goals (for now)

- Cloud processing / accounts  
- Feature paywall (tips only)  
- Promising unattended overnight full-library rewrite  

---

## Doc index

| Doc | Purpose |
|-----|---------|
| [STATUS.md](STATUS.md) | **This file** — current truth + roadmap |
| [PROGRESS.md](PROGRESS.md) | Engineering progress & architecture snapshot |
| [APP_STORE_OPTIMIZATION_PLAN.md](APP_STORE_OPTIMIZATION_PLAN.md) | ASO / listing / measurement |
| [docs/SPEC_1.1_LIBRARY_CLEANER.md](docs/SPEC_1.1_LIBRARY_CLEANER.md) | 1.1 product + eng spec |
| [docs/SPIKE_PHOTOS_LIBRARY.md](docs/SPIKE_PHOTOS_LIBRARY.md) | PhotoKit API spike |
| [docs/VERSIONING.md](docs/VERSIONING.md) | QA1827 versioning |
| [docs/GITHUB_ACTIONS.md](docs/GITHUB_ACTIONS.md) | CI TestFlight |
| [docs/SIGNING.md](docs/SIGNING.md) | Certs / profiles |
| [docs/TESTFLIGHT_AUTH.md](docs/TESTFLIGHT_AUTH.md) | ASC API key auth |
| [docs/IAP_ICON.md](docs/IAP_ICON.md) | Tip IAP images |
| [docs/PRIVACY.md](docs/PRIVACY.md) / [docs/SUPPORT.md](docs/SUPPORT.md) | Public policy sources (Pages) |
| [fastlane/metadata/README.md](fastlane/metadata/README.md) | Deliver locales & upload rules |
| [Vendor/README.md](Vendor/README.md) | FFmpegKit LGPL binaries |
| [AGENTS.md](AGENTS.md) | Agent/product constraints (founding brief) |

---

## Quick commands

```bash
# Local dev
xcodegen generate && open Minamise.xcodeproj

# Tests
xcodebuild test -project Minamise.xcodeproj -scheme Minamise \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' -only-testing:MinamiseTests

# TestFlight (cloud — required for ASC binary)
gh workflow run testflight.yml -R adam2893/minamise --ref main

# Listing text only (source .env for ASC_*)
fastlane upload_metadata
```
