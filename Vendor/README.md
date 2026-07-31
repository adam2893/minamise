# Vendor / Third-Party Binaries

## FFmpegKit xcframeworks

**Location:** this directory (`Vendor/*.xcframework`)  
**Linked from:** `project.yml` → Minamise target dependencies  
**License:** LGPL 3.0 (see `LICENSE`)

### Provenance

| Field | Value |
|---|---|
| Upstream API | FFmpegKit Obj-C (tanersener lineage) |
| Community packaging | [maitrungduc1410/ffmpeg-kit](https://github.com/maitrungduc1410/ffmpeg-kit) |
| Local rebuild | tanersener/ffmpeg-kit `main` with selective external codecs (see `BUILD.md`) |
| CocoaPods | **Not used.** Trunk `ffmpeg-kit-ios-full` 404s after project retirement. |

### Codec status (verified 2026-07-17)

The **current** `Vendor/libavcodec` binary includes the external encoders Minamise needs. Confirmed via `nm`:

| Symbol | Codec | Used by |
|---|---|---|
| `ff_libaom_av1_encoder` | AV1 (libaom) | Experimental (AV1) profile |
| `ff_libmp3lame_encoder` | MP3 (LAME) | Extract Audio / Convert to MP3 |
| `ff_libopus_encoder` | Opus | Convert to OGG (Opus) |
| `ff_flac_encoder` | FLAC | Convert to FLAC |

H.264 / HEVC do **not** go through FFmpeg — they use native `HardwareEncoder` (AVAssetWriter / VideoToolbox).

### Verify codecs after replacing binaries

```bash
nm Vendor/libavcodec.xcframework/ios-arm64/libavcodec.framework/libavcodec \
  | grep -E "ff_libaom_av1_encoder|ff_libmp3lame_encoder|ff_libopus_encoder|ff_flac_encoder"
```

All four symbols should appear. If they do not, the binary is a minimal build — rebuild with the flags in `BUILD.md`.

### Rebuilding / replacing

See `BUILD.md` for from-source instructions and how to copy new xcframeworks into this folder + regenerate the Xcode project with `xcodegen generate`.

### LGPL note

End users must be able to relink against a different FFmpegKit build. The About screen links to the FFmpegKit source repository. Keep `Vendor/` replaceable without modifying app source beyond `project.yml` paths.
