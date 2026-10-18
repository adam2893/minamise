import SwiftUI

/// In-app privacy policy (mirrors docs/PRIVACY.md so users can read offline).
struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Privacy Policy")
                    .font(.title2.bold())
                Text("Effective 29 July 2026")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Group {
                    section("Summary") {
                        bullet("Media is processed on your iPhone or iPad.")
                        bullet("No accounts, ads, or analytics SDKs.")
                        bullet("Your photos, videos, and audio are not uploaded to Minamise servers (there are none).")
                        bullet("Optional tips are handled by Apple In-App Purchase.")
                        bullet("Diagnostics stay on device unless you export and send them.")
                    }

                    section("Media you select") {
                        paragraph("When you pick files from Files, Photos, or the Share Extension, Minamise reads them only to encode, convert, or strip metadata, and to write the result you choose.")
                        paragraph("Processing is local (AVFoundation / VideoToolbox and bundled FFmpegKit). Temporary copies may live in the app sandbox and are cleaned up during normal use.")
                    }

                    section("Photo Library") {
                        paragraph("Minamise may ask for permission to add items when you save to Photos. Selection uses the system picker; full library access is not required for everyday use.")
                    }

                    section("Settings") {
                        paragraph("Simple preferences (onboarding, appearance, savings totals, batch presets) are stored on device with standard iOS storage such as UserDefaults.")
                    }

                    section("Optional tips") {
                        paragraph("Payments are processed by Apple. Minamise only learns purchase status so it can thank you. Tips never unlock features or change quality.")
                    }

                    section("Diagnostics") {
                        paragraph("A local log may include device model, iOS and app version, encode settings, and redacted errors. Nothing is uploaded automatically. Media is never included. You choose if and how to share an export.")
                    }

                    section("What we don’t collect") {
                        paragraph("No user accounts, no advertising identifiers for tracking, no third-party analytics cloud by default, and no sale of personal information.")
                    }

                    section("Third-party software") {
                        paragraph("FFmpegKit (LGPL) is bundled for some formats. See About → Third-Party for source links. System frameworks are provided by Apple.")
                    }

                    section("Contact") {
                        paragraph("Questions: use Support in About, or the support URL on the App Store listing.")
                    }
                }

                Link(destination: AppInfo.privacyPolicyURL) {
                    Label("Open hosted privacy policy", systemImage: "safari")
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(.background)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Helpers

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            content()
        }
    }

    private func paragraph(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func bullet(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.body)
    }
}

#Preview {
    NavigationStack {
        PrivacyPolicyView()
    }
}
