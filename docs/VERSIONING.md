# Versioning (Apple QA1827)

Minamise uses **Apple Generic Versioning** so build/marketing numbers stay consistent across the app and Share Extension.

Reference: [QA1827 — Automating Version and Build Numbers Using agvtool](https://developer.apple.com/library/content/qa/qa1827/_index.html)

**Current (31 Jul 2026):** see [STATUS.md](../STATUS.md) — marketing **1.0.2** in repo; TestFlight build **12**; App Review on **1.0.0**. CI bumps build from ASC on each `fastlane beta`.

## What the two numbers mean

| Name | Info.plist key | Example | When to change |
|------|----------------|---------|----------------|
| **Marketing version** | `CFBundleShortVersionString` | `1.0.0` | User-facing release (App Store “Version”) |
| **Build number** | `CFBundleVersion` | `12` | **Every** upload to TestFlight / App Store (must be unique and increasing) |

## Project setup (already done)

1. `VERSIONING_SYSTEM = apple-generic`
2. `MARKETING_VERSION` + `CURRENT_PROJECT_VERSION` in `project.yml` (source of truth)
3. Info.plist keys use:
   - `$(MARKETING_VERSION)`
   - `$(CURRENT_PROJECT_VERSION)`
4. Share Extension uses the same settings (xcodegen project-level)

## Commands (preferred: fastlane)

From the project root:

```bash
# Show current numbers
fastlane version

# Before every TestFlight / App Store binary upload
fastlane bump_build          # 12 → 13

# When you ship a new user-facing version
fastlane bump_version type:patch   # 1.0.0 → 1.0.1 (+ build++)
fastlane bump_version type:minor   # 1.0.1 → 1.1.0 (+ build++)
fastlane bump_version type:major   # 1.1.0 → 2.0.0 (+ build++)

# Set exact values
fastlane set_version marketing:1.2.0 build:40

# Archive (auto bump_build first)
fastlane archive

# TestFlight (auto bump_build + upload)
fastlane beta
```

Each bump:

1. Updates `project.yml`
2. Runs `xcodegen generate`
3. Runs `agvtool` (QA1827)
4. Keeps Info.plist on `$(…)` placeholders

## Manual agvtool (optional)

Quit Xcode, `cd` to the folder with `Minamise.xcodeproj`, then:

```bash
# Next integer build
xcrun agvtool next-version -all

# Specific build
xcrun agvtool new-version -all 42

# Marketing version
xcrun agvtool new-marketing-version 1.1.0

# Inspect
xcrun agvtool what-version
xcrun agvtool what-marketing-version
```

If you use agvtool by hand, also update `project.yml` (or run `fastlane set_version …`) so the next `xcodegen generate` does not reset numbers.

## Rules of thumb

- **Never reuse a build number** already uploaded to App Store Connect.
- Bump **build** for every binary; bump **marketing** only when the store version string should change.
- Don’t bump on every local Debug run — only before distribution.
