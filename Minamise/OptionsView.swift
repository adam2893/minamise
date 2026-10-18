import SwiftUI

struct OptionsView: View {
    @Bindable var viewModel: MinamiseViewModel

    var body: some View {
        Form {
            if showsDestination { destinationSection }
            if showsTrim { trimSection }
            if showsTargetSize { targetSizeSection }
            if showsMultiOutput { multiOutputToggleSection }
            if !viewModel.multiOutputKinds.isEmpty { multiOutputSection }
            batchPresetsSection
            savingSection
            advancedSection
        }
        .readableWidth()
        .navigationTitle("Options")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var showsDestination: Bool {
        !viewModel.profileKind.isStripOnly
            && (viewModel.detectedMediaType == .video || viewModel.detectedMediaType == nil)
    }

    private var showsTrim: Bool {
        viewModel.selectedProfile.id.supportsTrim && viewModel.jobs.count == 1
    }

    private var showsTargetSize: Bool {
        viewModel.selectedProfile.id.supportsTargetSize && viewModel.jobs.count == 1
    }

    private var showsMultiOutput: Bool {
        viewModel.jobs.count == 1
    }

    // MARK: Destination section

    private var destinationSection: some View {
        return Section {
            Picker("Destination", selection: $viewModel.selectedDestination) {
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
                Label(String(localized: "Max resolution") + ": \(viewModel.destination.maxResolution)p", systemImage: "aspectratio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Destination")
        }
    }

    // MARK: Trim section

    private var trimSection: some View {
        return Section {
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
                    Text(viewModel.trimEnd > 0 ? formatTime(viewModel.trimEnd) : String(localized: "End"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.trimEnd, in: 0...max(viewModel.durationSeconds ?? 0, 0.1)) {
                    Text("End")
                }
                .disabled(viewModel.isEncoding || (viewModel.durationSeconds ?? 0) == 0)

                if viewModel.trimEnd > 0 && viewModel.trimEnd <= viewModel.trimStart {
                    Label("Trim end must be after the start.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if viewModel.trimStart > 0 || viewModel.trimEnd > 0 {
                    HStack {
                        Label(String(localized: "Trimmed") + ": \(formatTime(viewModel.trimStart)) – \(viewModel.trimEnd > 0 ? formatTime(viewModel.trimEnd) : String(localized: "end"))",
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
        return Section {
            Toggle(isOn: $viewModel.targetSizeEnabled) {
                Label("Target File Size", systemImage: "target")
            }
            .disabled(viewModel.isEncoding)

            if viewModel.targetFileSizeMB > 0 {
                HStack {
                    Slider(value: $viewModel.targetFileSizeMB, in: 1...100, step: 1)
                        .disabled(viewModel.isEncoding)
                    Text("\(viewModel.targetFileSizeMB, format: .number.precision(.fractionLength(0))) MB")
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
                            Text(Destination(rawValue: preset.destination)?.displayName ?? preset.destination)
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
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    // MARK: Saving section

    private var savingSection: some View {
        @Bindable var viewModel = viewModel
        return Section {
            Picker("Save results to", selection: $viewModel.saveDestination) {
                ForEach(SaveDestination.allCases) { destination in
                    Text(destination.displayName).tag(destination)
                }
            }
            .pickerStyle(.menu)
            .disabled(viewModel.isEncoding)

            Text(viewModel.saveDestination.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Saving")
        }
    }

    // MARK: Advanced section

    private var advancedSection: some View {
        return Section {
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

}

#Preview {
    NavigationStack {
        OptionsView(viewModel: MinamiseViewModel())
    }
}
