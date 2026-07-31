# TestFlight upload authentication

## What happened

`fastlane beta` **built successfully**:

- IPA: `build/Minamise.ipa`
- Archive + dSYM OK  

Upload failed:

```text
Failed to get authorization for username 'adamnewbold93@gmail.com' and password
```

Apple **does not accept your normal Apple ID password** for `altool` / transporter when 2FA is on. You need either:

1. **App Store Connect API key** (recommended), or  
2. An **app-specific password**

---

## Option A — API key (recommended)

1. Open [App Store Connect → Users and Access → Integrations → App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api)
2. Request access if needed, then **Generate API Key**
   - Name: `fastlane`
   - Access: **App Manager** (or Admin)
3. Copy the **Issuer ID** (top of the page)
4. Download `AuthKey_XXXXXXXXXX.p8` (**once only** — store it safely)
5. In Terminal (add to `~/.zshrc` if you want it permanent):

```bash
# Use your real values:
export ASC_KEY_ID="XXXXXXXXXX"                          # from the key filename / portal
export ASC_ISSUER_ID="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
export ASC_KEY_PATH="$HOME/Documents/ffmpeg-ios/fastlane/AuthKey_XXXXXXXXXX.p8"
```

6. Move the `.p8` into the project (gitignored):

```bash
mv ~/Downloads/AuthKey_XXXXXXXXXX.p8 ~/Documents/ffmpeg-ios/fastlane/
```

7. Upload the IPA you already have (**no rebuild**):

```bash
cd ~/Documents/ffmpeg-ios
fastlane upload_ipa
```

---

## Option B — App-specific password

1. [appleid.apple.com](https://appleid.apple.com) → Sign-In and Security → **App-Specific Passwords**
2. Create one named `fastlane`
3. Export:

```bash
export FASTLANE_USER="adamnewbold93@gmail.com"
export FASTLANE_APPLE_APPLICATION_SPECIFIC_PASSWORD="xxxx-xxxx-xxxx-xxxx"
```

4. Then:

```bash
fastlane upload_ipa
```

---

## Lanes

| Command | What it does |
|---------|----------------|
| `fastlane beta` | bump + archive + upload |
| `fastlane archive` | bump + archive only |
| `fastlane upload_ipa` | upload `build/Minamise.ipa` only |

Do **not** commit `.p8` keys or `.env` files (already in `.gitignore`).
