# GitHub Actions → TestFlight (no Xcode 26 on your Mac)

**Status:** Workflow healthy — used for 1.0.x TestFlight uploads (e.g. 1.0.2 build 12).  
**Project status:** [STATUS.md](../STATUS.md)

Your Mac stays on an older OS/Xcode. A **cloud Mac** builds with a new enough Xcode and uploads to TestFlight.

## 1. Put the project on GitHub

```bash
cd ~/Documents/ffmpeg-ios

# If not a git repo yet:
git init
git add .
git status   # confirm .env, AuthKey_*.p8, build/ are NOT listed
git commit -m "Minamise initial commit"

# Create empty repo on github.com, then:
git remote add origin https://github.com/YOUR_USER/minamise.git
git branch -M main
git push -u origin main
```

**Never commit:** `.env`, `fastlane/AuthKey_*.p8`, `build/`.  
(Already covered in `.gitignore`.)

---

## 2. Add GitHub secrets

Repo → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**

| Secret name | Value |
|-------------|--------|
| `ASC_KEY_ID` | `5MM3J3FUKV` |
| `ASC_ISSUER_ID` | `51ae058c-e717-4635-9da0-254a142cd2c6` |
| `ASC_KEY_P8` | **Full contents** of `fastlane/AuthKey_5MM3J3FUKV.p8` (open in TextEdit, copy all) |
| `BUILD_CERTIFICATE_BASE64` | See step 3 |
| `P12_PASSWORD` | Password you chose for the .p12 |

---

## 3. Export your Distribution certificate once (on your Mac)

You already have **Apple Distribution: Adam Newbold (VAL87J8F7C)**.

### Keychain Access
1. Open **Keychain Access**
2. **My Certificates**
3. Find **Apple Distribution: Adam Newbold**
4. Expand it → select the cert **and** the private key under it
5. Right‑click → **Export 2 items…**
6. Save as `dist.p12`, set a password you’ll remember
7. Convert to base64:

```bash
base64 -i ~/Desktop/dist.p12 | pbcopy
```

That copies a long string → paste into secret `BUILD_CERTIFICATE_BASE64`.  
Secret `P12_PASSWORD` = the password you set on the .p12.

Delete `dist.p12` from Desktop when done.

---

## 4. Run the workflow

1. GitHub repo → **Actions** → **TestFlight**
2. **Run workflow** → **Run workflow**
3. Wait ~10–20 minutes
4. Check [App Store Connect → TestFlight](https://appstoreconnect.apple.com)

---

## If it fails: “need iOS 26 SDK”

GitHub’s Mac image doesn’t have Xcode 26 yet. Options:

1. Wait until `macos-15` / `macos-14` images ship Xcode 26, re-run  
2. Change `runs-on:` in `.github/workflows/testflight.yml` when a newer image appears  
3. Use [Codemagic](https://codemagic.io) / [MacStadium](https://www.macstadium.com) with Xcode 26 today (paid free tiers vary)

---

## Minutes (Free plan, private repo)

- ~2,000 Actions minutes/month  
- macOS bills at **10×** → one 15 min build ≈ **150** minutes  
- Roughly **10–15 uploads/month** free  

Public repos are more generous.

---

## Local commands still work for development

```bash
# On your Mac — run on device / simulator (no App Store upload)
xcodegen generate
open Minamise.xcodeproj
```

Only **TestFlight / App Store** need the cloud Xcode 26 build.
