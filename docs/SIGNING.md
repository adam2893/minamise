# Code signing & TestFlight (Minamise)

## What went wrong with `fastlane beta`

| Step | Result |
|------|--------|
| `bump_build` | OK (build → 4) |
| **Archive** | **Succeeded** |
| **Export IPA** | **Failed** |

Error:

```text
exportArchive No profiles for 'com.adamnewbold.minamise' were found
exportArchive No profiles for 'com.adamnewbold.minamise.share' were found
```

You already have certificates:

- Apple Development
- Apple Distribution (`VAL87J8F7C`)

But **no App Store provisioning profiles** exist yet for the two bundle IDs. Archive can succeed; packaging the `.ipa` needs distribution profiles.

---

## One-time setup (do this in Xcode — easiest)

1. Open `Minamise.xcodeproj` in Xcode.
2. Select target **Minamise** → **Signing & Capabilities**
   - ☑ Automatically manage signing  
   - Team: **Adam Newbold (VAL87J8F7C)**  
   - Bundle ID: `com.adamnewbold.minamise`
3. Select target **MinamiseShare** → same team  
   - Bundle ID: `com.adamnewbold.minamise.share`
4. Add capability **App Groups** on **both** targets if missing:  
   `group.com.adamnewbold.minamise`
5. Let Xcode finish “Creating provisioning profile…”.  
   Fix any red errors (usually: register device, or create App ID).
6. **Product → Archive** once in Xcode (optional sanity check).  
   Then **Distribute App → App Store Connect** or use fastlane again.

### Developer Portal checklist

[developer.apple.com/account](https://developer.apple.com/account) → Identifiers:

| Identifier | Type | Capabilities |
|------------|------|----------------|
| `com.adamnewbold.minamise` | App | App Groups |
| `com.adamnewbold.minamise.share` | App | App Groups |
| `group.com.adamnewbold.minamise` | App Group | — |

App Store Connect → My Apps → create **Minamise** if it doesn’t exist (`com.adamnewbold.minamise`).

---

## Then run fastlane again

```bash
# Does not bump version again if you only need a new ipa:
fastlane archive_only

# Or full TestFlight path (bumps build every time):
fastlane beta
```

Fastlane is configured with:

- Automatic signing  
- `-allowProvisioningUpdates` (Xcode may create/download profiles during export)

---

## Optional CLI registration

```bash
fastlane setup_signing
```

Prompts for Apple ID; registers App IDs via `produce`. You still need App Group linked on both IDs in the portal (or via Xcode capabilities).

---

## Certificates you have (OK)

```text
Apple Development: Adam Newbold (...)
Apple Distribution: Adam Newbold (VAL87J8F7C)
```

No need to recreate certs — only **profiles** (and App IDs if missing).
