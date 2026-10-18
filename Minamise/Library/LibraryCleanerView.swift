import SwiftUI
import Photos
import UIKit

@MainActor
struct LibraryCleanerView: View {
    @State private var viewModel = LibraryCleanerViewModel()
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
                        .disabled(!viewModel.canScan)
                        .accessibilityLabel("Scan Photos")
                    }
                }
            }
        }
        .task {
            viewModel.refreshAuthStatus()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UI_TEST_LIBRARY_SCAN") {
                await viewModel.scan()
            }
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.refreshAuthStatus()
            }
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
                    Label(
                        "Limited photos access. Only the photos you selected are scanned.",
                        systemImage: "info.circle"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }

            if let error = viewModel.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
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
                    VStack(alignment: .leading, spacing: 6) {
                        Label("No large items found", systemImage: "checkmark.circle")
                            .font(.headline)
                        Text("Try lowering the minimum sizes or including more media.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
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
                    }
                } header: {
                    HStack {
                        Text("\(viewModel.candidates.count) items")
                        Spacer()
                        Button(viewModel.allSelected ? "Deselect All" : "Select All") {
                            if viewModel.allSelected {
                                viewModel.deselectAll()
                            } else {
                                viewModel.selectAll()
                            }
                        }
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
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !viewModel.selectedIDs.isEmpty {
                selectionSummary
            }
        }
    }

    private var summaryRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(viewModel.candidates.count) items")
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
        VStack(spacing: 4) {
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
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func rangeText(_ range: ClosedRange<Int64>) -> String {
        "\(byteText(range.lowerBound)) – \(byteText(range.upperBound))"
    }
}
