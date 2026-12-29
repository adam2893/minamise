# Minamise

[![CI](https://github.com/adam2893/minamise/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/adam2893/minamise/actions/workflows/ci.yml)

Free, ad-free, **on-device** media compressor for iPhone and iPad.  
Shrink and convert video, photos, and audio — privately. Optional tips support development and never unlock features.

**App source:** proprietary  
**Bundled FFmpegKit:** LGPL-3.0 (see About in-app + `Vendor/`)

---

## Status (18 Oct 2026)

| | |
|--|--|
| **App Review** | **1.0.0 submitted** |
| **TestFlight** | **1.20.0 (build 36)** — Library Cleaner + Shortcuts with HDR warnings + multi-item share + save destination + language picker + ETA/completion notice + savings Gauge + de/it/tr, localized, iOS 18 |
| **In repo** | **1.21.0** — Russian localization; upload blocked by GitHub Actions billing |
| **Next feature** | **Restore GitHub Actions billing, then upload 1.21.0** |

Full detail: **[STATUS.md](STATUS.md)** · Engineering: **[PROGRESS.md](PROGRESS.md)**

---

## Stack

- iOS 18+ · Swift 5.9+ · SwiftUI · MVVM  
- **HardwareEncoder** — H.264 / HEVC (VideoToolbox)  
- **FFmpegEngine** — AV1, audio (vendored FFmpegKit)  
- **ImageIO** — JPEG / PNG / HEIC / RAW  
- Share extension + App Group  
- fastlane + GitHub Actions (Xcode 27.2) → TestFlight  
- Unit tests on push/PR via `.github/workflows/ci.yml`  

---

## Docs

| Doc | |
|-----|--|
| [STATUS.md](STATUS.md) | Current release state + roadmap |
| [PROGRESS.md](PROGRESS.md) | Architecture & progress |
| [docs/SPEC_1.1_LIBRARY_CLEANER.md](docs/SPEC_1.1_LIBRARY_CLEANER.md) | 1.1 spec |
| [APP_STORE_OPTIMIZATION_PLAN.md](APP_STORE_OPTIMIZATION_PLAN.md) | ASO |
| [docs/VERSIONING.md](docs/VERSIONING.md) | Build numbers |
| [docs/GITHUB_ACTIONS.md](docs/GITHUB_ACTIONS.md) | CI |
| [docs/PRIVACY.md](docs/PRIVACY.md) / [docs/SUPPORT.md](docs/SUPPORT.md) | Public pages source |

---

## Develop

```bash
xcodegen generate
open Minamise.xcodeproj
```

```bash
# Unit tests
xcodebuild test -project Minamise.xcodeproj -scheme Minamise \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' -only-testing:MinamiseTests
```

```bash
# TestFlight (cloud Mac — required for App Store Connect SDK)
gh workflow run testflight.yml --ref main
```

Never commit `.env`, `AuthKey_*.p8`, or `build/`.
