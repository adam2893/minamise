# Support — Minamise

**App:** Minamise  
**Developer:** Adam Newbold  
**Website:** https://adam2893.github.io/minamise/  
**Project status:** see repo `STATUS.md` (engineering); this page is the public support copy.  
**Platform:** iPhone & iPad (iOS 18+)

---

## What Minamise does

Minamise reduces the size of **video, audio, and images** on your device. Features include:

- Hardware H.264 / HEVC compression  
- AV1, audio extract/convert, GIF, strip metadata  
- Batch queue, Share Extension, optional destination presets  
- Optional tip jar (does **not** unlock features)

All encoding runs **on your device**. There is no Minamise cloud account.

---

## Get help

1. **In the app:** About → **Export Diagnostics** (or Copy Diagnostics after an error), then send the text file with a short description of what you were doing.
2. **App Store:** Use the support link on the Minamise product page.
3. **Email:** [adamnewbold@pm.me](mailto:adamnewbold@pm.me)

Please include:

- Device model and iOS version  
- What you tried (profile, destination, file type)  
- Whether it failed, looked wrong, or crashed  
- A diagnostics export if possible  

**Do not send original media** unless we specifically ask and you are comfortable sharing it.

---

## Common questions

### Tips don’t appear
Tips need a network connection and a completed **Paid Apps Agreement** in App Store Connect. In TestFlight/Sandbox, use a Sandbox Apple ID. Tips never unlock features.

### Share Extension doesn’t open Minamise
Both the app and the extension need the App Group `group.com.adamnewbold.minamise` enabled on their App IDs. Reinstall after fixing signing if needed.

### GIF looks blocky or huge
GIF is a limited format (palette colour). Use **Best** quality and **Keep Resolution** for the cleanest result; files will be large. For smaller shareable video, use H.264 / HEVC instead.

### Can’t save to Photos
Allow **Add Photos** permission in Settings → Minamise, or save via **Files** / Share.

### AV1 is slow / warm
AV1 uses software encoding and can take a long time and use more battery. Prefer High Efficiency (HEVC) or Max Compatibility (H.264) for everyday use.

### Privacy
See the [Privacy Policy](./PRIVACY.md). Media is processed on-device; diagnostics are local until you export them.

---

## Open-source components

Minamise bundles **FFmpegKit** (LGPL). Library source:  
https://github.com/maitrungduc1410/ffmpeg-kit  

The Minamise app itself is proprietary.

---

## Feature requests

Welcome. Send a short note via the App Store support channel. No guarantee of implementation or timeline.
