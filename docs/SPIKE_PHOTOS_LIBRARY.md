# Spike: Photos library APIs for Minamise 1.1

**Date:** 2026-07-31  
**Status:** API helpers landed · **device checklist still open**  
**Code:** `Minamise/Library/PhotoLibraryProbe.swift`  
**Spec:** `docs/SPEC_1.1_LIBRARY_CLEANER.md`  
**Project status:** [STATUS.md](../STATUS.md)

## Goal

Lock PhotoKit APIs for Library Cleaner before UI work.

## Findings (API / docs + probe helpers)

### Authorization
| API | Decision |
|-----|----------|
| `PHPhotoLibrary.authorizationStatus(for: .readWrite)` | Use |
| `requestAuthorization(for: .readWrite)` | Use — need full scan + write-back |
| `.limited` | Supported; show “Select More Photos” |
| `.addOnly` | **Not enough** for cleaner |

### Enumeration
| API | Decision |
|-----|----------|
| `PHAsset.fetchAssets(with:options:)` | Primary scan |
| `fetchLimit` + `sortDescriptors` (creationDate) | Fast recent / capped scans |
| `mediaType` / `mediaSubtypes` | Skip Live / cinematic / HFR in MVP |

### File size
| Approach | Decision |
|----------|----------|
| `PHAssetResource.assetResources(for:)` | Always list resources |
| KVC `resource.value(forKey: "fileSize")` | Best-effort (works on current iOS; not formally public) |
| Export file + `FileManager` attributes | Fallback when size is 0 (iCloud / unknown) |

Probe helper: `PhotoLibraryProbe.resourceInfos(for:)` / `estimatedTotalBytes(for:)`.

### Codec
| API | Decision |
|-----|----------|
| `PHImageManager.requestAVAsset(forVideo:options:)` | On-demand for candidates |
| `AVAssetTrack.formatDescriptions` → FourCC | `hvc1` vs `avc1` etc. |
| `isNetworkAccessAllowed` | Only when user enables iCloud download |

Probe helper: `PhotoLibraryProbe.videoCodecHint(for:networkAccess:)`.

### Write-back
| API | Decision |
|-----|----------|
| `PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:)` | MVP save path |
| `creationRequestForAssetFromImage(atFileURL:)` | Photos |
| `PHContentEditingOutput` in-place | **Defer** to 1.1.x |

### Delete
| API | Decision |
|-----|----------|
| `PHAssetChangeRequest.deleteAssets` | Opt-in after successful create; system confirm UI |

### Background
| API | Decision |
|-----|----------|
| Foreground queue + existing `EncodeLifecycle` | **1.1.0** |
| `BGProcessingTask` + `requiresExternalPower` | 1.1.1+ |

## Device checklist (run on hardware)

Use a debug call site or lldb to exercise `PhotoLibraryProbe`:

1. [ ] Auth → `.authorized` and `.limited` paths  
2. [ ] `summarizeRecentAssets(limit: 100)` time + how many `estimatedBytes == 0`  
3. [ ] One local 4K H.264 video: size + `videoCodecHint`  
4. [ ] One iCloud-only asset with `networkAccess: false` then `true`  
5. [ ] Create asset from a Minamise HEVC output; confirm Photos plays it  
6. [ ] Delete test asset; confirm Recently Deleted  

## Locked for MVP

- Scan = resources + optional AV probe  
- Save = **new** asset only  
- Delete = optional, after success  
- No BGProcessing in 1.1.0  

## Next implementation slice

1. `LibraryScanSettings` + `LibraryCandidate` models  
2. `PhotoLibraryScanner` actor wrapping probe + heuristics  
3. `LibraryCleanerView` tab shell (auth + scan button + list)  
4. Wire selection → existing encode + `PhotoLibraryWriter`
