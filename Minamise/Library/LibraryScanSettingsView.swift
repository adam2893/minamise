import SwiftUI

struct LibraryScanSettingsView: View {
    @Bindable var viewModel: LibraryCleanerViewModel

    var body: some View {
        Form {
            Section("Media") {
                Toggle("Videos", isOn: $viewModel.settings.includeVideos)
                Toggle("Photos", isOn: $viewModel.settings.includePhotos)
            }

            Section("Minimum Size") {
                Stepper(
                    "Videos: \(viewModel.settings.minVideoSizeMB) MB",
                    value: $viewModel.settings.minVideoSizeMB,
                    in: 5...1000,
                    step: 5
                )
                Stepper(
                    "Photos: \(viewModel.settings.minPhotoSizeMB) MB",
                    value: $viewModel.settings.minPhotoSizeMB,
                    in: 1...100,
                    step: 1
                )
            }

            Section("Include") {
                Toggle("Screenshots", isOn: $viewModel.settings.includeScreenshots)
                Toggle("RAW", isOn: $viewModel.settings.includeRAW)
                Toggle("Live Photos", isOn: $viewModel.settings.includeLivePhotos)
                Text("Live Photos are saved as still photos. Their originals are never deleted.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("iCloud items", isOn: $viewModel.settings.downloadFromICloud)
            } footer: {
                Text("iCloud items are downloaded first, and their sizes are estimates. HDR videos become SDR, so their originals are kept.")
            }

            Section("Sort") {
                Picker("Order", selection: $viewModel.settings.sortOrder) {
                    Text("Largest first").tag(LibrarySortOrder.largest)
                    Text("Oldest first").tag(LibrarySortOrder.oldest)
                    Text("Newest first").tag(LibrarySortOrder.newest)
                }
            }

            Section("After Saving") {
                Toggle(
                    "Delete originals after saving",
                    isOn: $viewModel.settings.deleteOriginalsAfterSaving
                )
                Text("New files are saved to Photos first. Originals then move to Recently Deleted.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Scan Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
