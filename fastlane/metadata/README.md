# App Store metadata (deliver)

Source: `APP_STORE_OPTIMIZATION_PLAN.md` §§3–4.

## Locales

| Folder | Purpose |
|--------|---------|
| `en-US/` | US English listing |
| `en-AU/` | Same copy (app primary locale is en-AU) |

## Upload

```bash
# Validate character/byte limits
fastlane check_metadata

# Text only (name, subtitle, description, keywords, URLs, categories)
export ASC_KEY_ID=...
export ASC_ISSUER_ID=...
export ASC_KEY_PATH=...
fastlane upload_metadata

# Text + screenshots
fastlane upload_listing

# Screenshots only
fastlane upload_screenshots
```

Does **not** submit for App Review. Confirm everything in App Store Connect, then submit manually (or add a dedicated lane later).

## Fields

| File | Content |
|------|---------|
| `name.txt` | Minamise: Compress Media |
| `subtitle.txt` | Shrink videos, photos & audio |
| `keywords.txt` | ASO keyword field (≤100 bytes) |
| `description.txt` | Full description |
| `promotional_text.txt` | Promo strip (editable without new binary) |
| `release_notes.txt` | What’s New |
| `support_url.txt` / `privacy_url.txt` / `marketing_url.txt` | GitHub Pages |
| `../copyright.txt` | 2026 Adam Newbold |
| `../primary_category.txt` | PHOTO_AND_VIDEO |
| `../secondary_category.txt` | PRODUCTIVITY |
| `../review_information/notes.txt` | App Review demo notes |
