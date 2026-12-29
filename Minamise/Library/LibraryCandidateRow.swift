import SwiftUI

struct LibraryCandidateRow: View {
    let candidate: LibraryCandidate
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PhotoThumbnail(assetIdentifier: candidate.assetIdentifier)

                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.displayName ?? candidate.mediaType.displayName)
                        .font(.headline)
                        .lineLimit(1)

                    Text(detailText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(accessibilityText)
    }

    private var size: String {
        (candidate.isInICloud ? "~" : "")
            + ByteCountFormatter.string(fromByteCount: candidate.fileSize, countStyle: .file)
    }

    private var detailText: String {
        var parts = [size, "\(candidate.pixelWidth)×\(candidate.pixelHeight)"]
        if let duration = candidate.duration, duration > 0 {
            parts.append(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
        }
        if candidate.isInICloud { parts.append("iCloud") }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let name = candidate.displayName ?? candidate.mediaType.displayName
        let selection = isSelected ? String(localized: "selected") : String(localized: "not selected")
        return "\(name), \(size)\(candidate.isInICloud ? ", iCloud" : ""), \(selection)"
    }
}
