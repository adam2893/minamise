import Foundation

/// Abstraction over a media encoding engine. Two concrete implementations:
///
/// - `HardwareEncoder` — `AVAssetWriter` + `VideoToolbox`. Used for H.264 / H.265,
///   which are 100x faster on Apple silicon than FFmpeg's software x264/x265.
/// - `FFmpegEngine` — vendored FFmpegKit. Used for AV1, audio extraction, and
///   image re-encoding (images via ImageIO).
///
/// Both engines expose the same async/await surface plus an `AsyncStream` of
/// progress events the view layer can consume to drive a SwiftUI `ProgressView`.
/// This keeps the UI completely decoupled from the underlying encoder choice —
/// MVVM-clean.
protocol MediaEncoderProtocol: AnyObject, Sendable {

    /// Short codec identifier — `"h264"`, `"hevc"`, `"vp9"`, `"aac"`, etc.
    var codecID: String { get }

    /// Run an encode. Returns an `AsyncStream` that yields progress events and
    /// finishes with a terminal `EncodingPhase` (`.succeeded`, `.cancelled`, or
    /// `.failed`) on the last event.
    ///
    /// - Parameters:
    ///   - source: A regular file URL the engine can read. Callers are
    ///     responsible for staging any security-scoped URL out of Documents
    ///     first (see `MediaImporter`).
    ///   - destination: Where to write the result. Must be writable.
    ///   - profile: The chosen preset. Engines should switch behaviour off
    ///     `profile.id` (e.g. `.nextGenWeb` vs `.extractAudio`) and honour
    ///     `profile.stripMetadata`.
    func encode(
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress>

    /// Cooperative cancel. Stops the in-flight encode as soon as possible.
    /// Safe to call multiple times; no-op if nothing is running.
    func cancel()
}

/// Terminal / intermediate state of an encode. Prefer this over parsing
/// `message` strings (e.g. `"Error:"` prefixes).
enum EncodingPhase: Sendable, Equatable {
    case running
    case succeeded
    case cancelled
    case failed
}

/// Incremental progress payload emitted during an encode.
struct EncodingProgress: Sendable, Equatable {
    /// 0.0 ... 1.0
    var fraction: Double
    /// Presentation timestamp reached, if the engine can derive it.
    var timeSeconds: Double?
    /// ffmpeg-style speed multiplier (e.g. 1.7x). Nil if not available.
    var speed: Double?
    /// Free-form status string for the UI.
    var message: String?
    /// Typed outcome. Intermediate updates use `.running`; the final event
    /// before the stream finishes should be terminal.
    var phase: EncodingPhase

    static let idle = EncodingProgress(
        fraction: 0, timeSeconds: nil, speed: nil, message: nil, phase: .running)

    // MARK: Factories

    static func running(
        fraction: Double,
        timeSeconds: Double? = nil,
        speed: Double? = nil,
        message: String? = nil
    ) -> EncodingProgress {
        EncodingProgress(
            fraction: fraction,
            timeSeconds: timeSeconds,
            speed: speed,
            message: message,
            phase: .running
        )
    }

    static func succeeded(message: String = "Done ✓") -> EncodingProgress {
        EncodingProgress(
            fraction: 1.0,
            timeSeconds: nil,
            speed: nil,
            message: message,
            phase: .succeeded
        )
    }

    static func cancelled(message: String = "Cancelled") -> EncodingProgress {
        EncodingProgress(
            fraction: 0,
            timeSeconds: nil,
            speed: nil,
            message: message,
            phase: .cancelled
        )
    }

    static func failed(_ message: String) -> EncodingProgress {
        let text = message.hasPrefix("Error:") ? message : "Error: \(message)"
        return EncodingProgress(
            fraction: 1.0,
            timeSeconds: nil,
            speed: nil,
            message: text,
            phase: .failed
        )
    }
}

/// Result of a completed encode (bytes + duration for UI / logging).
struct EncodingResult: Sendable, Equatable {
    let outputURL: URL
    let bytesWritten: Int64
    let durationSeconds: Double?

    /// Build a result from a finished output file, if it exists.
    static func make(outputURL: URL, durationSeconds: Double? = nil) -> EncodingResult? {
        guard FileManager.default.fileExists(atPath: outputURL.path) else { return nil }
        let bytes = (try? FileManager.default
            .attributesOfItem(atPath: outputURL.path)[.size] as? NSNumber)?
            .int64Value ?? 0
        return EncodingResult(
            outputURL: outputURL,
            bytesWritten: bytes,
            durationSeconds: durationSeconds
        )
    }
}

/// Structured encode failure for callers that prefer `Error` over stream phases.
enum EncodingError: Error, Sendable, Equatable {
    case cancelled
    case failed(message: String)
    case outputMissing

    var localizedDescription: String {
        switch self {
        case .cancelled: return "Cancelled"
        case .failed(let message): return message
        case .outputMissing: return "Output file was not created"
        }
    }
}
