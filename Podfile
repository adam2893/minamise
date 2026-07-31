# Minamise · CocoaPods manifest
#
# ⚠️  STATUS AS OF JULY 2026: this Podfile is included for reference but does
# NOT currently produce a working build. See the block comment below.
#
# The recommended path today is to skip `pod install` and run the app with the
# HardwareEncoder (H.264 / HEVC) only. The FFmpegEngine in Minamise/ is
# structured against the documented FFmpegKit C/Obj-C API and will activate
# once a working binary source is wired in.
# ---------------------------------------------------------------------

platform :ios, '17.0'

# ffmpeg-kit-ios-full ships as static frameworks. Static linkage is the
# straightforward way to satisfy the LGPL relinking clause.
use_frameworks! :linkage => :static
inhibit_all_warnings!

target 'Minamise' do

  # === Original ffmpeg-kit (LGPL, retired) ===
  #
  # `pod install` against the trunk pod currently fails with HTTP 404:
  #
  #   curl: (56) The requested URL returned error: 404
  #   https://github.com/arthenica/ffmpeg-kit/releases/download/v6.0/
  #     ffmpeg-kit-full-6.0-ios-xcframework.zip
  #
  # The pod name survives on CocoaPods trunk, but the upstream release
  # artifacts were removed when tanersener retired the project.
  #
  # Uncomment to try, but expect a 404 until someone re-mirrors the binary:
  #
  #   pod 'ffmpeg-kit-ios-full', '~> 6.0'

  # === maitrungduc1410 fork (MIT, active) ===
  #
  # The actively-maintained fork lives at:
  #   https://github.com/maitrungduc1410/ffmpegkit-ios
  #
  # It is NOT a drop-in replacement. Differences:
  #   - Pod name is `ffmpeg-mobile-min` (not `ffmpeg-kit-ios-min/full`).
  #   - Only the `min` and `https` variants are published as CocoaPods pods.
  #     No `full` equivalent — the build configuration is hardcoded to "min".
  #   - License is MIT, not LGPL.
  #   - Latest tag: `min/6.0.2` (June 2025).
  #
  # If the codec set of `min` is enough for your needs (basic ffmpeg, no
  # libvpx-vp9 / libaom-av1 / lame), you can use the fork with:
  #
  #   pod 'ffmpeg-mobile-min',
  #     :git => 'https://github.com/maitrungduc1410/ffmpegkit-ios.git',
  #     :tag => 'min/6.0.2'

  # === Vendoring the binary yourself ===
  #
  # If you need the LGPL `full` variant with all codecs:
  #   1. Download a trusted mirror of ffmpeg-kit-full-6.0-ios-xcframework.zip
  #   2. Drop the .xcframeworks into a `Vendor/FFmpegKit/` directory in this
  #      repo.
  #   3. Add them to the Minamise target in xcodegen `project.yml` via
  #      `dependencies: - sdk: ...` and the `Vendor/` path under `sources:`.
  #   4. Delete this Podfile section. CocoaPods is no longer involved.

end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
      config.build_settings['EXCLUDED_ARCHS[sdk=iphonesimulator*]'] = ''
    end
  end
end