# Minamise App Store Optimisation Plan

**Status:** 1.0.0 **submitted** to App Review · 1.0.3 on TestFlight · 1.1 Library Cleaner planned  
**Owner:** Product / Marketing  
**Last updated:** 31 July 2026  
**Live project status:** [STATUS.md](STATUS.md)

This is a publishing and measurement plan for Minamise. It is intentionally grounded in the product that exists today: a free, ad-free, on-device utility for compressing, converting, batch-processing, and stripping metadata from videos, photos, and audio.

It is not a commitment to advertise unsupported outcomes. In particular, do not promise background AV1 encoding, cloud processing, automatic deletion of originals, or an automated Photos-library scan until **1.1 Library Cleaner** ships (see `docs/SPEC_1.1_LIBRARY_CLEANER.md`).

### Release snapshot (ASO-relevant)

| Version | Channel | ASO action |
|---------|---------|------------|
| 1.0.0 | App Review | First public listing; use current metadata + en-US/en-AU screenshots |
| 1.0.2 | TestFlight | Patch What’s New (metadata fix) — submit after 1.0.0 is live |
| 1.1.0 | Planned | New screenshots + promo: “Scan Photos and reclaim space” |

## 1. Positioning

### The customer problem

People run out of storage, cannot send a large video, need a smaller attachment, want a shareable format, or want to remove location and other metadata before sharing media.

### The promise

> Make videos, photos, and audio smaller — privately, right on your iPhone.

### Positioning statement

For iPhone users with large media files, **Minamise** is a free, ad-free media compressor that shrinks, converts, and batch-processes videos, photos, and audio locally. Unlike cloud converters and freemium “cleaner” apps, Minamise keeps media on-device and does not put codecs or file limits behind a paywall.

### Message hierarchy

Use this order across the product page, website, and launch posts:

1. **Outcome:** smaller files that are easier to store and share.
2. **Trust:** local processing; files do not upload to Minamise servers.
3. **Breadth:** video, photos, and audio; compression, conversion, batch work, and metadata removal.
4. **Friction removal:** free and ad-free; no feature unlocks.
5. **Technical proof:** fast Apple hardware encoding for H.264/HEVC; AV1 is experimental.

Do not lead with FFmpeg, codec-library licensing, or AV1. Those details help advanced users but are weaker acquisition messages than savings, privacy, and easy sharing.

## 2. Target audiences and search intent

| Audience | Immediate job | Core message | Useful page / campaign |
| --- | --- | --- | --- |
| Sharing-focused iPhone user | Send a video via Messages, mail, or social | “Make large videos easy to share.” | Default page / Video Compressor page |
| Storage-conscious user | Reduce files before backup or transfer | “Shrink media without uploading it.” | Default page |
| Privacy-conscious user | Remove location and metadata before sharing | “Remove metadata before you share.” | Photo & Metadata page |
| Creator / power user | Convert formats or create several outputs | “Convert and batch-process media on iPhone.” | Format Converter page |
| Audio utility user | Extract or convert audio | “Extract audio and convert it to common formats.” | Audio Converter page |

The first two audiences should dominate launch creative. Video compression is likely the highest-intent entry point; the broader media toolkit differentiates Minamise after the tap.

## 3. App Store Connect setup

### Recommended categories

- **Primary:** Photo & Video
- **Secondary:** Productivity

Reassess after launch using category ranking and conversion data. The primary category should reflect the main customer expectation: working with photo and video media, rather than a generic storage cleaner.

### Required public links

Before submission, verify that the hosted URLs configured in `Minamise/AppInfo.swift` resolve publicly and contain current information:

- Privacy policy: `https://adam2893.github.io/minamise/privacy/`
- Support page: `https://adam2893.github.io/minamise/support/`

The privacy policy and support URL are App Store metadata requirements for iOS apps. Keep the in-app policy and hosted policy materially consistent.

### App name, subtitle, and promotional text

Use the following initial US-English metadata.

| Field | Copy | Limit / check |
| --- | --- | --- |
| App name | **Minamise: Compress Media** | 26 of 30 characters |
| Subtitle | **Shrink videos, photos & audio** | 29 of 30 characters |
| Promotional text | **Free, private media compression — batch files, convert formats, and remove metadata on your iPhone.** | Confirm under the current 170-character limit in App Store Connect |

The app name intentionally keeps the brand while adding a broad, plain-language category term. Do not change the name simply to chase a keyword without evidence: it affects the installed app label and brand continuity.

### Initial keyword field

Use this as a **starting hypothesis**, then replace terms based on market research and Apple Search Ads data:

```text
resize,reduce,size,shrink,photo,image,audio,converter,metadata,heic,mp3,extract,format
```

This is 86 ASCII bytes, leaving 14 bytes available for a researched replacement. It intentionally avoids the app name and obvious duplicates from the name/subtitle. Do not include competitor names, trademarked app names, “free”, “iPhone”, “app”, or repeated words.

Apple states that name, subtitle, keywords, and company name affect App Store searchability. The keyword field supports up to 100 bytes, and Apple advises against repeating searchable name/company terms. See [App information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information) and [platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information).

## 4. Description: exact launch draft

Use this description as the first submitted version, subject to a final legal/privacy review.

```text
Make videos, photos, and audio smaller — privately, right on your iPhone.

Minamise is a free, ad-free media compressor for shrinking files, converting formats, processing batches, and removing metadata. Your media stays on your device.

SHRINK VIDEO FAST
Choose High Efficiency (HEVC) for smaller files on modern devices, or Max Compatibility (H.264) when you need broad playback support. Set a quality level, choose a sharing destination, or aim for a target file size.

COMPRESS AND CONVERT PHOTOS
Convert images to JPEG, PNG, or HEIC. Compare before and after, then save the result where you need it.

EXTRACT OR CONVERT AUDIO
Extract audio from a video, or convert audio to MP3, M4A/AAC, WAV, FLAC, or Opus in OGG.

BATCH FILES, NOT STEPS
Select multiple files from Files or Photos and process them as a queue. Create more than one output format from a single compatible file.

SHARE WITH MORE PRIVACY
Remove location, EXIF, and container metadata. Use Strip Metadata Only when you want to remove metadata without re-encoding.

FREE AND ON-DEVICE
Every profile is available without ads or feature unlocks. Media is processed locally; Minamise does not upload it to a server.

AV1 encoding is available as an experimental, software-based option and may take longer or use more battery.
```

### Description rules

- Keep the opening three lines outcome-led because many visitors will not expand the description.
- Use feature names that exactly match shipped UI where possible (for example, “High Efficiency”, “Strip Metadata Only”).
- Do not claim a fixed compression percentage, speed multiplier, or storage result. Savings vary by input media and selected profile.
- Do not claim “lossless” except for a specific output mode where that claim is technically and contextually true.
- Do not claim that AV1 is fast, battery-efficient, or hardware encoded.

## 5. Screenshot and App Preview brief

The repository already has a fastlane screenshot capture/upload workflow. Use it for the clean app UI, then add restrained native-looking captions in a design tool. Do not obscure meaningful UI, fabricate results, use neon/gradient marketing overlays, or add text too small to read on a search result.

### Screenshot sequence for the default page

| Order | Caption | Screen content to capture | Purpose |
| --- | --- | --- | --- |
| 1 | **Make large videos easy to share** | Chosen video, High Efficiency profile, destination, estimated savings, ready Start button | Establish main job-to-be-done |
| 2 | **Shrink videos, photos & audio** | Profile picker grouped into video, audio, image, and tools | Prove breadth immediately |
| 3 | **Private by design — processed on your device** | Strip Metadata controls or privacy/onboarding screen plus a clear local-processing statement | Establish trust |
| 4 | **Batch-process up to 50 files** | Queue with several files and per-item progress | Show a concrete efficiency advantage |
| 5 | **Choose the format that fits** | Video and audio/image conversion options with concise labels | Serve converter intent |
| 6 | **See how much space you save** | Savings dashboard and completed output | Close the value loop |

### Creative direction

- Use the app’s actual native SwiftUI presentation as the hero, with high-contrast text that works in the chosen storefront device frame.
- Lead with a realistically large source file and a plausible estimated/saved amount; annotate it as an example if it is not a real production result.
- Keep one message per screenshot. Do not turn a screenshot into a feature checklist.
- Prefer plain language: “smaller files”, “easy to share”, “on your device”, and “remove metadata”.
- Make “free” and “ad-free” a supporting line, not the headline—privacy and saved time are more durable differentiators.

### App Preview decision

Launch without a preview unless a polished 20–30 second capture is available. A viable sequence is: select a large video → choose High Efficiency → show completed saving → share/save result. Avoid lengthy loading, AV1, code/codec explanations, or simulated “before/after” claims.

App Radar notes that the first screenshots do most of the conversion work and advises against using a poor-quality preview. See [What is App Store Optimization?](https://appradar.com/academy/what-is-app-store-optimization-aso).

## 6. Custom Product Pages

After the default product page is approved, create these three custom product pages. Use their distinct App Store URLs in matching Apple Search Ads ad groups, launch posts, website links, creator outreach, and QR codes.

### A. Video Compressor

- **Audience:** user trying to send or store a large video.
- **Hero caption:** “Compress video for easy sharing.”
- **Proof screenshots:** HEVC/H.264 selection, target size or destination, result/savings, batch video queue.
- **Copy themes:** smaller video files, iMessage/email/social sharing, local processing, compatibility choice.

### B. Photo Compressor & Metadata Remover

- **Audience:** photo sharer and privacy-conscious user.
- **Hero caption:** “Compress photos and remove location data.”
- **Proof screenshots:** JPEG/HEIC conversion, before/after comparison, Strip Metadata Only, Photos save flow.
- **Copy themes:** photo size reduction, HEIC/JPEG, EXIF/location removal, on-device privacy.

### C. Audio Converter

- **Audience:** user extracting audio from video or converting a sound file.
- **Hero caption:** “Extract and convert audio on iPhone.”
- **Proof screenshots:** Extract Audio choices, MP3/M4A/FLAC/Opus selection, completed file export.
- **Copy themes:** audio extraction, common formats, local conversion, free and ad-free.

Custom pages must remain accurate variants of the same app—not separate products. App Radar recommends matching pages to search/ad intent, while Apple supplies the controlled testing mechanism for store creative. See [App Radar’s ASO guide](https://appradar.com/academy/what-is-app-store-optimization-aso) and [Apple Product Page Optimization](https://developer.apple.com/help/app-store-connect/create-product-page-optimization-tests/overview-of-product-page-optimization/).

## 7. Keyword research workflow

Do this before final metadata submission and once each quarter afterwards.

1. Build a seed list from real user language: `video compressor`, `compress video`, `reduce video size`, `photo compressor`, `compress photos`, `metadata remover`, `audio converter`, `extract audio`, `HEIC converter`.
2. Search each phrase in the US App Store and record the top 20 results: title, subtitle, category, rating/count, screenshots, positioning, and repeated vocabulary.
3. Classify every term by intent: video compression, photo compression, format conversion, metadata/privacy, audio, or storage.
4. Use Apple Search Ads exact-match ad groups (small test budgets) to identify terms that drive taps and downloads rather than merely impressions.
5. Choose a balanced metadata portfolio: a few high-volume head terms, several specific feature terms, and an unmistakable privacy differentiator.
6. Update only one hypothesis per release cycle. Log the old/new metadata, date, target terms, baseline, and result.

Do not use search volume alone as the deciding measure. A low-volume term with high conversion (for example, metadata removal) may be valuable, particularly on its matching custom product page.

## 8. Ratings, reviews, and support loop

### Prompt timing

Ask for an App Store rating only after a positive value moment:

- first successfully saved output;
- first completed batch with a meaningful saving; or
- third successful encode, if the user has not been prompted recently.

Never ask on onboarding, while encoding, following an error, or after a cancellation. Use Apple’s native review sheet and never ask for a specific star rating.

### Review operations

- During the first 90 days, reply to every review with a specific, human response.
- Prioritise recent one- and two-star reviews, especially failed encodes, unsupported formats, unexpected size results, and photo-library permission issues.
- Route repeated themes to a monthly product-quality review.
- Respond publicly when a fix has shipped; do not request personal files or private data in a public reply.

### Response templates

**Encoding failure:** “Sorry this didn’t complete. We’re investigating this format/device combination. If you’re comfortable sharing details, please use the in-app diagnostics option or contact support with the file type, iPhone model, and the profile you selected.”

**Expected size result:** “Thanks for trying Minamise. Savings depend on the original codec, resolution, duration, and quality setting. High Efficiency usually gives the smallest compatible video result; we appreciate the feedback and will keep improving the estimate.”

**Privacy question:** “Minamise processes media on-device and does not upload media to our servers. You can also use Strip Metadata Only to remove location, EXIF, and container metadata before sharing.”

## 9. Measurement and experimentation

### Weekly dashboard

Track, by storefront and acquisition source:

| Funnel stage | KPI | Why it matters |
| --- | --- | --- |
| Visibility | Search impressions and keyword position | Whether the metadata earns discovery |
| Interest | Product-page views and tap-through rate | Whether search result presentation works |
| Conversion | First-time downloads / product-page views | Core page effectiveness |
| Quality | Crashes, encode failures, support contacts | ASO cannot compensate for broken core flows |
| Activation | First successful output; first saved output | Whether downloads become value |
| Satisfaction | Rating, review volume, review themes | Conversion, ranking signals, product direction |

Maintain a simple changelog alongside the dashboard: listing change, date, hypothesis, targeted audience, and result. Never attribute an install lift to a screenshot change if an ad campaign, major app update, or seasonal event changed at the same time.

### Product Page Optimisation test order

Test one variable at a time, in this order:

1. **Screenshot order and first caption:** “Make large videos easy to share” versus “Private media compression on your iPhone.”
2. **Screenshot 2 breadth framing:** media types versus specific conversion formats.
3. **Screenshot 3 trust framing:** local processing versus metadata removal.
4. **Icon:** only after creative messaging is stable and there is sufficient traffic.

Apple allows Product Page Optimisation tests with up to three treatments and provides conversion/confidence reporting. Do not change icon and screenshots together if the purpose is to learn which caused the outcome. See [Apple’s Product Page Optimization overview](https://developer.apple.com/help/app-store-connect/create-product-page-optimization-tests/overview-of-product-page-optimization/) and [its analytics guidance](https://developer.apple.com/help/app-store-connect-analytics/acquisition/product-page-optimization/).

### Decision rules

- Give a screenshot test enough traffic to reach Apple’s confidence assessment; do not declare a winner based on a handful of installs.
- Keep a clearly superior treatment as the new baseline, then run the next test.
- Expect creative conversion changes sooner than keyword ranking movement. App Radar describes ASO as iterative and recommends watching rankings, impressions, and conversion after changes. [App Radar’s ASO guide](https://appradar.com/academy/what-is-app-store-optimization-aso)
- If conversion is weak, inspect the first screenshots and app quality before adding more keywords.

## 10. Localisation rollout

Start with US English, then use actual installs and page-view volume to choose markets. Do not translate keyword fields word-for-word; research what users in each market search for.

### Priority sequence

1. US English launch baseline.
2. English (Australia, United Kingdom, Canada): adapt spelling/phrasing only where research supports it; retain tested artwork initially.
3. First non-English pilot: select one market with meaningful organic demand and create a complete localisation—name/subtitle where appropriate, description, keyword field, screenshots, and custom page.
4. Expand only after the pilot shows a sustained conversion or organic-install lift.

For all localisations, preserve the central promise: local, private, free, ad-free media compression. Localise the intent and examples, not just words.

## 11. 90-day execution schedule

### Pre-launch (two to three weeks)

- [ ] Confirm all publicly hosted Support and Privacy URLs.
- [ ] Finish the default metadata draft and validate character/byte limits in App Store Connect.
- [ ] Complete the US competitor and keyword research sheet.
- [ ] Capture the six default-page screenshots using the fastlane workflow.
- [ ] Prepare App Store review notes explaining local processing, optional tips, and FFmpegKit attribution/source availability if relevant.
- [ ] Create an analytics dashboard and listing-change log.
- [ ] Prepare first-review and support-response ownership.

### Launch (week 1)

- [ ] Publish default product page with the launch metadata and six screenshots.
- [ ] Release only marketing claims that can be demonstrated in the app.
- [ ] Monitor App Store Connect analytics, crash data, diagnostics themes, and reviews daily.
- [ ] Fix launch-blocking encoding/import/export failures before adjusting ASO copy.

### Weeks 2–4

- [ ] Launch exact-match Apple Search Ads research campaigns for the defined intent clusters, if budget is available.
- [ ] Create the three custom product pages.
- [ ] Make rating prompt timing depend on successful saved output.
- [ ] Review funnel performance and the top five user-review/support themes.

### Days 31–60

- [ ] Start the first Product Page Optimisation test: screenshot-1 framing/order only.
- [ ] Refresh keywords only if early search/ad data identifies a clearly better term.
- [ ] Publish support content that answers the most common format/privacy questions.
- [ ] Assess whether a video-specific custom page converts more strongly than the default page.

### Days 61–90

- [ ] Adopt a winning test treatment where supported by data.
- [ ] Start the next single-variable creative test.
- [ ] Decide whether an English-market refinement or first non-English localisation is justified.
- [ ] Produce a quarterly ASO review: terms gained/lost, conversion trend, review themes, feature requests, and next-quarter experiments.

## 12. Future release: “Free Up Space” / large-video scan

This is a high-potential version update, not a launch promise. It would give Minamise a more obvious storage-reclamation job-to-be-done and a powerful future ASO message: **“Find the videos taking up the most space.”**

### Product guardrails before marketing it

- Ask for Photos permission with a clear explanation of the benefit.
- Scan and rank videos by file size and estimated reclaimable storage.
- Present recommendations and a review/selection list; do not silently compress or replace assets.
- Keep the original by default. If deletion is ever offered, require a separate, clearly explained user confirmation after verifying the new file saved successfully.
- Make the storage estimate conservative and disclose that actual savings vary.
- Maintain local-only processing and explain it in both the feature UI and release notes.

### Release ASO package once shipped

- Promotional text: “New: find your largest videos and reclaim space with private HEVC compression.”
- Screenshot 1 test: “Find the videos taking up the most space.”
- Custom page: “Free Up iPhone Storage.”
- Keyword candidates to research: `free space`, `large videos`, `storage cleaner`, `video size`, `storage manager`.
- Review prompt: after the user completes a scan, successfully compresses a recommended file, and sees a verified saving.

Do not call the feature an “automatic cleaner” unless the product has safe, user-approved automation and the claim accurately describes it.

## 13. Reference material

- [App Radar — What is App Store Optimization?](https://appradar.com/academy/what-is-app-store-optimization-aso)
- [Apple — App information reference](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information)
- [Apple — Platform version information, including keyword field](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)
- [Apple — Product Page Optimization overview](https://developer.apple.com/help/app-store-connect/create-product-page-optimization-tests/overview-of-product-page-optimization/)
- [Apple — Product Page Optimization analytics](https://developer.apple.com/help/app-store-connect-analytics/acquisition/product-page-optimization/)

