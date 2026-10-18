import SwiftUI

struct SavePresetView: View {
    let viewModel: MinamiseViewModel
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField("Preset name", text: $name)
            } header: {
                Text("Name")
            }

            Section {
                LabeledContent("Profile", value: viewModel.profileKind.displayName)
                LabeledContent("Quality", value: MinamiseViewModel.qualityLabel(for: viewModel.qualityFraction))
                LabeledContent("Destination", value: viewModel.destination.displayName)
                LabeledContent("Strip Metadata", value: viewModel.stripMetadata
                    ? String(localized: "Yes")
                    : String(localized: "No"))
            } header: {
                Text("Current Settings")
            }

            Section {
                Button("Save Preset") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    viewModel.saveCurrentAsPreset(name: trimmed)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle("Save Preset")
        .navigationBarTitleDisplayMode(.inline)
    }
}
