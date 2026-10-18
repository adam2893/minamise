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

    private var detailText: String {
        let size = ByteCountFormatter.string(fromByteCount: candidate.fileSize, countStyle: .file)
        var parts = [size, "\(candidate.pixelWidth)×\(candidate.pixelHeight)"]
        if let duration = candidate.duration, duration > 0 {
            parts.append(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
        }
        let low = Int(candidate.estimatedSavingsFraction.lowerBound * 100)
        let high = Int(candidate.estimatedSavingsFraction.upperBound * 100)
        parts.append("~\(low)–\(high)% smaller")
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let name = candidate.displayName ?? candidate.mediaType.displayName
        let size = ByteCountFormatter.string(fromByteCount: candidate.fileSize, countStyle: .file)
        return "\(name), \(size), \(isSelected ? "selected" : "not selected")"
    }
}
