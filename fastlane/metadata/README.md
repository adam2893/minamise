# App Store metadata (deliver)

Source: `APP_STORE_OPTIMIZATION_PLAN.md` §§3–4.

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

Text localization ≠ app UI language. The binary can stay English.

## Screenshots

**Only** under `fastlane/screenshots/en-US/` and `en-AU/`.

Do **not** copy screenshots into every language folder. Extra locale screenshot dirs make `upload_screenshots` / `upload_listing` upload dozens of duplicate images and often hit App Store Connect 500s.

- New language listings → `fastlane upload_metadata` (text only).
- New/changed shots → keep them in en-US (and en-AU if needed), then `fastlane upload_screenshots`.

## Upload

```bash
# Validate character/byte limits
fastlane check_metadata

# Text only (name, subtitle, description, keywords, URLs, categories)
# Prefer this when adding/editing localizations.
source .env   # or export ASC_* 
fastlane upload_metadata

# Screenshots only (en-US / en-AU folders)
fastlane upload_screenshots

# Text + screenshots (use sparingly)
fastlane upload_listing
```

Does **not** submit for App Review. Confirm in App Store Connect, then submit manually.

## Fields

| File | Content |
|------|---------|
| `name.txt` | App name (≤30 chars) |
| `subtitle.txt` | Subtitle (≤30 chars) |
| `keywords.txt` | ASO keywords (≤100 **bytes**) |
| `description.txt` | Full description |
| `promotional_text.txt` | Promo strip (editable without new binary) |
| `release_notes.txt` | What’s New (skipped on first version) |
| `support_url.txt` / `privacy_url.txt` / `marketing_url.txt` | GitHub Pages |
| `../copyright.txt` | 2026 Adam Newbold |
| `../primary_category.txt` | PHOTO_AND_VIDEO |
| `../secondary_category.txt` | PRODUCTIVITY |
| `../review_information/` | App Review contact + demo notes |
