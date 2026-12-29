# App Store metadata (deliver)

**Status:** Locales live on ASC · 1.0.0 in review · What’s New files ready for 1.0.2  
**See also:** [STATUS.md](../../STATUS.md), [APP_STORE_OPTIMIZATION_PLAN.md](../../APP_STORE_OPTIMIZATION_PLAN.md)

## Locales (listing text)

| Folder | Language / market |
|--------|-------------------|
| `en-US/` | English (US) — primary |
| `en-AU/` | English (Australia) |
| `ja/` | Japanese |
| `zh-Hans/` | Simplified Chinese |
| `ko/` | Korean |
| `th/` | Thai |
| `id/` | Indonesian |
| `pt-BR/` | Portuguese (Brazil) |
| `fr-FR/` | French (France) |
| `es-ES/` | Spanish (Spain) |

**Philippines and other English storefronts** use `en-US` (no separate locale).

Text localization ≠ app UI language. The binary is English.

## Screenshots

**Only** under `fastlane/screenshots/en-US/` and `en-AU/`.

Do **not** copy screenshots into every language folder. Extra locale screenshot dirs make uploads huge and often hit App Store Connect 500s.

- New language listings → `fastlane upload_metadata` (text only).
- New/changed shots → keep them in en-US (and en-AU if needed), then `fastlane upload_screenshots`.

Current set: iPhone 16 Pro Max (6.9") + iPad Pro 13" (M4). iPhone 16 Plus optional (Pro Max covers requirement).

## Upload

```bash
source .env   # ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH

fastlane check_metadata
fastlane upload_metadata      # text only — preferred for locale edits
fastlane upload_screenshots   # en-US / en-AU only
fastlane upload_listing       # text + screenshots (use sparingly)
```

Does **not** submit for App Review. Confirm in App Store Connect, then submit manually.

**Note:** `release_notes` may be skipped by deliver while ASC still treats the app as first version; paste What’s New in the ASC UI for 1.0.2+ if needed.

**Review contact:** `review_information/` needs `phone_number.txt` (`+…`) before full review-info upload succeeds.

## Fields

| File | Limit |
|------|--------|
| `name.txt` | ≤30 chars |
| `subtitle.txt` | ≤30 chars |
| `keywords.txt` | ≤100 **bytes** |
| `description.txt` | ≤4000 chars |
| `promotional_text.txt` | ≤170 chars |
| `release_notes.txt` | What’s New |
| URLs | privacy / support / marketing (GitHub Pages) |
| `../copyright.txt` | 2026 Adam Newbold |
| `../primary_category.txt` | PHOTO_AND_VIDEO |
| `../secondary_category.txt` | PRODUCTIVITY |
