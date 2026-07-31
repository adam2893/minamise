import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

/// Minamise main view.
///
/// Design rules (from AGENTS.md):
///   - Native components only: NavigationStack, Form, Picker, standard Buttons.
///   - Semantic system colours, default system font, no neon/glass/glow.
///   - .borderedProminent for primary, .bordered for secondary.
struct ContentView: View {

    @EnvironmentObject private var viewModel: MinamiseViewModel
    @State private var isFileImporterPresented = false
    @State private var isFileExporterPresented = false
    @State private var diagnosticsShareURL: URL?
    @AppStorage("appearanceMode") private var appearanceMode: AppearanceMode = .system

    /// Profiles to show based on detected media type (or strip-only for mixed batches).
    private var availableKinds: [EncodingProfile.Kind] {
        var kinds: [EncodingProfile.Kind]
        if viewModel.jobs.isEmpty {
            kinds = EncodingProfile.Kind.allCases.filter { !$0.isUniversal }
        } else if let type = viewModel.detectedMediaType {
            kinds = EncodingProfile.Kind.allCases.filter { kind in
                if kind.isUniversal { return false }
                // Extract-from-video presets are typed as audio but apply to video sources.
                switch kind {
                case .extractAudio, .extractAudioAAC, .extractAudioWAV:
                    return type == .video
                default:
                    return kind.mediaType == type
                }
            }
        } else {
            // Unknown / mixed types — only universal presets (e.g. strip metadata).
            kinds = []
        }
        // Always offer strip-metadata-only.
        if !kinds.contains(.stripMetadataOnly) {
            kinds.append(.stripMetadataOnly)
        }
        return kinds
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {
                savingsDashboardSection
                sourceSection
                if !viewModel.jobs.isEmpty {
                    batchListSection
                }
                profileSection
                if viewModel.detectedMediaType == .video || viewModel.detectedMediaType == nil {
                    destinationSection
                }
                if viewModel.selectedProfile.id.hasQualitySlider {
                    qualitySection
                }
                if viewModel.selectedProfile.id.supportsTrim && viewModel.jobs.count == 1 {
                    trimSection
                }
                if viewModel.selectedProfile.id.supportsTargetSize && viewModel.jobs.count == 1 {
                    targetSizeSection
                }
                if viewModel.jobs.count == 1 && !viewModel.multiOutputKinds.isEmpty {
                    multiOutputSection
                }
                savingsSection
                advancedSection
                if viewModel.jobs.count == 1 {
                    multiOutputToggleSection
                }
                batchPresetsSection
                actionSection
                if viewModel.isBatch {
                    batchResultsSection
                } else if let url = viewModel.resultURL {
                    outputSection(url: url)
                }
                if let err = viewModel.errorMessage { errorSection(message: err) }
            }
            .navigationTitle("Minamise")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Appearance", selection: $appearanceMode) {
                            ForEach(AppearanceMode.allCases) { mode in
                                Text(mode.label).tag(mode)
                            }
                        }
                    } label: {
                        Image(systemName: "circle.lefthalf.filled")
                            .accessibilityLabel("Appearance")
                    }

                    NavigationLink { AboutView() } label: {
                        Image(systemName: "info.circle")
                            .accessibilityLabel("About Minamise")
                    }
                }
            }
            .preferredColorScheme(appearanceMode.colorScheme)
            .sheet(item: Binding(
                get: { diagnosticsShareURL.map(IdentifiableURL.init) },
                set: { diagnosticsShareURL = $0?.url }
            )) { item in
                ActivityView(items: [item.url])
            }
            .fileImporter(
                isPresented: $isFileImporterPresented,
                allowedContentTypes: MediaImporter.allowedContentTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    viewModel.handleImportedURLs(urls)
                case .failure(let error):
                    viewModel.handleImporterError(error)
                }
            }
            .fileExporter(
                isPresented: $isFileExporterPresented,
                item: viewModel.pendingExportURL,
                contentTypes: exporterContentTypes
            ) { result in
                switch result {
                case .success(let url):
                    viewModel.progress = .succeeded(message: "Saved ✓")
                    viewModel.resultURL = url
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError {
                        viewModel.errorMessage = "Couldn't save: \(error.localizedDescription)"
                        viewModel.resultURL = viewModel.pendingExportURL
                    }
                }
                viewModel.pendingExportURL = nil
            }
            .onChange(of: viewModel.profileKind) { _, _ in viewModel.recalculateEstimate() }
            .onChange(of: viewModel.qualityFraction) { _, _ in viewModel.recalculateEstimate() }
            .onChange(of: viewModel.pendingExportURL) { _, url in
                if url != nil { isFileExporterPresented = true }
            }
        }
    }

    /// UTTypes for the file exporter, based on the output format.
    private var exporterContentTypes: [UTType] {
        let ext = viewModel.pendingExportURL?.pathExtension.lowercased() ?? ""
        switch ext {
        case "mp4", "m4v":  return [.mpeg4Movie]
        case "mov":         return [.quickTimeMovie]
        case "jpg", "jpeg": return [.jpeg]
        case "png":         return [.png]
        case "heic":        return [.heic]
        case "mp3":         return [.mp3]
        case "m4a", "aac":  return [.mpeg4Audio]
        case "ogg":         return [UTType(filenameExtension: "ogg") ?? .audio]
        case "flac":        return [UTType(filenameExtension: "flac") ?? .audio]
        default:            return [.data]
        }
    }

    // MARK: Savings dashboard

    private var savingsDashboardSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(viewModel.totalSavedDisplay)
                        .font(.title2.bold())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Files minamised")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(viewModel.totalFilesDisplay)")
                        .font(.title2.bold())
                }
            }
        } header: {
            Text("Your Savings")
        }
    }

    // MARK: Destination section

    private var destinationSection: some View {
        Section {
            Picker("Destination", selection: Binding(
                get: { viewModel.destination },
                set: { viewModel.applyDestination($0) }
            )) {
                ForEach(Destination.allCases) { dest in
                    Text(dest.displayName).tag(dest)
                }
            }
            .pickerStyle(.menu)
            .disabled(viewModel.isEncoding)

            Text(viewModel.destination.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if viewModel.destination.maxResolution > 0 {
                Label("Max resolution: \(viewModel.destination.maxResolution)p", systemImage: "aspectratio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Destination")
        }
    }

    // MARK: Trim section

    private var trimSection: some View {
        Section {
            VStack(spacing: 8) {
                HStack {
                    Text("Start")
                        .font(.caption)
                    Spacer()
                    Text(formatTime(viewModel.trimStart))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.trimStart, in: 0...max(viewModel.durationSeconds ?? 0, 0.1)) {
                    Text("Start")
                }
                .disabled(viewModel.isEncoding || (viewModel.durationSeconds ?? 0) == 0)

                HStack {
                    Text("End")
                        .font(.caption)
                    Spacer()
                    Text(viewModel.trimEnd > 0 ? formatTime(viewModel.trimEnd) : "End")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.trimEnd, in: 0...max(viewModel.durationSeconds ?? 0, 0.1)) {
                    Text("End")
                }
                .disabled(viewModel.isEncoding || (viewModel.durationSeconds ?? 0) == 0)

                if viewModel.trimStart > 0 || viewModel.trimEnd > 0 {
                    HStack {
                        Label("Trimmed: \(formatTime(viewModel.trimStart)) – \(viewModel.trimEnd > 0 ? formatTime(viewModel.trimEnd) : "end")",
                              systemImage: "scissors")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset") {
                            viewModel.trimStart = 0
                            viewModel.trimEnd = 0
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                    }
                }
            }
        } header: {
            Text("Trim")
        }
    }

    // MARK: Target size section

    private var targetSizeSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { viewModel.targetFileSizeMB > 0 },
                set: { viewModel.targetFileSizeMB = $0 ? 10 : 0 }
            )) {
                Label("Target File Size", systemImage: "target")
            }
            .disabled(viewModel.isEncoding)

            if viewModel.targetFileSizeMB > 0 {
                HStack {
                    Slider(value: $viewModel.targetFileSizeMB, in: 1...100, step: 1)
                        .disabled(viewModel.isEncoding)
                    Text(String(format: "%.0f MB", viewModel.targetFileSizeMB))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 50)
                }
                Text("App will estimate bitrate to hit this size. Quality slider is ignored when target size is on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Target Size")
        }
    }

    // MARK: Batch presets

    private var batchPresetsSection: some View {
        Section {
            if viewModel.savedBatchPresets.isEmpty {
                Text("Save your current settings as a preset for quick reuse.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.savedBatchPresets) { preset in
                    Button {
                        viewModel.applyBatchPreset(preset)
                    } label: {
                        HStack {
                            Text(preset.name)
                            Spacer()
                            Text(preset.destination)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isEncoding)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            viewModel.deleteBatchPreset(preset)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            NavigationLink {
                SavePresetView(viewModel: viewModel)
            } label: {
                Label("Save Current as Preset", systemImage: "bookmark")
            }
            .disabled(viewModel.isEncoding)
        } header: {
            Text("My Presets")
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let m = Int(seconds) / 60
        let s = Int(seconds) % 60
        return "\(m):\(String(format: "%02d", s))"
    }

    // MARK: Multi-output

    private var multiOutputToggleSection: some View {
        Section {
            DisclosureGroup {
                Text("Produce multiple formats from one file. Each format encodes separately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(EncodingProfile.Kind.allCases.filter { !$0.isUniversal && $0.mediaType == (viewModel.detectedMediaType ?? .video) }) { kind in
                    Toggle(isOn: Binding(
                        get: { viewModel.multiOutputKinds.contains(kind) },
                        set: { _ in viewModel.toggleMultiOutput(kind: kind) }
                    )) {
                        Text(kind.displayName)
                    }
                    .disabled(viewModel.isEncoding)
                }
            } label: {
                Label("Multi-Output", systemImage: "square.stack.3d.up")
            }
        }
    }

    private var multiOutputSection: some View {
        Section("Multi-Output Formats") {
            ForEach(viewModel.multiOutputKinds, id: \.self) { kind in
                Label(kind.displayName, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.subheadline)
            }
            Text("Start will produce all selected formats.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Source section

    private var sourceSection: some View {
        Section {
            if viewModel.jobs.isEmpty {
                Text("Choose one or more videos, photos, or audio files.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("Items", value: "\(viewModel.jobCount)")
                if let bytes = viewModel.sourceBytes, bytes > 0 {
                    LabeledContent(
                        "Total size",
                        value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    )
                }
                if viewModel.detectedMediaType == nil, viewModel.jobCount > 1 {
                    Label("Mixed types — use Strip Metadata Only, or select one kind of media.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            HStack(spacing: 12) {
                Button(viewModel.jobs.isEmpty ? "Choose Files…" : "Add Files…") {
                    isFileImporterPresented = true
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isEncoding)

                PhotosPicker(
                    viewModel.jobs.isEmpty ? "From Photos…" : "Add Photos…",
                    selection: $viewModel.photosItems,
                    maxSelectionCount: 50,
                    matching: MediaImporter.photosFilter
                )
                .buttonStyle(.bordered)
                .disabled(viewModel.isEncoding)
            }

            if !viewModel.jobs.isEmpty {
                Button("Clear All", role: .destructive) {
                    viewModel.clearJobs()
                }
                .disabled(viewModel.isEncoding)
            }
        } header: {
            Text("Source Media")
        } footer: {
            Text("Select multiple items to batch minamise or strip metadata.")
        }
    }

    // MARK: Batch list

    private var batchListSection: some View {
        Section("Queue") {
            ForEach(viewModel.jobs) { job in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.displayName)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Text(job.statusLabel)
                                .font(.caption)
                                .foregroundStyle(statusColor(job.status))
                            if let bytes = job.sourceBytes {
                                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if job.status == .running {
                            ProgressView(value: job.progressFraction)
                                .progressViewStyle(.linear)
                        }
                        if let err = job.errorMessage {
                            Text(err)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                    if !viewModel.isEncoding {
                        Button(role: .destructive) {
                            viewModel.removeJob(id: job.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(job.displayName)")
                    }
                }
            }
        }
    }

    private func statusColor(_ status: BatchJob.Status) -> Color {
        switch status {
        case .pending: return .secondary
        case .running: return .primary
        case .succeeded: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }

    // MARK: Profile section

    private var profileSection: some View {
        Section("Minamise Profile") {
            Picker("Profile", selection: Binding(
                get: { viewModel.profileKind },
                set: { viewModel.didSelectProfile($0) }
            )) {
                let kinds = availableKinds
                let videoKinds = kinds.filter { $0.mediaType == .video && !$0.isUniversal }
                let audioKinds = kinds.filter { $0.mediaType == .audio && !$0.isUniversal }
                let imageKinds = kinds.filter { $0.mediaType == .image && !$0.isUniversal }
                let tools = kinds.filter(\.isUniversal)

                if !videoKinds.isEmpty {
                    Section {
                        ForEach(videoKinds) { Text($0.displayName).tag($0) }
                    } header: { Text("Video") }
                }
                if !audioKinds.isEmpty {
                    Section {
                        ForEach(audioKinds) { Text($0.displayName).tag($0) }
                    } header: { Text("Audio") }
                }
                if !imageKinds.isEmpty {
                    Section {
                        ForEach(imageKinds) { Text($0.displayName).tag($0) }
                    } header: { Text("Image") }
                }
                if !tools.isEmpty {
                    Section {
                        ForEach(tools) { Text($0.displayName).tag($0) }
                    } header: { Text("Tools") }
                }
            }
            .pickerStyle(.menu)
            .disabled(viewModel.isEncoding)

            Text(viewModel.profileKind.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if viewModel.profileKind == .nextGenWeb {
                Label(
                    "Software-only encoding. Expect 1–3 minutes per minute of video and significant battery drain.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.top, 2)
            }
        }
    }

    // MARK: Quality section

    private var qualitySection: some View {
        Section("Quality") {
            VStack(spacing: 6) {
                Slider(value: $viewModel.qualityFraction, in: 0...1) {
                    Text("Compression")
                } minimumValueLabel: {
                    Text("Smallest").font(.caption)
                } maximumValueLabel: {
                    Text("Best").font(.caption)
                }
                .disabled(viewModel.isEncoding)

                Text(MinamiseViewModel.qualityLabel(for: viewModel.qualityFraction))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Savings section

    private var savingsSection: some View {
        Group {
            if let estimate = viewModel.sizeEstimate {
                Section("Estimated Saving") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("Original", systemImage: "doc")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: estimate.currentBytes, countStyle: .file))
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Minamised", systemImage: "doc.zipper")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: estimate.estimatedBytes, countStyle: .file))
                                .foregroundStyle(.secondary)
                        }
                        Divider()
                        HStack {
                            Label("You save", systemImage: "arrow.down.circle")
                            Spacer()
                            Text(estimate.savingsDisplay)
                                .foregroundStyle(.green)
                                .fontWeight(.semibold)
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    // MARK: Advanced section

    private var advancedSection: some View {
        Section {
            DisclosureGroup {
                if !viewModel.profileKind.isStripOnly {
                    Toggle(isOn: $viewModel.stripMetadata) {
                        Label("Strip Metadata", systemImage: "eye.slash")
                    }
                    .disabled(viewModel.isEncoding)

                    if viewModel.stripMetadata {
                        Text("Removes EXIF, location, and container tags while minamising. For strip without compressing, choose “Strip Metadata Only”.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("This profile only removes metadata — media is not re-encoded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } label: {
                Label("Advanced", systemImage: "gearshape")
            }
        }
    }

    // MARK: Action section

    private var actionSection: some View {
        Section("Action") {
            VStack(spacing: 12) {
                Button {
                    viewModel.startEncoding()
                } label: {
                    if viewModel.isEncoding {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(viewModel.isBatch ? "Batch running…" : "Minamising…")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(actionButtonTitle)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canStart)
                .accessibilityIdentifier("startMinamiseButton")

                if viewModel.isEncoding {
                    Button("Cancel", role: .cancel) {
                        viewModel.cancelEncoding()
                    }
                    .buttonStyle(.bordered)
                }
            }

            if viewModel.isEncoding || viewModel.progressFraction > 0 || !viewModel.batchProgressLabel.isEmpty {
                ProgressView(value: viewModel.progressFraction)
                    .progressViewStyle(.linear)
                if let msg = viewModel.progressMessage {
                    Text(msg)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if viewModel.isBatch, !viewModel.batchProgressLabel.isEmpty {
                    Text(viewModel.batchProgressLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var actionButtonTitle: String {
        if viewModel.profileKind.isStripOnly {
            return viewModel.isBatch ? "Strip Metadata (\(viewModel.jobCount))" : "Strip Metadata"
        }
        return viewModel.isBatch ? "Start Batch (\(viewModel.jobCount))" : "Start Minamising"
    }

    // MARK: Output & Error sections

    private func outputSection(url: URL) -> some View {
        Section("Output") {
            LabeledContent("File", value: url.lastPathComponent)
            if let outputSize = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64,
               let inputSize = viewModel.jobs.first?.sourceBytes, inputSize > 0 {
                LabeledContent("Original size",
                    value: ByteCountFormatter.string(fromByteCount: inputSize, countStyle: .file))
                LabeledContent("Output size",
                    value: ByteCountFormatter.string(fromByteCount: outputSize, countStyle: .file))
                let saved = inputSize - outputSize
                let pct = saved * 100 / max(inputSize, 1)
                if saved > 0 {
                    Label("Saved \(ByteCountFormatter.string(fromByteCount: saved, countStyle: .file)) (\(pct)%)",
                          systemImage: "arrow.down.circle")
                        .foregroundStyle(.green)
                } else if saved < 0 {
                    Label("\(-pct)% larger (try moving quality slider toward Smallest)",
                          systemImage: "arrow.up.circle")
                        .foregroundStyle(.orange)
                }
            }

            // Prominent share button.
            ShareLink(item: url) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)

            // Before/after comparison for images.
            if let sourceURL = viewModel.jobs.first?.sourceURL,
               viewModel.detectedMediaType == .image,
               FileManager.default.fileExists(atPath: sourceURL.path) {
                NavigationLink {
                    BeforeAfterView(originalURL: sourceURL, minamisedURL: url)
                        .navigationTitle("Before / After")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("Compare before / after", systemImage: "rectangle.split.2x1")
                }
            }
        }
    }

    private var batchResultsSection: some View {
        Section("Batch Results") {
            let succeeded = viewModel.jobs.filter { $0.status == .succeeded && $0.resultURL != nil }
            if succeeded.isEmpty {
                Text("No completed outputs yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(succeeded) { job in
                    if let url = job.resultURL {
                        HStack {
                            Text(job.displayName)
                                .lineLimit(1)
                            Spacer()
                            ShareLink(item: url) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                Text("\(succeeded.count) ready · \(viewModel.batchFailedCount) failed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func errorSection(message: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Spacer()
                }

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = message
                    } label: {
                        Label("Copy Error", systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        viewModel.copyErrorLog()
                    } label: {
                        Label("Copy Diagnostics", systemImage: "doc.on.clipboard")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        diagnosticsShareURL = try? viewModel.makeDiagnosticsFile()
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }
        } header: {
            Label("Error", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        } footer: {
            Text("Diagnostics are stored only on this device. Paths are redacted; no media is included.")
        }
    }
}

// MARK: - Share helpers

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Thin UIActivityViewController wrapper for exporting the diagnostics file.
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Appearance mode

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light:  return "Light"
        case .dark:   return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

// MARK: - About (proprietary app + LGPL third-party notice)

struct AboutView: View {
    @State private var copiedDiagnostics = false
    @State private var diagnosticsShareURL: URL?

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
                    diagnosticsShareURL = try? Diagnostics.shared.exportReportFile()
                } label: {
                    Label("Export Diagnostics", systemImage: "square.and.arrow.up")
                }

                Button {
                    UIPasteboard.general.string = Diagnostics.shared.exportReport()
                    copiedDiagnostics = true
                } label: {
                    Label(
                        copiedDiagnostics ? "Copied" : "Copy Diagnostics",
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
        .navigationTitle("About")
        .sheet(item: Binding(
            get: { diagnosticsShareURL.map(IdentifiableURL.init) },
            set: { diagnosticsShareURL = $0?.url }
        )) { item in
            ActivityView(items: [item.url])
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(MinamiseViewModel())
}
