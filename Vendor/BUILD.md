# Building FFmpegKit xcframeworks for Minamise

Minamise vendors eight `.xcframework` bundles under `Vendor/`. The **current** tree already includes libaom, libmp3lame, libopus, and FLAC (see `README.md`). Use this guide only when you need to rebuild or upgrade.

## Prerequisites

- macOS with Xcode (`xcode-select -p` must point at Xcode.app)
- ~60 minutes and ~8 GB free disk
- Network access (build scripts clone external codec repos)

## Recommended build (codecs Minamise uses)

The original `tanersener/ffmpeg-kit` **main** branch has the most complete build scripts. Prefer `main` over old tags.

```bash
git clone --depth 1 https://github.com/tanersener/ffmpeg-kit.git
cd ffmpeg-kit

./ios.sh --xcframework -d \
  --enable-libvpx \
  --enable-libaom \
  --enable-opus \
  --enable-lame \
  --disable-x86-64 \
  --disable-x86-64-mac-catalyst \
  --disable-arm64e
```

| Flag | Purpose |
|---|---|
| `-d` | Keep debug symbols (omit for smaller release) |
| `--enable-libvpx` | VP9 (optional; not currently exposed in UI) |
| `--enable-libaom` | AV1 (`libaom-av1`) |
| `--enable-opus` | Opus audio |
| `--enable-lame` | MP3 (`libmp3lame`) |
| `--disable-x86-64` | Skip Intel simulator (Apple Silicon only) |
| `--disable-arm64e` | Skip arm64e device slice |

Output:

```text
prebuilt/bundle-apple-xcframework-ios/
```

Install into this project:

```bash
rm -rf /path/to/ffmpeg-ios/Vendor/*.xcframework
cp -R prebuilt/bundle-apple-xcframework-ios/*.xcframework /path/to/ffmpeg-ios/Vendor/
cd /path/to/ffmpeg-ios && xcodegen generate
```

## Verify

```bash
nm Vendor/libavcodec.xcframework/ios-arm64/libavcodec.framework/libavcodec \
  | grep -E "ff_libaom_av1_encoder|ff_libmp3lame_encoder|ff_libopus_encoder|ff_flac_encoder"
```

Expect all four symbols. Zero matches ⇒ minimal/base binary without external codecs.

## What Minamise does *not* need from FFmpeg

| Codec | Why |
|---|---|
| H.264 / HEVC software (x264/x265) | HardwareEncoder uses VideoToolbox |
| libvorbis | Fails to build on modern iOS SDKs; UI uses Opus-in-OGG |
| libheif | Images use UIImage + ImageIO |

## Runtime status (current Vendor tree)

| Codec / path | Engine | Status |
|---|---|---|
| H.264 | HardwareEncoder (VideoToolbox) | ✅ Always |
| H.265 / HEVC | HardwareEncoder (VideoToolbox) | ✅ Always |
| AV1 in MP4 | FFmpegEngine (`libaom-av1`) | ✅ Symbols present; software-only, slow |
| MP3 | FFmpegEngine (`libmp3lame`) | ✅ Symbols present |
| Opus in OGG | FFmpegEngine (`libopus`) | ✅ Symbols present |
| FLAC | FFmpegEngine (`flac`) | ✅ Symbols present |
| PNG / JPEG / HEIC | ImageIO (not FFmpeg) | ✅ Always |

## Alternative: C++-only prebuilt bundles

Some community builders ship C++ FFmpegKit APIs only. Those are **not** drop-in compatible with `FFmpegEngine.swift`, which uses the Obj-C API (`FFmpegKit.execute(withArgumentsAsync:…)`). Prefer rebuilding the Obj-C xcframeworks above.

## CocoaPods

Do not rely on `pod 'ffmpeg-kit-ios-full'`. Upstream release zips were removed when arthenica/ffmpeg-kit was retired. This project is xcodegen + vendored frameworks only.
