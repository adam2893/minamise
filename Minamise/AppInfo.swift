import Foundation

/// App identity, legal links, and third-party notices.
///
/// Minamise app code is proprietary. Bundled FFmpegKit remains LGPL-3.0 —
/// that library still requires attribution and source availability for *itself*.
enum AppInfo {
    static let displayName = "Minamise"

    /// App license (not open source).
    static let licenseShort = "Proprietary"

    /// Copyright line for About.
    static let copyright = "© \(Calendar.current.component(.year, from: Date())) Adam Newbold. All rights reserved."

    // MARK: - Public URLs (host docs/PRIVACY.md + docs/SUPPORT.md, then update if needed)

    /// Public privacy policy — required by App Store Connect.
    /// Hosted on GitHub Pages: https://adam2893.github.io/minamise/privacy/
    static let privacyPolicyURL = URL(string: "https://adam2893.github.io/minamise/privacy/")!

    /// Public support page — required by App Store Connect.
    /// Hosted on GitHub Pages: https://adam2893.github.io/minamise/support/
    static let supportURL = URL(string: "https://adam2893.github.io/minamise/support/")!

    /// Optional mailto for in-app contact.
    static let supportEmailURL = URL(string: "mailto:hello@adamnewbold.uk?subject=Minamise%20Support")!

    static var privacyPolicyHostDisplay: String {
        privacyPolicyURL.host.map { $0 + privacyPolicyURL.path } ?? privacyPolicyURL.absoluteString
    }

    static var supportHostDisplay: String {
        supportURL.host.map { $0 + supportURL.path } ?? supportURL.absoluteString
    }

    /// Bundled FFmpegKit (LGPL-3.0). Source must remain available for that library.
    static let ffmpegKitLicenseShort = "LGPL-3.0"
    static let ffmpegKitSourceURL = URL(string: "https://github.com/maitrungduc1410/ffmpeg-kit")!

    static var ffmpegKitSourceDisplay: String {
        guard let host = ffmpegKitSourceURL.host else {
            return ffmpegKitSourceURL.absoluteString
        }
        let path = ffmpegKitSourceURL.path
        return (path.isEmpty || path == "/") ? host : host + path
    }

    /// Minimal LGPL third-party notice (library only — not the app).
    static let thirdPartyNotice =
        "Includes FFmpegKit (\(ffmpegKitLicenseShort)). That library’s source is available at the link below; you may replace or relink it under the LGPL."

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}
