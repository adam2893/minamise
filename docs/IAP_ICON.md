# In-App Purchase icon (tip jar)

**Status:** Three consumable tips exist on ASC (`READY_TO_SUBMIT`). IAP **Image** (1024) may still be missing/locked.  
**Project status:** [STATUS.md](../STATUS.md)

## Why the system sheet has no Minamise icon

The **Apple payment sheet** does **not** read your Xcode App Icon for IAP rows the way you might expect during local/Sandbox testing.

| Source | What it controls |
|--------|------------------|
| **App Store Connect → each IAP → Image** (1024×1024) | Icon on payment sheet / promotions (after Apple processes it) |
| **App Icon** in the app | Home screen; often used once the app is live |
| **StoreKit Configuration** (Xcode local) | Often **no** real icon |
| **In-app tip list** | Our `TipIcon` asset (always shows Minamise) |

## Current ASC state (checked via API)

All three tips exist and are `READY_TO_SUBMIT`:

- `com.adamnewbold.minamise.tip.small`
- `com.adamnewbold.minamise.tip.medium`
- `com.adamnewbold.minamise.tip.large`

They already have **App Store Review screenshots** (phone screenshots).  
They do **not** yet have the separate **IAP Image** used for the purchase UI.

API upload returned: **“Cannot create new image, change pending review.”**  
So ASC is locking image edits until the pending IAP/app change is cleared or approved.

## What you should do in App Store Connect (UI)

1. Open [App Store Connect](https://appstoreconnect.apple.com) → **Minamise**
2. **Monetization** → **In-App Purchases**
3. Open **Small Tip** (repeat for Medium / Large)
4. Scroll to **Image** (not Review Screenshot)
5. Upload a **1024×1024** PNG (no transparency)  
   Ready file in repo: `fastlane/iap_images/tip_icon_1024.png` (copy of your app icon)
6. Save. If the field is greyed out, wait until the current “pending review” state ends, or submit the IAPs with the app.

## After upload

- Icons can take time to propagate.
- **Simulator + StoreKit Configuration** may still omit them.
- **TestFlight / App Store** builds show them more reliably once ASC has the Image and (for promos) App Review has accepted the IAP.

## In-app list

`SupportView` shows `TipIcon` next to each tip so the tip jar always looks branded, even when the system sheet does not.
