import SwiftUI
import CoreSpotlight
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

    @Environment(MinamiseViewModel.self) private var viewModel
    @State private var isFileImporterPresented = false
    @State private var isFileExporterPresented = false
    @State private var shareItem: IdentifiableURL?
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
            form
                .readableWidth()
                .navigationTitle("Minamise")
                .toolbar { toolbarContent }
                .preferredColorScheme(appearanceMode.colorScheme)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !viewModel.jobs.isEmpty {
                        ActionBar(viewModel: viewModel)
                    }
                }
                .sheet(item: $shareItem) { item in
                    ActivityView(items: [item.url])
                }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                          let url = SpotlightIndexer.fileURL(for: identifier) else { return }
                    shareItem = IdentifiableURL(url: url)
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
                    case .success:
                        // Keep our own copy as the result: the app can't reopen the exported one.
                        viewModel.progress = .succeeded(message: String(localized: "Saved ✓"))
                    case .failure(let error):
                        if (error as NSError).code != NSUserCancelledError {
                            viewModel.errorMessage = "Couldn't save: \(error.localizedDescription)"
                            viewModel.resultURL = viewModel.pendingExportURL
                        }
                    }
                    viewModel.pendingExportURL = nil
                    Task { await viewModel.consumePendingSharedImportIfNeeded() }
                }
                .onChange(of: viewModel.profileKind) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.photosItems) { _, items in
                    viewModel.importPhotos(items)
                }
                .onChange(of: viewModel.qualityFraction) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.trimStart) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.trimEnd) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.destination) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.targetFileSizeMB) { _, _ in viewModel.recalculateEstimate() }
                .onChange(of: viewModel.pendingExportURL) { _, url in
                    if url != nil { isFileExporterPresented = true }
                }
        }
    }

    /// Split from the body so each section is type-checked independently.
    private var form: some View {
        Form {
            savingsDashboardSection
            sourceSection
            if !viewModel.jobs.isEmpty {
                batchListSection
            }
            profileSection
            if viewModel.selectedProfile.id.hasQualitySlider {
                qualitySection
            }
            optionsLinkSection
            savingsSection
            if viewModel.showsResultsList {
                batchResultsSection
            } else if let url = viewModel.resultURL {
                outputSection(url: url)
            }
            if let err = viewModel.errorMessage { errorSection(message: err) }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink {
                AboutView()
            } label: {
                Label("About Minamise", systemImage: "info.circle")
            }
            .labelStyle(.iconOnly)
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
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Gauge(value: viewModel.savingsFraction) {
                        Label("Space saved", systemImage: "arrow.down.circle")
                            .font(.subheadline)
                    } currentValueLabel: {
                        Text(viewModel.savingsPercentDisplay)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .tint(.green)
                    .subtleAnimation(viewModel.savingsFraction)

                    Divider()

                    VStack(spacing: 8) {
                        LabeledContent("Total saved", value: viewModel.totalSavedDisplay)
                        LabeledContent("Original size", value: viewModel.totalInputDisplay)
                        LabeledContent("Files minamised", value: "\(viewModel.totalFilesDisplay)")
                    }
                    .font(.subheadline)
                }
            }
        } header: {
            Text("Your Savings")
        }
    }

    // MARK: Source section

    private var sourceSection: some View {
        @Bindable var viewModel = viewModel
        return Section {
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

            if !viewModel.jobs.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        ForEach(viewModel.jobs) { job in
                            MediaThumbnail(url: job.sourceURL, mediaType: job.mediaType, size: 48)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    Button(viewModel.jobs.isEmpty
                        ? String(localized: "Choose Files…")
                        : String(localized: "Add Files…")) {
                        isFileImporterPresented = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isEncoding)
                    .accessibilityIdentifier("chooseFilesButton")

                    PhotosPicker(
                        viewModel.jobs.isEmpty
                            ? String(localized: "From Photos…")
                            : String(localized: "Add Photos…"),
                        selection: $viewModel.photosItems,
                        maxSelectionCount: 50,
                        matching: MediaImporter.photosFilter
                    )
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isEncoding)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Button(viewModel.jobs.isEmpty
                        ? String(localized: "Choose Files…")
                        : String(localized: "Add Files…")) {
                        isFileImporterPresented = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isEncoding)
                    .accessibilityIdentifier("chooseFilesButton")

                    PhotosPicker(
                        viewModel.jobs.isEmpty
                            ? String(localized: "From Photos…")
                            : String(localized: "Add Photos…"),
                        selection: $viewModel.photosItems,
                        maxSelectionCount: 50,
                        matching: MediaImporter.photosFilter
                    )
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isEncoding)
                }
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
                    MediaThumbnail(url: job.sourceURL, mediaType: job.mediaType)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.displayName)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            Label(job.statusLabel, systemImage: statusIcon(job.status))
                                .font(.caption)
                                .foregroundStyle(statusColor(job.status))
                            if let bytes = job.sourceBytes {
                                Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let delta = job.sizeDeltaDisplay {
                                Text(delta)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(job.isSmaller ? Color.green : Color.orange)
                            }
                        }
                        if job.status == .running {
                            ProgressView(value: job.progressFraction)
                                .progressViewStyle(.linear)
                        }
                        if let err = job.errorMessage {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        viewModel.removeJob(id: job.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .disabled(viewModel.isEncoding)
                }
                .subtleAnimation(job.status)
                .subtleAnimation(job.progressFraction)
            }
        }
        .subtleAnimation(viewModel.jobs.count)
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

    private func statusIcon(_ status: BatchJob.Status) -> String {
        switch status {
        case .pending: return "clock"
        case .running: return "arrow.triangle.2.circlepath"
        case .succeeded: return "checkmark.circle"
        case .failed: return "xmark.octagon"
        case .cancelled: return "minus.circle"
        }
    }

    // MARK: Profile section

    private var profileSection: some View {
        @Bindable var viewModel = viewModel
        return Section("Minamise Profile") {
            Picker("Profile", selection: $viewModel.selectedKind) {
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

            if let hdr = viewModel.sourceHDR, viewModel.detectedMediaType == .video {
                if viewModel.profileKind.isStripOnly {
                    Label(
                        "HDR source (\(hdr.displayName)). Strip Metadata Only preserves HDR.",
                        systemImage: "checkmark.seal"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                } else if viewModel.profileKind.mediaType == .video {
                    Label(
                        "HDR source (\(hdr.displayName)). Re-encoding may flatten it to SDR. Use Strip Metadata Only to preserve HDR.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                }
            }

            if viewModel.profileKind.isStripOnly, viewModel.detectedMediaType == .image {
                Label(
                    "Images are re-encoded to remove metadata. PNG, JPEG and HEIC keep their format; RAW, TIFF, GIF and other formats are saved as HEIC.",
                    systemImage: "info.circle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            }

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
        @Bindable var viewModel = viewModel
        return Section("Quality") {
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
                Section {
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
                            Label(
                                estimate.savingsPercent >= 0
                                    ? String(localized: "You save")
                                    : String(localized: "Change"),
                                systemImage: estimate.savingsPercent >= 0
                                    ? "arrow.down.circle"
                                    : "arrow.up.circle"
                            )
                            Spacer()
                            Text(estimate.savingsDisplay)
                                .foregroundStyle(estimate.savingsPercent >= 0 ? Color.green : Color.orange)
                                .fontWeight(.semibold)
                        }
                    }
                    .font(.subheadline)
                } header: {
                    Text(estimate.savingsPercent >= 0
                        ? String(localized: "Estimated Saving")
                        : String(localized: "Estimated Size"))
                }
            }
        }
    }

    // MARK: Options

    private var optionsLinkSection: some View {
        Section {
            NavigationLink {
                OptionsView(viewModel: viewModel)
            } label: {
                LabeledContent("Options", value: optionsSummary)
            }
        }
    }

    private var optionsSummary: String {
        var parts: [String] = []
        if viewModel.profileKind.mediaType == .video, !viewModel.profileKind.isStripOnly {
            parts.append(viewModel.destination.displayName)
        }
        if viewModel.profileKind.hasQualitySlider {
            parts.append(MinamiseViewModel.qualityLabel(for: viewModel.qualityFraction))
        }
        if viewModel.trimStart > 0 || viewModel.trimEnd > 0 {
            parts.append(String(localized: "Trimmed"))
        }
        if viewModel.targetFileSizeMB > 0 {
            parts.append(String(localized: "Target Size"))
        }
        if !viewModel.multiOutputKinds.isEmpty {
            parts.append(String(localized: "Multi-Output"))
        }
        if viewModel.stripMetadata, !viewModel.profileKind.isStripOnly {
            parts.append(String(localized: "Strip Metadata"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Output & Error sections

    private func outputSection(url: URL) -> some View {
        Section("Output") {
            LabeledContent("File", value: url.lastPathComponent)
            if let outputSize = viewModel.resultBytes,
               let inputSize = viewModel.jobs.first?.sourceBytes, inputSize > 0 {
                LabeledContent("Original size",
                    value: ByteCountFormatter.string(fromByteCount: inputSize, countStyle: .file))
                LabeledContent("Output size",
                    value: ByteCountFormatter.string(fromByteCount: outputSize, countStyle: .file))
                let saved = inputSize - outputSize
                let pct = saved * 100 / max(inputSize, 1)
                if saved > 0 {
                    Label(
                        ByteCountFormatter.string(fromByteCount: saved, countStyle: .file)
                            + " " + String(localized: "saved") + " (\(pct)%)",
                        systemImage: "arrow.down.circle"
                    )
                    .foregroundStyle(.green)
                } else if saved < 0 {
                    Label(
                        "\(-pct)% " + String(localized: "larger")
                            + " (" + String(localized: "try moving quality slider toward Smallest") + ")",
                        systemImage: "arrow.up.circle"
                    )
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
            let succeeded = viewModel.batchResults
            ForEach(succeeded) { job in
                if let url = job.resultURL {
                    HStack {
                        Text(job.displayName)
                            .lineLimit(1)
                        Spacer()
                        ShareLink(item: url) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.bordered)
                    }
                }
            }
            let urls = succeeded.compactMap(\.resultURL)
            if urls.count > 1 {
                ShareLink(items: urls) {
                    Label("Save All…", systemImage: "square.and.arrow.down.on.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("saveAllButton")
            }
            Text("\(succeeded.count) " + String(localized: "ready") + " · \(viewModel.batchFailedCount) " + String(localized: "failed"))
                .font(.caption)
                .foregroundStyle(.secondary)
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

                VStack(alignment: .leading, spacing: 10) {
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
                        if let url = try? viewModel.makeDiagnosticsFile() {
                            shareItem = IdentifiableURL(url: url)
                        }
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

#Preview {
    ContentView()
        .environment(MinamiseViewModel())
}
