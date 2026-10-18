import Foundation

/// One item in a batch compress / strip queue.
struct BatchJob: Identifiable, Equatable, Sendable {
    enum Status: String, Sendable, Equatable {
        case pending
        case running
        case succeeded
        case failed
        case cancelled
    }

    let id: UUID
    var sourceURL: URL
    var displayName: String
    var mediaType: EncodingProfile.MediaType?
    var sourceBytes: Int64?
    var status: Status
    var progressFraction: Double
    var resultURL: URL?
    var resultBytes: Int64?
    var errorMessage: String?

    init(
        id: UUID = UUID(),
        sourceURL: URL,
        displayName: String? = nil,
        mediaType: EncodingProfile.MediaType? = nil,
        sourceBytes: Int64? = nil,
        status: Status = .pending,
        progressFraction: Double = 0,
        resultURL: URL? = nil,
        resultBytes: Int64? = nil,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.displayName = displayName ?? sourceURL.lastPathComponent
        self.mediaType = mediaType ?? MediaImporter.MediaTypeDetector.detect(sourceURL)
        if let sourceBytes {
            self.sourceBytes = sourceBytes
        } else {
            self.sourceBytes = (try? FileManager.default
                .attributesOfItem(atPath: sourceURL.path)[.size] as? NSNumber)?
                .int64Value
        }
        self.status = status
        self.progressFraction = progressFraction
        self.resultURL = resultURL
        self.resultBytes = resultBytes
        self.errorMessage = errorMessage
    }

    /// Whether the output is no larger than the source.
    var isSmaller: Bool {
        guard let sourceBytes, let resultBytes else { return false }
        return resultBytes <= sourceBytes
    }

    /// Compact saved/lost percentage for the queue row, e.g. "−62%".
    var sizeDeltaDisplay: String? {
        guard let sourceBytes, sourceBytes > 0,
              let resultBytes, resultBytes > 0 else { return nil }
        let fraction = Double(sourceBytes - resultBytes) / Double(sourceBytes)
        let percent = abs(fraction).formatted(.percent.precision(.fractionLength(0)))
        return (fraction >= 0 ? "−" : "+") + percent
    }

    var statusLabel: String {
        switch status {
        case .pending: return String(localized: "Waiting")
        case .running: return String(localized: "Working…")
        case .succeeded: return String(localized: "Done")
        case .failed: return String(localized: "Failed")
        case .cancelled: return String(localized: "Cancelled")
        }
    }
}
