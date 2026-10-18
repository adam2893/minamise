import SwiftUI

/// Persistent primary action + live progress, pinned above the safe area.
struct ActionBar: View {
    let viewModel: MinamiseViewModel

    var body: some View {
        VStack(spacing: 10) {
            if viewModel.isEncoding || viewModel.progressFraction > 0 {
                VStack(spacing: 4) {
                    ProgressView(value: viewModel.progressFraction)
                    HStack(spacing: 8) {
                        if let message = viewModel.progressMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        if let speed = viewModel.speedDisplay {
                            Text(speed)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        if let eta = viewModel.etaDisplay {
                            Text(eta)
                                .font(.caption)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(.secondary)
                                .layoutPriority(1)
                        }
                        if viewModel.isBatch, !viewModel.batchProgressLabel.isEmpty {
                            Text(viewModel.batchProgressLabel)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button(action: viewModel.startEncoding) {
                    if viewModel.isEncoding {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(viewModel.isBatch
                                ? String(localized: "Batch running…")
                                : String(localized: "Minamising…"))
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(viewModel.startButtonTitle)
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!viewModel.canStart)
                .accessibilityIdentifier("startMinamiseButton")

                if viewModel.isEncoding {
                    Button("Cancel", role: .cancel, action: viewModel.cancelEncoding)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .subtleAnimation(viewModel.progressFraction)
    }
}
