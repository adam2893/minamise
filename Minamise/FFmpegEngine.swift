import Foundation
import ffmpegkit
@preconcurrency import AVFoundation
import ObjectiveC
import os

/// Swift wrapper around the vendored FFmpegKit Objective-C library, with
/// still-image conversions handled via ImageIO (no ffmpeg).
///
/// ffmpeg handles:
///   - Video re-encoding (Experimental AV1 via libaom-av1)
///   - Audio conversion (MP3 via libmp3lame, Opus, FLAC)
///
/// ImageIO handles:
///   - Image conversions (incl. RAW/ProRAW) → PNG/JPEG/HEIC
///   - Metadata: preserved unless `profile.stripMetadata` / strip-only profile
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

        return run(
            Self.commands(for: profile, source: source, destination: destination),
            source: source,
            profile: profile
        )
    }

    // MARK: - Command execution

    /// Runs the commands in order (AV1 target size needs two passes). Every pass is
    /// an async session, so `cancel()` can always reach the one in flight.
    private func run(
        _ commands: [[String]],
        source: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress> {
        AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in
            continuation.yield(EncodingProgress.running(fraction: 0, message: String(localized: "Starting encode…")))

            Task { [weak self] in
                guard let self else { continuation.finish(); return }

                let duration = profile.encodedDuration(of: await Self.probeDurationSeconds(of: source)) ?? 0
                Self.cleanPassLogs()
                defer {
                    Self.cleanPassLogs()
                    continuation.finish()
                }
                Diagnostics.shared.beginFFmpegSession()

                for (index, command) in commands.enumerated() {
                    if self.cancelled { break }

                    let pass = commands.count > 1 ? "\(index + 1)/\(commands.count)" : nil
                    Diagnostics.info(
                        "FFmpeg start",
                        category: .ffmpeg,
                        metadata: ["pass": pass ?? "1/1", "args": Self.redactedArgsSummary(command)]
                    )

                    let session = await self.execute(command) { stats in
                        let seconds = Double(stats.getTime()) / 1000.0
                        let passFraction = duration > 0
                            ? min(1.0, max(0, seconds / duration))
                            : min(1.0, Double(stats.getSize()) / 10_000_000.0)
                        continuation.yield(EncodingProgress.running(
                            fraction: (Double(index) + passFraction) / Double(commands.count),
                            timeSeconds: seconds,
                            speed: stats.getSpeed(),
                            message: pass
                        ))
                    }

                    guard let session else {
                        Diagnostics.error("FFmpeg failed to start a session", category: .ffmpeg)
                        continuation.yield(EncodingProgress.failed(String(localized: "ffmpeg failed to start a session")))
                        return
                    }

                    let rc = session.getReturnCode()
                    if rc?.isValueCancel() == true { self.cancel() }
                    if self.cancelled { break }
                    guard rc?.isValueSuccess() == true else {
                        let err = session.getFailStackTrace() ?? session.getOutput() ?? "unknown error"
                        let tail = Diagnostics.shared.takeFFmpegSessionLog()
                        Diagnostics.error(
                            "FFmpeg failed",
                            category: .ffmpeg,
                            metadata: [
                                "pass": pass ?? "1/1",
                                "returnCode": rc.map { "\($0.getValue())" } ?? "nil",
                                "detail": err,
                                "logTail": String(tail.suffix(1500)),
                            ]
                        )
                        // Prefer a short user-facing message; full log is in Diagnostics.
                        continuation.yield(EncodingProgress.failed(Self.shortFFmpegError(err)))
                        return
                    }
                }

                if self.cancelled {
                    Diagnostics.info("FFmpeg cancelled", category: .ffmpeg)
                    continuation.yield(EncodingProgress.cancelled())
                } else {
                    Diagnostics.info("FFmpeg succeeded", category: .ffmpeg)
                    continuation.yield(EncodingProgress.succeeded())
                }
            }

            continuation.onTermination = { [weak self] _ in
                self?.cancel()
            }
        }
    }

    /// Runs one command to completion. Returns nil when no session could start.
    private func execute(
        _ command: [String],
        onStatistics: @escaping (Statistics) -> Void
    ) async -> FFmpegSession? {
        let session: FFmpegSession? = await withCheckedContinuation { continuation in
            let started = FFmpegKit.execute(
                withArgumentsAsync: command,
                withCompleteCallback: { continuation.resume(returning: $0) },
                withLogCallback: { log in
                    Diagnostics.shared.appendFFmpegLine(log?.getMessage() ?? "")
                },
                withStatisticsCallback: { [weak self] stats in
                    guard let self, !self.cancelled, let stats else { return }
                    onStatistics(stats)
                }
            )
            guard let started else {
                continuation.resume(returning: nil)
                return
            }
            self.storeActiveSession(started)
            if self.cancelled { self.cancel() }
        }
        clearActiveSession()
        return session
    }

    // MARK: - Image conversion (ImageIO, no ffmpeg)

    private func imageStream(
        source: URL,
        destination: URL,
        profile: EncodingProfile
    ) -> AsyncStream<EncodingProgress> {
        AsyncStream<EncodingProgress>(bufferingPolicy: .unbounded) { [weak self] continuation in

            continuation.yield(EncodingProgress.running(fraction: 0, message: String(localized: "Decoding image…")))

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

                continuation.yield(EncodingProgress.running(fraction: 0.5, message: String(localized: "Encoding…")))

                let outExt = destination.pathExtension.lowercased()
                let crf = profile.qualityCRF ?? 50
                let strip = profile.stripMetadata || profile.id.isStripOnly

                let utType: UTType
                let quality: Double?
                switch outExt {
                case "png":
                    utType = .png
                    quality = nil
                case "jpg", "jpeg":
                    utType = .jpeg
                    quality = profile.id.isStripOnly
                        ? 0.92
                        : max(0.0, min(1.0, 1.0 - Double(crf - 1) / 30.0))
                case "heic":
                    utType = .heic
                    quality = profile.id.isStripOnly
                        ? 0.92
                        : max(0.0, min(1.0, 1.0 - Double(crf) / 100.0))
                case "webp", "bmp", "tif", "tiff", "gif":
                    // Odd still targets → PNG container.
                    utType = .png
                    quality = nil
                default:
                    utType = .jpeg
                    quality = 0.92
                }

                try? FileManager.default.removeItem(at: destination)
                let success = ImageIOTranscoder.convert(
                    from: source,
                    to: destination,
                    type: utType,
                    lossyQuality: quality,
                    stripMetadata: strip
                )

                if self.cancelled {
                    try? FileManager.default.removeItem(at: destination)
                    continuation.yield(EncodingProgress.cancelled())
                } else if success {
                    continuation.yield(EncodingProgress.succeeded())
                } else {
                    continuation.yield(EncodingProgress.failed(String(localized: "image encoding failed")))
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
        // min(iw, …) keeps small sources from being upscaled.
        // sierra2_4a = smooth error-diffusion (best general photographic dither).
        let filter =
            "[0:v]fps=\(fps),scale='min(iw,\(maxRes))':-2:flags=lanczos,split[s0][s1];" +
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
        // A target above the source size would only inflate the file.
        let sourceBytes = (try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let targetBytes = min(Double(profile.targetFileSizeBytes), sourceBytes.map(Double.init) ?? .infinity)
        // Leaves 10% for overhead and room for the 128k audio track.
        let targetBitrate = profile.encodedDuration(of: profile.sourceDurationSeconds).map {
            max(100_000, Int(targetBytes * 8.0 * 0.9 / $0) - 128_000)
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

        // Two-pass currently runs for AV1 only; keep the codec generic for future use.
        let codec = profile.id == .nextGenWeb ? "libaom-av1"
            : (profile.id == .highEfficiency ? "libx265" : "libx264")

        var codecArgs: [String] = ["-c:v", codec]
        if let targetBitrate {
            codecArgs += ["-b:v", "\(targetBitrate)"]
        } else {
            // No duration available - fall back to CRF so the encode still works.
            codecArgs += ["-b:v", "0", "-crf", "\(profile.qualityCRF ?? 32)"]
        }
        if profile.id == .nextGenWeb {
            codecArgs += Self.av1SpeedArgs
        }

        var vfArgs: [String] = []
        if profile.maxResolution > 0 {
            vfArgs = ["-vf", Self.scaleFilter(maxResolution: profile.maxResolution)]
        }

        let passlogPrefix = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-2pass-\(UUID().uuidString)").path

        // Pass 1: analysis only.
        var pass1: [String] = ["-y"] + trimArgs + ["-i", source.path]
        pass1 += codecArgs
        pass1 += ["-pass", "1", "-passlogfile", passlogPrefix, "-an", "-f", "null"]
        pass1 += vfArgs
        pass1 += ["/dev/null"]

        // Pass 2: the real encode.
        var pass2: [String] = ["-y"] + trimArgs + ["-i", source.path]
        pass2 += codecArgs
        pass2 += ["-pass", "2", "-passlogfile", passlogPrefix]
        pass2 += ["-c:a", "aac", "-b:a", "128k"]
        pass2 += vfArgs
        if profile.stripMetadata {
            pass2 += ["-map_metadata", "-1", "-map_chapters", "-1"]
        }
        pass2 += ["-movflags", "+faststart", destination.path]

        return [pass1, pass2]
    }

    // MARK: - Filters

    /// On cancel FFmpeg still encodes every frame libaom has queued. The default
    /// 35-frame lookahead kept the CPU busy long after the user pressed Cancel.
    private static let av1SpeedArgs = ["-cpu-used", "6", "-row-mt", "1", "-lag-in-frames", "16"]

    /// Caps the shorter side ("720p" = 1280×720) without ever upscaling.
    /// -2 on the untouched axis keeps the derived dimension even for 4:2:0.
    private static func scaleFilter(maxResolution: Int) -> String {
        let cap = max(2, maxResolution)
        return "scale='if(gt(iw,ih),-2,min(iw,\(cap)))':'if(gt(iw,ih),min(ih,\(cap)),-2)'"
    }

    /// Two-pass writes -passlogfile artefacts into tmp; clear them between runs.
    private static func cleanPassLogs() {
        let tmp = FileManager.default.temporaryDirectory
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: tmp.path) else { return }
        for name in names where name.hasPrefix("minamise-2pass-") {
            try? FileManager.default.removeItem(at: tmp.appendingPathComponent(name))
        }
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
                "-crf", "\(crf ?? 32)",
                "-b:v", "0",
                "-c:a", "aac",
                "-b:a", "128k",
                "-movflags", "+faststart",
            ] + Self.av1SpeedArgs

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
                // Not "-map 0": data streams can carry timed GPS, which
                // -map_metadata doesn't touch.
                "-map", "0:v?", "-map", "0:a?", "-map", "0:s?",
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

        // Apply a resolution cap for re-encoded video. Stream copy can't be filtered.
        if profile.maxResolution > 0, profile.id.mediaType == .video, !profile.id.isStripOnly {
            args += ["-vf", Self.scaleFilter(maxResolution: profile.maxResolution)]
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
