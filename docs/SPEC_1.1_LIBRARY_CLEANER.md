# Minamise 1.1 — Library Cleaner (Product + Engineering Spec)

**Status:** Implemented and shipped to TestFlight **1.1.0 (16)**; device QA for video save, delete, and limited-library picker pending.  
**App version target:** 1.1.0  
**Platform:** iOS 18+ (current deployment target)  
**Date:** 2026-07-31  
**Project status:** [STATUS.md](../STATUS.md) — 1.0.0 in App Review; 1.0.2 on TestFlight  

**Prerequisite code already in tree:**
- `Minamise/Library/PhotoLibraryProbe.swift` — auth, resource size, codec hint helpers  
- `docs/SPIKE_PHOTOS_LIBRARY.md` — API decisions  

**Docs basis (Context7 / Apple):**
- PhotoKit — authorization, limited library, fetch, edit, delete, create  
  Library ID: `/websites/developer_apple_photokit`
- BackgroundTasks — `BGProcessingTask` / `BGProcessingTaskRequest`  
  Library ID: `/websites/developer_apple_backgroundtasks`

---

## 1. Goal

Let users **scan their Photos library**, find **large or inefficient** videos and photos, **review** candidates, then **minamise** them with Minamise’s existing hybrid encoders — entirely **on-device**.

### One-line pitch
> Scan Photos, reclaim space — privately, on your iPhone.

### Non-goals (1.1.0)
- Silent full-library rewrite with no review step  
- Cloud upload / server analysis  
- “Duplicate people” ML clustering  
- macOS  
- Guaranteed overnight unattended completion (system may defer BG tasks)

---

## 2. Product principles

1. **Review before destroy** — default is compress + keep original; delete is opt-in.  
2. **On-device only** — same privacy story as 1.0.  
3. **Reuse encode stack** — no second FFmpeg/VideoToolbox path.  
4. **Native HIG UI** — `NavigationStack`, `List`/`Form`, system colors, no cleaner-scam aesthetics.  
5. **Honest estimates** — label savings as estimates until encode finishes.  
6. **Tips stay tips** — Library Cleaner is free; no feature unlock via IAP.

---

## 3. User journeys

### 3.1 Happy path
1. Open **Library** tab (or About → Library Cleaner entry).  
2. App checks Photos auth → request **read/write** if needed.  
3. User grants **Full Access** (preferred) or **Limited**.  
4. Tap **Scan**.  
5. See summary: “142 large items · ~18 GB · est. save ~6–11 GB”.  
6. Adjust filters (min size, videos only, etc.).  
7. Select items (Select All visible / deselect).  
8. Choose profile preset (Balanced / Videos→HEVC / Photos→HEIC).  
9. Tap **Minamise Selected**.  
10. Progress: download iCloud if needed → encode → save to Photos.  
11. Results: bytes before/after, failures.  
12. Optional: **Move originals to Recently Deleted** (confirm).

### 3.2 Limited library
Per Apple (“Delivering an enhanced privacy experience in your Photos app”):
- Status can be `.limited` after `requestAuthorization(for: .readWrite)`.  
- PhotoKit APIs largely work, but **user albums create/fetch are restricted**.  
- App must offer **Select More Photos…** via limited library picker.  
- Empty/partial results are expected — educate, don’t error as “broken”.

### 3.3 Denied / restricted
- Show explanation + button to **Settings**.  
- No scan.

---

## 4. Apple capabilities we will use (current PhotoKit)

### 4.1 Authorization
```swift
// Check
let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)

// Request
PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
    switch status {
    case .authorized:  // full library
    case .limited:     // user-selected subset (iOS 14+)
    case .denied, .restricted, .notDetermined: ...
    @unknown default: ...
    }
}
```

| Access | What Library Cleaner can do |
|--------|-----------------------------|
| `.authorized` | Enumerate library, scan, write new assets, delete with user-facing system confirm |
| `.limited` | Same on **selected** assets only; prompt to add more photos |
| `.addOnly` | **Insufficient** for scan — do not use as primary |
| `.denied` / `.restricted` | Block feature |

**Info.plist (required copy — finalize in implementation):**
- `NSPhotoLibraryUsageDescription` — read library to find large videos/photos to minamise on device.  
- `NSPhotoLibraryAddUsageDescription` — save minamised media back to Photos (if not already present from 1.0).

> Note: Modern PhotoKit prefers `requestAuthorization(for:)` with `PHAccessLevel`. Keep strings accurate for App Review.

### 4.2 Enumerating assets
```swift
let options = PHFetchOptions()
options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
options.includeHiddenAssets = false
options.wantsIncrementalChangeDetails = false

// All videos
let videos = PHAsset.fetchAssets(with: .video, options: options)
// All images
let images = PHAsset.fetchAssets(with: .image, options: options)
```

Useful `PHAsset` fields (no full file I/O):
- `localIdentifier`, `mediaType`, `mediaSubtypes`  
- `pixelWidth`, `pixelHeight`, `duration`  
- `creationDate`, `modificationDate`  
- `sourceType` (e.g. user library vs cloud shared — handle carefully)  
- `canPerform(.content)` / `.delete` for edit/delete eligibility  

**Subtypes to special-case:**
- `.photoLive` — exclude in 1.1.0 (pair complexity)  
- `.photoScreenshot` — optional filter “include screenshots”  
- `.videoHighFrameRate`, `.videoTimelapse`, `.videoCinematic` — exclude or warn  
- HDR / ProRes — detect via resources/AVAsset; skip if risky  

### 4.3 File size & codec (scan phase)

Apple does **not** expose a single “asset.fileSize” on `PHAsset` in the high-level docs. 1.1 will:

1. **`PHAssetResource.assetResources(for:)`**  
   - Inspect `PHAssetResource` types: full-size photo, video, paired video, adjustment data, etc.  
   - Prefer original/full-size resources over derivatives.  
   - Read byte size via supported resource metadata APIs available on the deployment OS (implementation spike must verify on iOS 18/26 device; fall back to exporting a file URL and using `FileManager` attributes when metadata is missing).

2. **Optional deep probe (sampled / on expand)**  
   - `PHImageManager.requestAVAsset(forVideo:options:)` with  
     `PHVideoRequestOptions.isNetworkAccessAllowed = true` when user opts into iCloud download.  
   - Inspect tracks with AVFoundation for codec (HEVC vs H.264), approximate bitrate = `fileSize * 8 / duration`.

3. **Images**  
   - UTType / resource type: JPEG vs HEIC vs PNG vs RAW (`rawImage`).  
   - RAW: **opt-in only** in 1.1.0 (default off).

**Scan performance rules:**
- Phase A: fast pass — dimensions, duration, resource size, type (no full decode).  
- Phase B: only for candidates above threshold — codec/bitrate probe.  
- Never decode full 4K frames during scan.

### 4.4 Getting bytes to encode
Use existing staging patterns:
- Video: `PHImageManager` / `PHAssetResourceManager` → file URL in app container (same as today’s Photos import path where possible).  
- Image: resource file or `requestImageDataAndOrientation` / file representation → stage into Documents `input-*`.

Always:
- `isNetworkAccessAllowed` only when user enabled **Download from iCloud**.  
- Progress callback for iCloud download.  
- Fail soft: mark candidate `.needsICloud` if unavailable offline.

### 4.5 Writing results back
**Primary path (1.1.0):** create **new** assets (safest).

```swift
PHPhotoLibrary.shared().performChanges({
    // Video example — use creation request from file URL
    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputURL)
    // Photo: creationRequestForAssetFromImage(atFileURL:) or from UIImage
}, completionHandler: { success, error in ... })
```

Assets created by the app are added to the user’s library; under **limited** auth, Apple documents that assets **created by the app** are included in the limited selection.

**Optional in-place edit path (1.1.x, not required for MVP):**
- `PHContentEditingInput` / `PHContentEditingOutput` + `PHAdjustmentData`  
- `PHAssetChangeRequest.contentEditingOutput`  
- Only when `asset.canPerform(.content)`  
- Better for “edit in Photos” semantics; more complex for full re-encode of video.  
- MVP sticks to **new asset + optional delete original**.

### 4.6 Deleting originals
```swift
PHPhotoLibrary.shared().performChanges({
    PHAssetChangeRequest.deleteAssets(assets as NSArray)
}, completionHandler: ...)
```
- System shows **user confirmation** UI for delete.  
- Prefer delete only after: encode success + new asset created + size sanity check.  
- Copy in UI: originals go to **Recently Deleted** (30 days) — Photos behavior.  
- Default **OFF**.

### 4.7 Observing library changes
```swift
PHPhotoLibrary.shared().register(self) // PHPhotoLibraryChangeObserver
```
- Refresh scan results if user deletes/imports during session.  
- Unregister on disappear.

### 4.8 Limited library picker
When `.limited`, provide control to expand selection (UIKit bridge from SwiftUI):
- `PHPhotoLibrary.shared().presentLimitedLibraryPicker(from:)`  
  (or current SwiftUI-friendly equivalent on iOS 18+).

---

## 5. Background execution (BackgroundTasks)

Long encodes should prefer **foreground** with existing `EncodeLifecycle` (idle timer disabled + background task assertion).

Optional 1.1.x:
| API | Use |
|-----|-----|
| `BGTaskScheduler.register(forTaskWithIdentifier:using:launchHandler:)` | Register at launch (before launch returns) |
| `BGProcessingTaskRequest` | Deferred heavy work |
| `requiresExternalPower = true` | Prefer plugged in for library jobs |
| `requiresNetworkConnectivity = false` | On-device; iCloud download is opportunistic, not required for scheduling |

**Constraints (Apple):**
- Identifiers must be in `BGTaskSchedulerPermittedIdentifiers`.  
- System decides **if/when** to run — not reliable for “finish 50 videos tonight”.  
- Handler must set expiration handler and call `setTaskCompleted(success:)`.

**1.1.0 decision:**  
Ship **foreground queue** only. Document “keep Minamise open”. Add BG processing in 1.1.1 if needed.

---

## 6. Feature specification

### 6.1 Entry points
- New root tab or top-level nav: **Library** (alongside main Minamise form).  
  Prefer `TabView` with two tabs: **Minimise** | **Library** — still system tab bar.  
- Optional: Settings/About link.  
- Optional later: App Shortcut “Scan Photos for large videos”.

### 6.2 Scan settings (user-facing)

| Setting | Default | Notes |
|---------|---------|--------|
| Media | Videos + Photos | Toggles |
| Min video size | 50 MB | Slider/stepper |
| Min photo size | 3 MB | |
| Include screenshots | On | |
| Include Live Photos | Off | 1.1.0 hidden/off |
| Include RAW | Off | |
| iCloud download | Off | Warns data/battery |
| Max candidates | 100 | Safety cap per scan list |
| Sort | Largest first | Largest / Oldest / Newest |

### 6.3 Smart classification

**Video → candidate if** any:
- Resource size ≥ min video size, **or**
- Duration ≥ 60s and size ≥ 25 MB, **or**
- Probe says H.264 (avc1) and bitrate above threshold  

**Video → skip / low priority if:**
- Already HEVC and bitrate below “efficient” threshold  
- Duration &lt; 3s  
- Cinematic / high frame rate / timelapse (skip list)  
- `canPerform` lacks needed permissions  

**Photo → candidate if:**
- Size ≥ min photo size and UTI is JPEG/PNG/TIFF  
- Optional: very large pixel dimensions (e.g. &gt; 12 MP) and JPEG  

**Photo → skip if:**
- Already HEIC and under 2× median HEIC size heuristic  
- RAW and setting off  
- Live Photo and setting off  

**Estimated savings (display only):**
- H.264 → HEVC: ~40% of file size (range band 25–55%)  
- JPEG → HEIC: ~30–50%  
- Already efficient: ~0–10% (show “Low savings”)  
Show as **range**, not a single fake precise GB.

### 6.4 Encode presets (map to existing `EncodingProfile`)

| Cleaner preset | Video profile | Photo profile | Strip metadata |
|----------------|---------------|---------------|----------------|
| Balanced (default) | High Efficiency | Convert to HEIC | On |
| Max compatibility | Max Compatibility | Convert to JPEG | On |
| Videos only | High Efficiency | — | On |
| Photos only | — | Convert to HEIC | On |

Quality slider: reuse destination/quality fraction (default Balanced).

### 6.5 Queue integration
Each selected `LibraryCandidate` becomes a `BatchJob` (or subclass) with:
- `sourceURL` (staged)  
- `phAssetLocalIdentifier` (for delete/replace later)  
- `displayName`, `sourceBytes`, `mediaType`  

Flow:
1. Stage asset → temp/Documents  
2. Existing `MinamiseViewModel` encode path / shared `EncodeService`  
3. On success → `PHAssetChangeRequest` create from output  
4. Record savings in `SavingsTracker`  
5. Optionally queue identifier for delete step  

**Refactor note:** Extract encode orchestration from `MinamiseViewModel` into something like `EncodeCoordinator` if Library and main UI both need it — avoid duplicating cancel/progress logic.

### 6.6 UI structure (native)

```
TabView
├── Minimise (existing ContentView)
└── Library
    NavigationStack
    ├── LibraryHomeView
    │     Auth status, last scan summary, Scan button, settings
    ├── LibraryResultsView
    │     List of candidates (thumbnail, size, badge, toggle)
    ├── LibraryProgressView
    │     Overall + per-item (reuse batch patterns)
    └── LibraryResultsDoneView
          Savings, failures, Delete originals (optional)
```

Components:
- Thumbnails via `PHCachingImageManager`  
- Swipe actions: preview, exclude  
- Confirmation dialogs for delete  
- No custom tab bar, no neon  

### 6.7 Error & empty states
| State | Message direction |
|-------|-------------------|
| No access | Why we need Photos + Open Settings |
| Limited + 0 assets | Select photos to include |
| Scan found 0 | Lower min size / enable iCloud / other media type |
| iCloud fail | Enable download or use Wi‑Fi |
| Disk full | Free space needed ≈ selection size |
| Encode fail | Keep original; show diagnostics hook |
| Thermal | Paused — cooling |

---

## 7. Privacy, legal, App Store

### 7.1 Privacy nutrition / policy updates
- Data type: Photos or Videos — used for **App Functionality**, processed **on device**.  
- No tracking.  
- Update `docs/PRIVACY.md` + GitHub Pages.  
- In-app Privacy screen: one paragraph on Library Cleaner.

### 7.2 Review notes (ASC)
```
LIBRARY CLEANER
1. Grant Full Photos access when prompted.
2. Open Library tab → Scan.
3. Select one small video/photo → Minamise Selected.
4. Confirm new asset appears in Photos.
5. Optional delete is off by default.

Tips IAP do not unlock Library Cleaner.
All processing is on-device.
```

### 7.3 Risk controls for Review / trust
- No countdown “virus” UI  
- No mandatory rating spam  
- Delete uses system Photos confirmation  
- Clear ownership: user initiates every destructive step  

---

## 8. Architecture (files to add)

```
Minamise/
  Library/
    PhotoLibraryAuth.swift          // status + request + limited picker bridge
    PhotoLibraryScanner.swift       // fetch + size/codec heuristics
    LibraryCandidate.swift          // model + estimate
    LibraryScanSettings.swift       // user defaults
    LibraryCleanerViewModel.swift   // scan/select/queue
    LibraryCleanerView.swift        // SwiftUI shell
    LibraryCandidateRow.swift
    PhotoLibraryWriter.swift        // create assets, delete
  // Refactor as needed:
  EncodeCoordinator.swift           // shared with MinamiseViewModel
```

**Dependencies:** `Photos`, `PhotosUI`, `AVFoundation`, existing encoders.  
**No new third-party libs.**

### 8.1 Threading
- Scan on cooperative background tasks (`Task.detached` / actor `LibraryScanActor`).  
- UI updates `@MainActor`.  
- Photos `performChanges` callbacks hop to main for UI.  
- Respect cancellation (`Task.checkCancellation` every N assets).

### 8.2 Persistence
- `UserDefaults` / `@AppStorage` for scan settings.  
- Optional: store last scan summary (counts, GB) — not full asset list.  
- Do not permanently mirror the whole library into the app DB.

---

## 9. Testing plan

### Unit
- Heuristic pure functions: bitrate, estimate bands, skip rules  
- Settings encode/decode  
- Candidate sorting/filtering  

### Integration (device — simulator Photos is weak)
- Auth state machine  
- Fetch counts match Photos  
- Stage video/photo → encode → new asset exists  
- Delete path with test album assets only  

### UI tests
- Limited/denied empty states (mocked if needed)  
- Scan button disabled while scanning  

### Manual matrix
| Device | Case |
|--------|------|
| iPhone + iCloud Optimize On | Large video not local |
| Full Access | 1k+ assets scan time |
| Limited | 3 photos selected |
| Low Disk | Fail before encode |
| HEVC source | Low priority / skip |
| JPEG screenshot | HEIC convert |
| ProRAW | Hidden unless enabled |

---

## 10. Rollout phases

### 1.1.0 MVP (ship)
- [ ] Auth + limited picker  
- [ ] Fast scan videos + photos  
- [ ] Filters + estimates  
- [ ] Select → stage → existing encode  
- [ ] Save as **new** Photos assets  
- [ ] Optional delete originals (default off)  
- [ ] Privacy/support/ASC notes  
- [ ] Tab UI native  

### 1.1.1
- [ ] Better codec probe accuracy  
- [ ] Exclude album list  
- [ ] Resume queue after interrupt  
- [ ] Live Activity / richer progress  

### 1.1.2+
- [ ] `BGProcessingTask` when on power  
- [ ] Content editing in-place experiments  
- [ ] Live Photo / RAW bulk opt-in polish  
- [ ] Files app “Downloads” scanner (non-Photos)

---

## 11. Success metrics (post-ship)
- % sessions that complete a Library encode  
- Median GB saved per cleaner session (`SavingsTracker`)  
- Crash-free rate during scan/encode  
- Support tickets: accidental delete, iCloud confusion  
- App Store keyword impressions: “compress photos”, “free up storage”

---

## 12. Open questions (decide before code freeze)

1. **Tab vs push navigation** for Library? (Recommendation: Tab.)  
2. **Default min sizes** 50 MB video / 3 MB photo — OK for AU users with 4K?  
3. Delete originals: allow only when new asset `localIdentifier` confirmed? (Yes.)  
4. Should minamised assets go into an album **“Minamise”**? (Nice; limited mode album APIs restricted — create album only when `.authorized`.)  
5. Exact public API for resource file size on iOS 18/26 — **spike before wiring the UI**.

---

## 13. Implementation spike (day 0–1)

Must answer on a physical device:

```text
1. PHAssetResource sizes for photo + video (local and iCloud-only)
2. Time to enumerate 5k assets (metadata only)
3. requestAVAsset codec string for H.264 vs HEVC sample
4. creationRequestForAssetFromVideo round-trip Photos-compatible HEVC
5. deleteAssets confirmation behavior
6. Limited library: fetch count + presentLimitedLibraryPicker
```

Spike output: short `docs/SPIKE_PHOTOS_LIBRARY.md` with API choices locked.

---

## 14. Summary

| Topic | Decision |
|-------|----------|
| Headline feature | Photos Library Cleaner |
| Auth | `PHAccessLevel.readWrite` |
| Limited library | Supported + “Select More” |
| Scan | Resource metadata first, probe second |
| Encode | Existing HardwareEncoder / ImageIO paths |
| Save | New asset (MVP) |
| Delete | Opt-in, system confirm, after success |
| Background | Foreground queue in 1.1.0; BGProcessing later |
| UI | Native Tab + List |
| Monetization | Free; tips unchanged |

This is the build contract for 1.1.0. Implementation should not expand past MVP without updating this doc.
