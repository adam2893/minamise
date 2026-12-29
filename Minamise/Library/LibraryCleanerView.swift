import SwiftUI
import Photos
import UIKit

@MainActor
struct LibraryCleanerView: View {
    @State private var viewModel = LibraryCleanerViewModel()
    @State private var coordinator = LibraryEncodeCoordinator()
    @State private var showDeleteConfirmation = false
    @State private var showHDRWarning = false
    @State private var isCheckingHDR = false
    @State private var pendingCandidates: [LibraryCandidate] = []
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.authStatus {
                case .notDetermined:
                    accessView
                case .denied, .restricted:
                    deniedView
                case .authorized, .limited:
                    libraryView
                @unknown default:
                    accessView
                }
            }
            .navigationTitle("Library")
            .toolbar {
                if PhotoLibraryAuth.canScan(viewModel.authStatus) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task { await viewModel.scan() }
                        } label: {
                            if viewModel.isScanning {
                                ProgressView()
                            } else {
                                Label("Scan", systemImage: "arrow.clockwise")
                            }
                        }
                        .disabled(!viewModel.canScan || coordinator.isEncoding)
                        .accessibilityLabel("Scan Photos")
                    }
                }
            }
        }
        .task {
            viewModel.refreshAuthStatus()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIBRARY_SCAN") {
                if viewModel.authStatus == .notDetermined {
                    await viewModel.requestAccess()
                } else {
                    await viewModel.scan()
                }
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.refreshAuthStatus()
            }
        }
        .confirmationDialog(
            "Delete originals after saving?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Save and Delete Originals", role: .destructive) {
                requestStart(pendingCandidates)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("New files are saved to Photos first. Originals then move to Recently Deleted.")
        }
        .confirmationDialog(
            "HDR video selected",
            isPresented: $showHDRWarning,
            titleVisibility: .visible
        ) {
            Button("Minamise Anyway", role: .destructive) {
                startEncoding(pendingCandidates)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Library Cleaner re-encodes to SDR, so HDR will be lost. Use the main app’s Strip Metadata Only to keep HDR.")
        }
    }

    private var accessView: some View {
        ContentUnavailableView {
            Label("Scan Photos for large items", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Find large videos and photos and minamise them on-device. Nothing is uploaded.")
        } actions: {
            Button("Allow Photos Access") {
                Task { await viewModel.requestAccess() }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var deniedView: some View {
        ContentUnavailableView {
            Label("Photos access required", systemImage: "lock")
        } description: {
            Text("Allow access in Settings → Privacy.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var libraryView: some View {
        List {
            if viewModel.isLimited {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            "Limited photos access. Only the photos you selected are scanned.",
                            systemImage: "info.circle"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                        Button("Select More Photos…") {
                            LimitedLibraryPicker.present()
                        }
                        .font(.footnote)
                    }
                }
            }

            if let error = viewModel.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            if !coordinator.results.isEmpty, !coordinator.isEncoding {
                Section("Results") {
                    Text("\(coordinator.completedCount) saved · \(coordinator.failedCount) failed")
                        .font(.footnote)

                    if let warning = coordinator.deleteWarning {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    ForEach(coordinator.results) { result in
                        if let error = result.errorMessage {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            if viewModel.isScanning, viewModel.candidates.isEmpty {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Scanning…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if viewModel.candidates.isEmpty {
                Section {
                    if viewModel.lastScanDate == nil {
                        ContentUnavailableView {
                            Label("Scan for large items", systemImage: "photo.on.rectangle.angled")
                        } description: {
                            Text("Find large videos and photos and minamise them on-device. Nothing is uploaded.")
                        } actions: {
                            Button("Scan Now") {
                                Task { await viewModel.scan() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!viewModel.canScan)
                        }
                    } else {
                        ContentUnavailableView {
                            Label("No large items found", systemImage: "checkmark.circle")
                        } description: {
                            Text("Try lowering the minimum sizes or including more media.")
                        } actions: {
                            Button("Scan Again") {
                                Task { await viewModel.scan() }
                            }
                            .buttonStyle(.bordered)
                            .disabled(!viewModel.canScan)
                        }
                    }
                }
            } else {
                Section {
                    summaryRow
                }

                Section {
                    ForEach(viewModel.candidates) { candidate in
                        LibraryCandidateRow(
                            candidate: candidate,
                            isSelected: viewModel.selectedIDs.contains(candidate.id)
                        ) {
                            viewModel.toggle(candidate)
                        }
                        .disabled(coordinator.isEncoding)
                    }
                } header: {
                    HStack {
                        Text(itemCountText(viewModel.candidates.count))
                        Spacer()
                        Button(viewModel.allSelected
                            ? String(localized: "Deselect All")
                            : String(localized: "Select All")) {
                            if viewModel.allSelected {
                                viewModel.deselectAll()
                            } else {
                                viewModel.selectAll()
                            }
                        }
                        .disabled(coordinator.isEncoding)
                        .font(.caption)
                        .textCase(nil)
                    }
                }
            }

            Section {
                NavigationLink {
                    LibraryScanSettingsView(viewModel: viewModel)
                } label: {
                    Label("Scan Settings", systemImage: "slider.horizontal.3")
                }
                .disabled(coordinator.isEncoding)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if coordinator.isEncoding {
                encodingBar
            } else if !viewModel.selectedIDs.isEmpty {
                selectionSummary
            }
        }
        .readableWidth()
    }

    private var summaryRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(itemCountText(viewModel.candidates.count))
                    .font(.headline)
                Spacer()
                Text(byteText(viewModel.totalBytes))
                    .foregroundStyle(.secondary)
            }
            Text("Estimated savings \(rangeText(viewModel.estimatedSavings))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var selectionSummary: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(viewModel.selectedIDs.count) selected")
                    .font(.footnote)
                Spacer()
                Text(byteText(viewModel.selectedBytes))
                    .font(.footnote)
            }
            Text("Estimated savings \(rangeText(viewModel.selectedSavings))")
                .font(.caption)
                .foregroundStyle(.secondary)

            if viewModel.settings.deleteOriginalsAfterSaving {
                Label("Originals will be deleted", systemImage: "trash")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            if viewModel.selectedCandidates.contains(where: \.isLivePhoto) {
                Label("Live Photos are saved as still photos. Their originals are never deleted.", systemImage: "livephoto")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                let selected = viewModel.selectedCandidates
                if viewModel.settings.deleteOriginalsAfterSaving {
                    pendingCandidates = selected
                    showDeleteConfirmation = true
                } else {
                    requestStart(selected)
                }
            } label: {
                Text("Minamise \(viewModel.selectedIDs.count)")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isCheckingHDR)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private var encodingBar: some View {
        VStack(spacing: 6) {
            ProgressView(value: coordinator.overallFraction)
            HStack {
                Text(coordinator.isDownloading
                    ? String(localized: "Downloading from iCloud…")
                    : coordinator.currentName ?? String(localized: "Working…"))
                    .font(.caption)
                    .lineLimit(1)
                Spacer()
                Text("\(coordinator.processedCount)/\(coordinator.totalCount)")
                    .font(.caption)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(.secondary)
            }
            Button("Cancel", role: .cancel) {
                coordinator.cancel()
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .subtleAnimation(coordinator.overallFraction)
    }

    /// Check for HDR before encoding; not every selected video can be probed
    /// without a download, so only local videos trigger the warning.
    private func requestStart(_ candidates: [LibraryCandidate]) {
        guard !candidates.isEmpty, !isCheckingHDR else { return }
        isCheckingHDR = true
        Task {
            let hdr = await LibraryHDRProbe.hdrCandidates(in: candidates)
            isCheckingHDR = false
            if hdr.isEmpty {
                startEncoding(candidates)
            } else {
                pendingCandidates = candidates
                showHDRWarning = true
            }
        }
    }

    private func startEncoding(_ candidates: [LibraryCandidate]) {
        guard !candidates.isEmpty else { return }
        Task {
            await coordinator.start(candidates: candidates, settings: viewModel.settings)
            if coordinator.state != .cancelled {
                viewModel.deselectAll()
            }
        }
    }

    private func itemCountText(_ count: Int) -> String {
        count == 1 ? String(localized: "1 item") : String(localized: "\(count) items")
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func rangeText(_ range: ClosedRange<Int64>) -> String {
        "\(byteText(range.lowerBound)) – \(byteText(range.upperBound))"
    }
}
