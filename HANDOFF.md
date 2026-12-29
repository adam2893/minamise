# Handoff: bug-fix pass on 1.21.0

**Date:** 29 Dec 2026
**Branch:** `fix/1.21.0-bug-pass`, on top of `2da21bc`
**State:** the fixes are finished and the unit tests pass, and the build number is raised to 37. The branch is pushed to GitHub but not merged into `main` or uploaded to TestFlight. No test has run on a real iPhone yet.

## Do this next

1. Run the device checks listed under [Not tested](#not-tested). Start with Library Cleaner, because it deletes originals.
2. Upload 1.21.0 once the GitHub Actions billing problem is fixed. `project.yml` says build 37, and the TestFlight workflow adds 1 itself, so expect the upload to be build 38 or higher.

## What was fixed

### Hardware encoder (`Minamise/HardwareEncoder.swift`)

- A truncated or damaged source was reported as a success. It now fails and leaves no output file.
- Cancelling a clip longer than a few seconds could hang forever. It now ends promptly.
- 96 kHz audio crashed the app and 8 kHz audio failed. Output audio is now always 44.1 or 48 kHz.
- Files that were already small could grow (3.7 MB became 21.1 MB). The bitrate now follows resolution and frame rate, and never exceeds the source bitrate.
- Target size now accounts for the trim range and the audio track.
- HDR sources were labelled as HDR but not converted. They are now converted to SDR (Rec.709).
- Resolution limits apply to the shorter side, so portrait 1080×1920 at "720p" becomes 720×1280.

### FFmpeg engine (`Minamise/FFmpegEngine.swift`)

- Cancel did not reach two-pass AV1 encodes. One `run` function now handles every command, and cancel reaches each pass.
- Single-pass AV1 kept using the CPU for about 42 seconds after Cancel. The AV1 settings are now `-cpu-used 6 -row-mt 1 -lag-in-frames 16`.
- "Strip metadata" left timed GPS tracks in the file. It now keeps only video, audio and subtitle tracks.
- GIF export no longer enlarges small videos.
- The two-pass target size now accounts for trim and audio, and never exceeds the source size.

### Queue and main screen (`MinamiseViewModel.swift`, `MediaImporter.swift`, `ContentView.swift`, `MinamiseApp.swift`, `OptionsView.swift`)

- Trim settings leaked from one file to the next. Changing the queue now resets them.
- Start is blocked while files are still importing.
- After Cancel, the queue stays locked until the old run has ended. Changing it earlier could crash.
- A failed save to Photos in a batch now shows an error. The result stays in the results list.
- Files shared into the app during an encode wait in the shared inbox until the encode finishes.
- If every output of a multi-output export fails, the app now reports a failure.
- Size estimates use the same calculation as the encoder.
- Files picked from Photos or shared into the app keep their original name.
- Cleanup of staged files goes by when each file was added, so a newly imported old file is no longer deleted early.

### Library Cleaner (`Minamise/Library/`)

- Before saving, the result must be at least 10% smaller. A photo must open fully at the original's pixel size. A video must match the original's length within 0.5 seconds and still have its sound. Otherwise the original is kept.
- An original is only marked for deletion once its replacement can be found in Photos.
- Camera details are kept. Videos are saved as MOV, because MP4 output dropped them.
- Live Photos become still photos, so their originals are never deleted. The app now says so.
- File sizes come from public APIs instead of the private `fileSize` key. The scan opens each possible match, so it is slower than before. Items stored only in iCloud are left out.
- The scan reads each video's codec, so HEVC videos get realistic estimates and efficient ones are skipped.
- Edited photos and videos are encoded from the edited version.
- The new item copies the original's date, location and favourite status.
- Originals are deleted in one request at the end, so iOS should ask for confirmation only once. A failed delete now shows a warning.
- The text no longer says originals "cannot be recovered"; it says they move to Recently Deleted.

### Destinations and translations

- The Discord limit changed from 25 MB to 20 MB ([Discord's attachment FAQ](https://support.discord.com/hc/en-us/articles/25444343291031-File-Attachments-FAQ)).
- The web and Instagram destinations now pick H.264, as their descriptions already said.
- All 12 languages have the new and changed text. The translations were machine-written and need a native speaker's review.

## Test results

All 129 unit tests pass on the final code, in the iPhone 16 Pro simulator (iOS 18.6). There were 107 tests before this pass, and the affected test files gained new cases for these bugs.

These extra checks used temporary scripts that are not in the repo:

| Check | Where | Result |
|---|---|---|
| AV1 cancel, single pass | Simulator, bundled FFmpeg | Ended in 3.2 s, using 3.8 s of CPU time |
| AV1 cancel, two-pass | Simulator, bundled FFmpeg | Ended in 0.1 s |
| Strip metadata on a file with a GPS track | Simulator, bundled FFmpeg | GPS removed |
| GIF from a 640×360 clip | Simulator, bundled FFmpeg | Stayed 640×360 |
| H.264/HEVC cancel | macOS, real encoder source | 18 of 18 runs ended in under 0.2 s |
| 2 MB target size | macOS, real encoder source | 1.75 MB trimmed, 1.89 MB untrimmed |
| Library Cleaner scan, convert and save (2 videos, 6 photos, nothing deleted) | Simulator Photos library | All 8 saved; sizes and codecs correct; camera details kept in the 2 photos checked |
| 96 kHz, 8 kHz and 5.1 audio | macOS, real encoder source | All succeeded |

The Mac was heavily loaded during these runs, so treat the times as rough.

The quality and size of the exact AV1 settings were not measured. On one 3-second clip, speed 6 alone gave a file 2.5% larger than the old settings at nearly the same quality (SSIM 0.9890 against 0.9895). The shorter lookahead alone gave a file 2.9% smaller (SSIM 0.9887).

## Not tested

- **Library Cleaner with a real Photos library:** use a few disposable items. Check the date, location, favourite status, edited version, single delete prompt, scan time on a large library, and that originals appear in Recently Deleted.
- **Any encode on a real iPhone:** especially HDR video recorded on the phone, a long clip, and AV1 heat and cancel time.
- **Share extension:** share a file into the app while idle and again during an encode.
- **Background encoding and tip purchases:** not run. Of the UI tests, only `LibraryCleanerUITests` was run; it passed.

## Added after the bug-fix pass (29 Dec 2026)

- **Free space:** an encode is refused, with the amount to free up, when the expected output does not fit. Library Cleaner checks each item.
- **MP4 date and place:** saving a video to Photos now sets its date and location from the file.
- **Albums:** Library Cleaner adds the new item to the original's albums. Shared albums are skipped, because adding there would publish the copy to other people.
- **Save All:** a batch of files can be shared or saved together. The save dialog no longer opens for the first file only.
- **iCloud items:** Scan Settings has an "iCloud items" switch, off by default. Sizes of iCloud-only items are estimates. HDR videos from iCloud keep their originals.
- **Background encoding:** on iOS 26 and later, video encodes use `BGContinuedProcessingTask` (`EncodeLifecycle.swift`). It is only compiled with the iOS 26 SDK or newer.
- **Share extension:** now also in German, Italian, Russian and Turkish.
- **Storage:** copies that reached Photos, and imported copies of cleared items, are deleted at once. Unsaved results still stay for 7 days.

Not tested on a real device: background encoding, iCloud downloads, and deleting originals.

## Known problems left alone

**Affects users**

- Apple's MP4 writer cannot store the camera make and model. Date and location are kept.

**Code upkeep**

- `MinamiseViewModel.swift` is large and should be split.
- `Vendor/` includes Mac Catalyst builds the app does not use.
- `AGENTS.md` still describes CocoaPods, but FFmpegKit is now bundled in `Vendor/`.
