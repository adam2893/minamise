fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios version

```sh
[bundle exec] fastlane ios version
```

Show current marketing version + build number

### ios bump_build

```sh
[bundle exec] fastlane ios bump_build
```

Increment build number (CFBundleVersion) by 1 - run before every TestFlight/App Store upload

### ios bump_version

```sh
[bundle exec] fastlane ios bump_version
```

Bump marketing version (patch|minor|major). Also bumps build by 1.

Usage: fastlane bump_version type:patch

### ios set_version

```sh
[bundle exec] fastlane ios set_version
```

Set exact versions. Usage: fastlane set_version marketing:1.2.0 build:42

### ios screenshots

```sh
[bundle exec] fastlane ios screenshots
```

Generate App Store screenshots (Snapfile devices) + fix pixel sizes

### ios screenshots_iphone

```sh
[bundle exec] fastlane ios screenshots_iphone
```

Screenshots on iPhone 16 Pro Max only (faster while iterating)

### ios fix_screenshots

```sh
[bundle exec] fastlane ios fix_screenshots
```

Resize/remove screenshots that App Store Connect would reject

### ios upload_screenshots

```sh
[bundle exec] fastlane ios upload_screenshots
```

Upload screenshots only to App Store Connect (validates sizes first)

### ios upload_metadata

```sh
[bundle exec] fastlane ios upload_metadata
```

Upload App Store listing text only (name, subtitle, description, keywords, URLs)

### ios upload_listing

```sh
[bundle exec] fastlane ios upload_listing
```

Upload metadata + screenshots (no binary, no submit)

### ios check_metadata

```sh
[bundle exec] fastlane ios check_metadata
```

Preview local metadata limits (does not upload)

### ios setup_signing

```sh
[bundle exec] fastlane ios setup_signing
```

Register App IDs + App Group on the Developer Portal (one-time)

### ios beta

```sh
[bundle exec] fastlane ios beta
```

Bump build, archive Release, upload to TestFlight

### ios archive

```sh
[bundle exec] fastlane ios archive
```

Bump build, archive Release (ipa only - no upload)

### ios archive_only

```sh
[bundle exec] fastlane ios archive_only
```

Archive only (no version bump) - useful after fixing signing

### ios upload_ipa

```sh
[bundle exec] fastlane ios upload_ipa
```

Upload existing build/Minamise.ipa to TestFlight (no rebuild)

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
