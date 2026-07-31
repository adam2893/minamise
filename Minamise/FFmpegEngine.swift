import Foundation
import UIKit
import ImageIO
import UniformTypeIdentifiers
import ffmpegkit
@preconcurrency import AVFoundation
import ObjectiveC
import os

/// Swift wrapper around the vendored FFmpegKit Objective-C library, with
/// image conversions handled directly via UIImage + ImageIO (no ffmpeg).
///
/// ffmpeg handles:
///   - Video re-encoding (Experimental AV1 via libaom-av1)
///   - Audio conversion (MP3 via libmp3lame, Opus, FLAC)
///
/// UIImage/ImageIO handle:
///   - Image conversions: HEIC/PNG/JPEG/WEBP/BMP/TIFF in → PNG/JPEG/HEIC out
final class FFmpegEngine: MediaEncoderProtocol, @unchecked Sendable {

    let codecID: String

    /// Captured session so we can cancel only OUR session, not all
    /// sessions globally (`FFmpegKit.cancel()` with no arg kills everything).
    private struct SessionState {
        var activeSession: FFmpegSession?
        var activeSessionId: Int = 0
        var isCancelled = false
    }
    private let state = OSAllocatedUnfairLock(initialState: SessionState())

    init(codecID: String) { self.codecID = codecID }

    deinit {
        cancel()
    }

    func cancel() {
        let sessionId = state.withLock { s -> Int in
            s.isCancelled = true
            let id = s.activeSessionId
            s.activeSession = nil
            s.activeSessionId = 0
            return id
        }

        // Prefer session-scoped cancel. Never fall back to global cancel here —
        // that would kill unrelated sessions if any exist.
        if sessionId != 0 {
            FFmpegKit.cancel(sessionId)
        }
    }

    func encode(
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress> {

        state.withLock { s in
            s.isCancelled = false
            s.activeSession = nil
            s.activeSessionId = 0
        }

        // Images (including strip-only on image files) use ImageIO, not ffmpeg.
        let isImage = profile.id.mediaType == .image
            || (profile.id.isStripOnly
                && MediaImporter.MediaTypeDetector.detect(source) == .image)
        if isImage {
            return imageStream(source: source, destination: destination, profile: profile)
        }

        // GIF and target-size need multi-command sequences.
        let commands = Self.commands(for: profile, source: source, destination: destination)

        // Single command — use async path (fast, progress callbacks).
        if commands.count == 1 {
            return runSingleCommand(
                commands[0],
                source: source,
                continuation: nil
            )
        }

        // Multi-command — use synchronous execution on a background thread.
        return runMultiCommand(commands, source: source)
    }

    // MARK: - Single command (async, with progress)

    private func runSingleCommand(
        _ command: [String],
        source: URL,
        continuation: AsyncStream<EncodingProgress>.Continuation?
    ) -> AsyncStream<EncodingProgress> {
        AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in
            continuation.yield(EncodingProgress.running(fraction: 0, message: "Starting encode…"))

            Task { [weak self] in
                guard let self else { continuation.finish(); return }
                if self.cancelled {
                    continuation.yield(EncodingProgress.cancelled())
                    continuation.finish()
                    return
                }

                let totalSec: Double = await Self.probeDurationSeconds(of: source) ?? 0

                Diagnostics.shared.beginFFmpegSession()
                Diagnostics.info(
                    "FFmpeg single-command start",
                    category: .ffmpeg,
                    metadata: ["args": Self.redactedArgsSummary(command)]
                )

                let statisticsCallback: StatisticsCallback = { [weak self] stats in
                    guard let self, !self.cancelled, let stats else { return }
                    let timeSec = Double(stats.getTime()) / 1000.0
                    let fraction: Double
                    if totalSec > 0 {
                        fraction = min(1.0, timeSec / totalSec)
                    } else {
                        fraction = min(1.0, Double(stats.getSize()) / 10_000_000.0)
                    }
                    continuation.yield(EncodingProgress.running(
                        fraction: fraction,
                        timeSeconds: timeSec,
                        speed: stats.getSpeed()
                    ))
                }

                let logCallback: LogCallback = { log in
                    guard let log else { return }
                    let message = log.getMessage() ?? ""
                    Diagnostics.shared.appendFFmpegLine(message)
                }

                let completeCallback: FFmpegSessionCompleteCallback = { [weak self] session in
                    self?.clearActiveSession()
                    if let s = session {
                        let rc = s.getReturnCode()
                        if rc?.isValueSuccess() == true {
                            Diagnostics.info("FFmpeg succeeded", category: .ffmpeg)
                            continuation.yield(EncodingProgress.succeeded())
                        } else if rc?.isValueCancel() == true || self?.cancelled == true {
                            Diagnostics.info("FFmpeg cancelled", category: .ffmpeg)
                            continuation.yield(EncodingProgress.cancelled())
                        } else {
                            let err = s.getFailStackTrace() ?? s.getOutput() ?? "unknown error"
                            let tail = Diagnostics.shared.takeFFmpegSessionLog()
                            Diagnostics.error(
                                "FFmpeg failed",
                                category: .ffmpeg,
                                metadata: [
                                    "returnCode": rc.map { "\($0.getValue())" } ?? "nil",
                                    "detail": err,
                                    "logTail": String(tail.suffix(1500)),
                                ]
                            )
                            // Prefer a short user-facing message; full log is in Diagnostics.
                            let short = Self.shortFFmpegError(err)
                            continuation.yield(EncodingProgress.failed(short))
                        }
                    } else {
                        Diagnostics.error("FFmpeg session was nil", category: .ffmpeg)
                        continuation.yield(EncodingProgress.failed("ffmpeg session was nil"))
                    }
                    continuation.finish()
                }

                let session = FFmpegKit.execute(
                    withArgumentsAsync: command,
                    withCompleteCallback: completeCallback,
                    withLogCallback: logCallback,
                    withStatisticsCallback: statisticsCallback
                )

                if let session {
                    self.storeActiveSession(session)
                    if self.cancelled { self.cancel() }
                } else {
                    continuation.yield(EncodingProgress.failed("ffmpeg failed to start a session"))
                    continuation.finish()
                }
            }

            continuation.onTermination = { [weak self] _ in
                self?.cancel()
            }
        }
    }

    // MARK: - Multi-command (synchronous, for GIF two-pass / target-size two-pass)

    private func runMultiCommand(
        _ commands: [[String]],
        source: URL
    ) -> AsyncStream<EncodingProgress> {
        AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in
            continuation.yield(EncodingProgress.running(fraction: 0, message: "Starting…"))

            Task.detached { [weak self] in
                guard let self else { continuation.finish(); return }
                if self.cancelled {
                    continuation.yield(EncodingProgress.cancelled())
                    continuation.finish()
                    return
                }

                let total = Double(commands.count)
                Diagnostics.shared.beginFFmpegSession()

                for (i, cmd) in commands.enumerated() {
                    if self.cancelled { break }

                    let phaseLabel = commands.count > 1 ? "Pass \(i + 1)/\(commands.count)" : "Encoding…"
                    continuation.yield(EncodingProgress.running(
                        fraction: Double(i) / total,
                        message: phaseLabel
                    ))
                    Diagnostics.info(
                        "FFmpeg multi-command pass",
                        category: .ffmpeg,
                        metadata: [
                            "pass": "\(i + 1)/\(commands.count)",
                            "args": Self.redactedArgsSummary(cmd),
                        ]
                    )

                    // Synchronous execution — blocks until done.
                    let session = FFmpegKit.execute(withArguments: cmd)

                    // Extract result.
                    guard let session else {
                        Diagnostics.error("FFmpeg session was nil", category: .ffmpeg)
                        continuation.yield(EncodingProgress.failed("ffmpeg session was nil"))
                        continuation.finish()
                        return
                    }

                    // Capture session output into diagnostics ring.
                    if let out = session.getOutput(), !out.isEmpty {
                        for line in out.split(separator: "\n", omittingEmptySubsequences: false) {
                            Diagnostics.shared.appendFFmpegLine(String(line))
                        }
                    }

                    let rc = session.getReturnCode()
                    if rc?.isValueSuccess() == true {
                        // Progress for this pass.
                        continuation.yield(EncodingProgress.running(
                            fraction: Double(i + 1) / total,
                            message: commands.count > 1 ? "Pass \(i + 1) done" : nil
                        ))
                    } else if rc?.isValueCancel() == true || self.cancelled {
                        Diagnostics.info("FFmpeg cancelled", category: .ffmpeg)
                        continuation.yield(EncodingProgress.cancelled())
                        continuation.finish()
                        return
                    } else {
                        let err = session.getFailStackTrace() ?? session.getOutput() ?? "unknown error"
                        let tail = Diagnostics.shared.takeFFmpegSessionLog()
                        Diagnostics.error(
                            "FFmpeg multi-pass failed",
                            category: .ffmpeg,
                            metadata: [
                                "pass": "\(i + 1)",
                                "returnCode": rc.map { "\($0.getValue())" } ?? "nil",
                                "detail": err,
                                "logTail": String(tail.suffix(1500)),
                            ]
                        )
                        continuation.yield(EncodingProgress.failed(Self.shortFFmpegError(err)))
                        continuation.finish()
                        return
                    }
                }

                if !self.cancelled {
                    continuation.yield(EncodingProgress.succeeded())
                }
                continuation.finish()
            }

            continuation.onTermination = { [weak self] _ in
                self?.cancel()
            }
        }
    }

    // MARK: - Image conversion (UIImage + ImageIO, no ffmpeg)

    /// Load stills including Apple ProRAW / camera RAW via ImageIO when UIImage fails.
    private static func loadUIImage(from url: URL) -> UIImage? {
        if let image = UIImage(contentsOfFile: url.path) {
            return image
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceShouldCache: true,
            kCGImageSourceShouldAllowFloat: true,
        ]
        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private func imageStream(
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress> {
        AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in

            continuation.yield(EncodingProgress.running(fraction: 0, message: "Decoding image…"))

            Task.detached { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }

                if self.cancelled {
                    continuation.yield(EncodingProgress.cancelled())
                    continuation.finish()
                    return
                }

                guard let image = Self.loadUIImage(from: source) else {
                    continuation.yield(EncodingProgress.failed(
                        "can't read image — format unsupported on this device"))
                    continuation.finish()
                    return
                }

                if self.cancelled {
                    continuation.yield(EncodingProgress.cancelled())
                    continuation.finish()
                    return
                }

                continuation.yield(EncodingProgress.running(fraction: 0.5, message: "Encoding…"))

                let outExt = destination.pathExtension.lowercased()
                let success: Bool
                let crf = profile.qualityCRF ?? 50
                // Pixel rewrite never copies EXIF/GPS — strip is inherent.
                let strip = profile.stripMetadata || profile.id.isStripOnly

                switch outExt {
                case "png":
                    success = image.writePNG(to: destination)
                case "jpg", "jpeg":
                    // Strip-only: high quality rewrite; convert: map CRF → quality.
                    let jpegQ: Double
                    if profile.id.isStripOnly {
                        jpegQ = 0.92
                    } else {
                        jpegQ = max(0.0, min(1.0, 1.0 - Double(crf - 1) / 30.0))
                    }
                    success = image.writeJPEG(to: destination, quality: jpegQ)
                case "heic":
                    let q: Double
                    if profile.id.isStripOnly {
                        q = 0.92
                    } else {
                        q = max(0.0, min(1.0, 1.0 - Double(crf) / 100.0))
                    }
                    success = UIImage.writeHEIC(
                        image: image,
                        to: destination,
                        quality: q,
                        stripMetadata: strip
                    )
                case "webp", "bmp", "tif", "tiff", "gif":
                    // Fallback: write PNG when destination is an odd still format.
                    success = image.writePNG(to: destination)
                default:
                    // Strip-only with unknown still extension → try JPEG.
                    success = image.writeJPEG(to: destination, quality: 0.92)
                }

                if self.cancelled {
                    try? FileManager.default.removeItem(at: destination)
                    continuation.yield(EncodingProgress.cancelled())
                } else if success {
                    continuation.yield(EncodingProgress.succeeded())
                } else {
                    continuation.yield(EncodingProgress.failed("image encoding failed"))
                }
                continuation.finish()
            }

            continuation.onTermination = { [weak self] _ in
                self?.cancel()
            }
        }
    }

    // MARK: - Session helpers

    private var cancelled: Bool {
        state.withLock { $0.isCancelled }
    }

    private func storeActiveSession(_ session: FFmpegSession) {
        // AbstractSession implements -getSessionId (Session protocol), but Swift
        // often fails to import it as a member on FFmpegSession. Call via runtime.
        let sessionId = Self.sessionId(from: session)
        state.withLock { s in
            s.activeSession = session
            s.activeSessionId = sessionId
        }
    }

    /// Reads FFmpegKit's `-getSessionId` (returns `long`) via the ObjC runtime.
    private static func sessionId(from session: FFmpegSession) -> Int {
        let sel = NSSelectorFromString("getSessionId")
        guard session.responds(to: sel),
              let imp = class_getMethodImplementation(object_getClass(session), sel)
        else { return 0 }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Int
        let getter = unsafeBitCast(imp, to: Getter.self)
        return getter(session, sel)
    }

    private func clearActiveSession() {
        state.withLock { s in
            s.activeSession = nil
            s.activeSessionId = 0
        }
    }

    // MARK: - Diagnostics helpers

    /// Summarise argv without leaking full paths (extensions only).
    private static func redactedArgsSummary(_ args: [String]) -> String {
        args.map { token in
            if token.hasPrefix("/") || token.contains(".app/") || token.contains("Containers/") {
                let ext = (token as NSString).pathExtension
                return ext.isEmpty ? "<path>" : "<file>.\(ext.lowercased())"
            }
            if token.count > 80 { return String(token.prefix(80)) + "…" }
            return token
        }
        .joined(separator: " ")
    }

    /// Collapse multi-line ffmpeg dumps into one short UI string.
    private static func shortFFmpegError(_ raw: String) -> String {
        let redacted = Diagnostics.redact(raw)
        // Prefer the last non-empty meaningful line.
        let lines = redacted
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let pick = lines.last(where: {
            $0.localizedCaseInsensitiveContains("error")
                || $0.localizedCaseInsensitiveContains("failed")
                || $0.localizedCaseInsensitiveContains("invalid")
                || $0.localizedCaseInsensitiveContains("disabled")
        }) ?? lines.last ?? "ffmpeg failed"
        if pick.count > 280 {
            return String(pick.suffix(280))
        }
        return pick
    }

    // MARK: - Duration probe (pure async, no semaphore)

    private static func probeDurationSeconds(of url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        do {
            let dur = try await asset.load(.duration)
            if dur.isValid, dur.value != 0 {
                let s = CMTimeGetSeconds(dur)
                if s.isFinite, s > 0 { return s }
            }
        } catch {}
        return nil
    }

    // MARK: - Profile → ffmpeg commands (supports multi-pass)

    /// Returns one or more ffmpeg command arrays. Most profiles (including GIF)
    /// return a single command. AV1 target-size returns two (pass 1 + pass 2).
    static func commands(
        for profile: EncodingProfile,
        source: URL,
        destination: URL
    ) -> [[String]] {
        // GIF: in-filter two-pass palette (no intermediate PNG — zlib disabled in our build).
        if profile.id == .convertToGIF {
            return gifCommands(for: profile, source: source, destination: destination)
        }

        // Target file size: two-pass bitrate encoding.
        // Only for AV1 (already software-only). H.264/HEVC target-size is
        // handled by HardwareEncoder with computed bitrate (single pass, fast).
        if profile.targetFileSizeBytes > 0,
           profile.id == .nextGenWeb {
            return twoPassCommands(for: profile, source: source, destination: destination)
        }

        // Everything else: single command.
        let cmd = command(for: profile, source: source, destination: destination)
        return cmd.isEmpty ? [] : [cmd]
    }

    // MARK: - GIF (in-filter two-pass palette — near-HD quality)

    /// High-quality GIF via a single ffmpeg invocation:
    /// `split` → `palettegen` (full-clip stats) → `paletteuse` (sierra2_4a dither).
    ///
    /// Important: our LGPL FFmpeg build has zlib/PNG disabled, so we must NOT
    /// write an intermediate palette PNG. The filter graph keeps the palette
    /// in memory and still does true two-pass colour analysis.
    ///
    /// Defaults: 1080px wide, 20 fps, 256 colours.
    private static func gifCommands(
        for profile: EncodingProfile,
        source: URL,
        destination: URL
    ) -> [[String]] {
        // qualityCRF is palette colour count (32…256). Default full palette.
        let paletteSize = max(32, min(256, profile.qualityCRF ?? 256))
        // Prefer destination maxResolution when set; otherwise 1080 for near-HD GIFs.
        // Floor at 720 so aggressive destination presets don't destroy GIF quality.
        let requested = profile.maxResolution > 0 ? profile.maxResolution : 1080
        let maxRes = max(720, min(1920, requested))
        let fps = 20

        var trimArgs: [String] = []
        if profile.isTrimmed {
            if profile.trimStart > 0 {
                trimArgs += ["-ss", String(format: "%.2f", profile.trimStart)]
            }
            if profile.trimEnd > 0 {
                trimArgs += ["-to", String(format: "%.2f", profile.trimEnd)]
            }
        }

        // In-memory two-pass: analyse full clip for palette, then dither.
        // sierra2_4a = smooth error-diffusion (best general photographic dither).
        let filter =
            "[0:v]fps=\(fps),scale=\(maxRes):-2:flags=lanczos,split[s0][s1];" +
            "[s0]palettegen=stats_mode=full:max_colors=\(paletteSize):reserve_transparent=0[p];" +
            "[s1][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle"

        let cmd: [String] = ["-y"] + trimArgs + [
            "-i", source.path,
            "-filter_complex", filter,
            "-f", "gif",
            "-loop", "0",
            destination.path,
        ]

        return [cmd]
    }

    // MARK: - Two-pass target size

    private static func twoPassCommands(
        for profile: EncodingProfile,
        source: URL,
        destination: URL
    ) -> [[String]] {
        // Estimate duration for bitrate calculation.
        // Use trim duration if trimmed, otherwise we need the full duration.
        // Since we can't probe here (static), we use a conservative estimate:
        // the bitrate is computed in command(for:) and we reuse it.
        let baseCmd = command(for: profile, source: source, destination: destination)

        // Extract the computed -b:v value from the base command.
        var bitrateBps = "1000000"
        if let bvIdx = baseCmd.firstIndex(of: "-b:v"), bvIdx + 1 < baseCmd.count {
            bitrateBps = baseCmd[bvIdx + 1]
        }

        var trimArgs: [String] = []
        if profile.isTrimmed {
            if profile.trimStart > 0 {
                trimArgs += ["-ss", String(format: "%.2f", profile.trimStart)]
            }
            if profile.trimEnd > 0 {
                trimArgs += ["-to", String(format: "%.2f", profile.trimEnd)]
            }
        }

        // Determine codec and audio args from the base command.
        let codec = profile.id == .nextGenWeb ? "libaom-av1" : (
            profile.id == .highEfficiency ? "libx265" : "libx264"
        )
        // For two-pass we must use software encoders (x264/x265), not VideoToolbox.
        // HardwareEncoder doesn't support two-pass, so FFmpegEngine handles it.
        let audioArgs: [String]
        switch profile.id {
        case .nextGenWeb:
            audioArgs = ["-c:a", "aac", "-b:a", "128k"]
        default:
            audioArgs = ["-c:a", "aac", "-b:a", "128k"]
        }

        var vfArgs: [String] = []
        if profile.maxResolution > 0 {
            vfArgs = ["-vf", "scale=-2:\(profile.maxResolution)"]
        }

        let passlogPrefix = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-2pass-\(UUID().uuidString)").path

        // Pass 1: analysis (no output file, just stats).
        var pass1: [String] = [
            "-y",
        ] + trimArgs + [
            "-i", source.path,
            "-c:v", codec,
            "-b:v", bitrateBps,
            "-pass", "1",
            "-passlogfile", passlogPrefix,
            "-an",
            "-f", "null",
        ]
        pass1 += vfArgs
        pass1 += ["/dev/null"]

        // Pass 2: actual encode.
        var pass2: [String] = [
            "-y",
        ] + trimArgs + [
            "-i", source.path,
            "-c:v", codec,
            "-b:v", bitrateBps,
            "-pass", "2",
            "-passlogfile", passlogPrefix,
        ]
        pass2 += audioArgs
        pass2 += vfArgs
        if profile.stripMetadata {
            pass2 += ["-map_metadata", "-1", "-map_chapters", "-1"]
        }
        pass2 += ["-movflags", "+faststart"]
        pass2 += [destination.path]

        return [pass1, pass2]
    }

    // MARK: - Profile → ffmpeg command (single)

    static func command(
        for profile: EncodingProfile,
        source: URL,
        destination: URL
    ) -> [String] {
        let crf = profile.qualityCRF
        var args: [String]

        // Trim input bounds (applied before output options).
        var trimArgs: [String] = []
        if profile.isTrimmed {
            if profile.trimStart > 0 {
                trimArgs += ["-ss", String(format: "%.2f", profile.trimStart)]
            }
            if profile.trimEnd > 0 {
                trimArgs += ["-to", String(format: "%.2f", profile.trimEnd)]
            }
        }

        switch profile.id {
        case .nextGenWeb:
            args = [
                "-y",
                "-i", source.path,
                "-c:v", "libaom-av1",
                "-cpu-used", "4",
                "-row-mt", "1",
                "-crf", "\(crf ?? 32)",
                "-b:v", "0",
                "-c:a", "aac",
                "-b:a", "128k",
                "-movflags", "+faststart",
            ]

        case .convertToGIF:
            // GIF is handled by gifCommand() via commands(for:) — never reaches here.
            return []

        case .extractAudio:
            args = [
                "-y",
                "-i", source.path,
                "-vn", "-sn",
                "-map", "0:a:0",
                "-c:a", "libmp3lame",
                "-b:a", "192k",
            ]

        case .extractAudioAAC:
            // AAC in M4A — Apple-native, smaller than MP3 at same quality.
            args = [
                "-y",
                "-i", source.path,
                "-vn", "-sn",
                "-map", "0:a:0",
                "-c:a", "aac",
                "-b:a", "160k",
            ]

        case .extractAudioWAV:
            // Uncompressed WAV — perfect quality, large file.
            args = [
                "-y",
                "-i", source.path,
                "-vn", "-sn",
                "-map", "0:a:0",
                "-c:a", "pcm_s16le",
            ]

        case .convertToOGG:
            let bitrate = 24 + (10 - (crf ?? 5)) * 23
            args = [
                "-y",
                "-i", source.path,
                "-c:a", "libopus",
                "-b:a", "\(bitrate)k",
            ]

        case .convertToFLAC:
            args = [
                "-y",
                "-i", source.path,
                "-c:a", "flac",
                "-compression_level", "\(crf ?? 5)",
            ]

        case .convertToMP3:
            let vbrQ = crf ?? 4
            args = [
                "-y",
                "-i", source.path,
                "-c:a", "libmp3lame",
                "-q:a", "\(vbrQ)",
            ]

        case .stripMetadataOnly:
            args = [
                "-y",
                "-i", source.path,
                "-map", "0",
                "-c", "copy",
                "-map_metadata", "-1",
                "-map_chapters", "-1",
            ]
            let ext = destination.pathExtension.lowercased()
            if ext == "mp4" || ext == "m4v" || ext == "mov" {
                args += ["-movflags", "+faststart"]
            }

        case .convertToPNG, .convertToJPEG, .convertToHEIC:
            return []

        case .highEfficiency, .maxCompatibility:
            return []
        }

        // Strip container metadata / chapters when requested (compress presets).
        if profile.stripMetadata, profile.id != .stripMetadataOnly {
            args += ["-map_metadata", "-1", "-map_chapters", "-1"]
        }

        // Apply resolution downscale for video presets.
        if profile.maxResolution > 0,
           profile.id.mediaType == .video || profile.id == .nextGenWeb {
            args += ["-vf", "scale=-2:\(profile.maxResolution)"]
        }

        // Target file size: compute bitrate from target / duration.
        if profile.targetFileSizeBytes > 0, profile.id.supportsTargetSize {
            let duration = max(1.0, profile.trimEnd > 0 ? profile.trimEnd - profile.trimStart : 0)
            // Target bitrate = (targetBytes * 8) / duration, minus 10% for container overhead.
            let targetBits = Double(profile.targetFileSizeBytes) * 8.0 * 0.9
            let bitrateBps = Int(targetBits / duration)
            if bitrateBps > 0 {
                // Remove CRF, use bitrate mode.
                args.removeAll { $0 == "-crf" }
                // Also remove the value after -crf.
                if let crfIdx = args.firstIndex(of: "-crf") {
                    if crfIdx + 1 < args.count {
                        args.remove(at: crfIdx + 1)
                    }
                    args.remove(at: crfIdx)
                }
                args.removeAll { $0 == "-b:v" }
                if let bvIdx = args.firstIndex(of: "-b:v") {
                    if bvIdx + 1 < args.count {
                        args.remove(at: bvIdx + 1)
                    }
                    args.remove(at: bvIdx)
                }
                args += ["-b:v", "\(bitrateBps)"]
            }
        }

        // Insert trim args before the input (so -ss/-to apply to input seeking).
        if !trimArgs.isEmpty {
            // For -ss before -i (input seeking), insert at the start after -y.
            if let yIdx = args.firstIndex(of: "-y") {
                args.insert(contentsOf: trimArgs, at: yIdx + 1)
            } else {
                args.insert(contentsOf: trimArgs, at: 0)
            }
        }

        args.append(destination.path)
        return args
    }
}

// MARK: - UIImage → file helpers

private extension UIImage {

    func writePNG(to url: URL) -> Bool {
        // pngData() encodes pixels only — no EXIF/GPS from the source UIImage.
        guard let data = pngData() else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    func writeJPEG(to url: URL, quality: Double) -> Bool {
        // jpegData() encodes pixels only — source EXIF is not preserved.
        guard let data = jpegData(compressionQuality: CGFloat(quality)) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// Encode a UIImage to HEIC using ImageIO.
    /// When `stripMetadata` is true (default for privacy toggle), only compression
    /// quality is written — no EXIF/GPS dictionaries are attached.
    static func writeHEIC(
        image: UIImage,
        to url: URL,
        quality: Double,
        stripMetadata: Bool = true
    ) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let type = UTType.heic.identifier  // "public.heic"
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, type as CFString, 1, nil
        ) else { return false }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: quality
        ]
        // Explicitly avoid attaching orientation/EXIF bags when stripping.
        // (We never copy source metadata into props either way.)
        if stripMetadata {
            props[kCGImagePropertyExifDictionary] = [:]
            props[kCGImagePropertyGPSDictionary] = [:]
            props[kCGImagePropertyTIFFDictionary] = [:]
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }
}
