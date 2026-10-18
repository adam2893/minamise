import SwiftUI

struct AboutView: View {
    @State private var copiedDiagnostics = false
    @State private var diagnosticsItem: IdentifiableURL?
    @State private var language = AppLanguage.stored()
    @State private var languageChanged = false
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: "\(AppInfo.shortVersion) (\(AppInfo.buildNumber))")
                LabeledContent("License", value: AppInfo.licenseShort)
                Text(AppInfo.copyright)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Minamise")
            }

            Section {
                Picker("Appearance", selection: $appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Appearance")
            }

            Section {
                Picker("Language", selection: $language) {
                    ForEach(AppLanguage.allCases) { option in
                        Text(option.endonym).tag(option)
                    }
                }
                if languageChanged {
                    Label("Reopen Minamise to apply.", systemImage: "arrow.clockwise")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Language")
            } footer: {
                Text("System follows your device language. A change applies after you reopen the app.")
            }

            Section {
                NavigationLink {
                    PrivacyPolicyView()
                } label: {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
                Link(destination: AppInfo.privacyPolicyURL) {
                    Label("Privacy Policy (web)", systemImage: "safari")
                }
                Link(destination: AppInfo.supportURL) {
                    Label("Support website", systemImage: "questionmark.circle")
                }
                Link(destination: AppInfo.supportEmailURL) {
                    Label("Email support", systemImage: "envelope")
                }
            } header: {
                Text("Legal & Help")
            } footer: {
                Text("Privacy and support open in Safari. Email opens your mail app.")
            }

            Section {
                NavigationLink {
                    SupportView()
                } label: {
                    Label("Support development", systemImage: "heart")
                }
                Text("Optional tips only. All features stay free.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Tip jar")
            }

            Section {
                LabeledContent("Events logged", value: "\(Diagnostics.shared.entryCount)")

                Button {
                    if let url = try? Diagnostics.shared.exportReportFile() {
                        diagnosticsItem = IdentifiableURL(url: url)
                    }
                } label: {
                    Label("Export Diagnostics", systemImage: "square.and.arrow.up")
                }

                Button {
                    UIPasteboard.general.string = Diagnostics.shared.exportReport()
                    copiedDiagnostics = true
                } label: {
                    Label(
                        copiedDiagnostics
                            ? String(localized: "Copied")
                            : String(localized: "Copy Diagnostics"),
                        systemImage: copiedDiagnostics ? "checkmark" : "doc.on.clipboard"
                    )
                }

                Button(role: .destructive) {
                    Diagnostics.shared.clear()
                    copiedDiagnostics = false
                } label: {
                    Label("Clear Diagnostics", systemImage: "trash")
                }
            } header: {
                Text("Diagnostics")
            } footer: {
                Text("Local only — never uploaded automatically. Reports include device info, encode settings, and redacted error logs. No media files or full paths.")
            }

            Section {
                Text(AppInfo.thirdPartyNotice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Link(destination: AppInfo.ffmpegKitSourceURL) {
                    LabeledContent("FFmpegKit source", value: AppInfo.ffmpegKitSourceDisplay)
                }
            } header: {
                Text("Third-Party")
            }
        }
        .readableWidth()
        .navigationTitle("About")
        .onChange(of: language) { oldValue, newValue in
            guard oldValue != newValue else { return }
            newValue.apply()
            languageChanged = true
        }
        .sheet(item: $diagnosticsItem) { item in
            ActivityView(items: [item.url])
        }
    }
}
