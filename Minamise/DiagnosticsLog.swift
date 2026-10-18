import Foundation
import os
import UIKit

/// Privacy-first local diagnostics.
///
/// - Logs stay on-device in a ring buffer (never auto-uploaded).
/// - Paths are redacted (no full container UUIDs / user filenames in exports).
/// - Media content is never logged — only metadata about encode attempts.
/// - Users explicitly share a report via the system share sheet.
enum Diagnostics {

    static let shared = Store()

    // MARK: - Levels & categories

    enum Level: String, Sendable {
        case debug, info, warning, error
    }

    enum Category: String, Sendable {
        case app, import_, encode, ffmpeg, hardware, photos, iap, share
        var label: String {
            switch self {
            case .import_: return "import"
            default: return rawValue
            }
        }
    }

    // MARK: - Convenience

    static func debug(_ message: String, category: Category = .app, metadata: [String: String] = [:]) {
        shared.log(.debug, category: category, message: message, metadata: metadata)
    }

    static func info(_ message: String, category: Category = .app, metadata: [String: String] = [:]) {
        shared.log(.info, category: category, message: message, metadata: metadata)
    }

    static func warning(_ message: String, category: Category = .app, metadata: [String: String] = [:]) {
        shared.log(.warning, category: category, message: message, metadata: metadata)
    }

    static func error(_ message: String, category: Category = .app, metadata: [String: String] = [:]) {
        shared.log(.error, category: category, message: message, metadata: metadata)
    }

    /// Record a structured encode attempt (success or failure).
    static func encodeEvent(
        profile: String,
        engine: String,
        success: Bool,
        detail: String? = nil,
        sourceExt: String? = nil,
        outputExt: String? = nil,
        durationSec: Double? = nil,
        inputBytes: Int64? = nil,
        outputBytes: Int64? = nil
    ) {
        var meta: [String: String] = [
            "profile": profile,
            "engine": engine,
            "result": success ? "ok" : "fail",
        ]
        if let sourceExt { meta["srcExt"] = sourceExt.lowercased() }
        if let outputExt { meta["outExt"] = outputExt.lowercased() }
        if let durationSec, durationSec.isFinite { meta["durationSec"] = String(durationSec) }
        if let inputBytes { meta["inBytes"] = "\(inputBytes)" }
        if let outputBytes { meta["outBytes"] = "\(outputBytes)" }
        if let detail {
            meta["detail"] = redact(detail)
        }
        shared.log(
            success ? .info : .error,
            category: .encode,
            message: success ? "Encode succeeded" : "Encode failed",
            metadata: meta
        )
    }

    // MARK: - Store

    final class Store: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: State())
        private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Minamise", category: "Diagnostics")

        private static let isoFormatter: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter
        }()

        private static let isoFormatterFractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        private struct State {
            var entries: [Entry] = []
            /// Rolling FFmpeg stderr/stdout lines for the active session only.
            var ffmpegSessionLines: [String] = []
            let maxEntries = 400
            let maxFFmpegLines = 120
        }

        struct Entry: Sendable {
            let date: Date
            let level: Level
            let category: Category
            let message: String
            let metadata: [String: String]
        }

        func log(
            _ level: Level,
            category: Category,
            message: String,
            metadata: [String: String] = [:]
        ) {
            let safeMessage = Diagnostics.redact(message)
            var safeMeta: [String: String] = [:]
            for (k, v) in metadata {
                safeMeta[k] = Diagnostics.redact(v)
            }

            let entry = Entry(
                date: Date(),
                level: level,
                category: category,
                message: safeMessage,
                metadata: safeMeta
            )

            lock.withLock { state in
                state.entries.append(entry)
                if state.entries.count > state.maxEntries {
                    state.entries.removeFirst(state.entries.count - state.maxEntries)
                }
            }

            // Mirror to unified logging (Console.app / device logs).
            let line = formatLine(entry)
            switch level {
            case .debug:   logger.debug("\(line, privacy: .public)")
            case .info:    logger.info("\(line, privacy: .public)")
            case .warning: logger.warning("\(line, privacy: .public)")
            case .error:   logger.error("\(line, privacy: .public)")
            }
        }

        // MARK: FFmpeg session capture

        func beginFFmpegSession() {
            lock.withLock { $0.ffmpegSessionLines.removeAll(keepingCapacity: true) }
        }

        func appendFFmpegLine(_ line: String) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let safe = Diagnostics.redact(trimmed)
            lock.withLock { state in
                state.ffmpegSessionLines.append(safe)
                if state.ffmpegSessionLines.count > state.maxFFmpegLines {
                    state.ffmpegSessionLines.removeFirst(
                        state.ffmpegSessionLines.count - state.maxFFmpegLines
                    )
                }
            }
        }

        /// Snapshot + clear the current FFmpeg session buffer (call on failure).
        func takeFFmpegSessionLog() -> String {
            lock.withLock { state in
                let text = state.ffmpegSessionLines.joined(separator: "\n")
                state.ffmpegSessionLines.removeAll(keepingCapacity: true)
                return text
            }
        }

        // MARK: Export

        /// Full redacted diagnostics report for sharing with the developer.
        func exportReport() -> String {
            let entries = lock.withLock { $0.entries }
            let ffmpegTail = lock.withLock { $0.ffmpegSessionLines }

            var lines: [String] = []
            lines.append("Minamise Diagnostics Report")
            lines.append("Generated: \(Self.isoFormatter.string(from: Date.now))")
            lines.append("")
            lines.append("=== Device ===")
            lines.append(contentsOf: deviceLines())
            lines.append("")
            lines.append("=== Recent Events (newest last, max \(entries.count)) ===")
            if entries.isEmpty {
                lines.append("(no events yet)")
            } else {
                for e in entries {
                    lines.append(formatLine(e, dateFormatter: Self.isoFormatterFractional))
                }
            }

            if !ffmpegTail.isEmpty {
                lines.append("")
                lines.append("=== Active FFmpeg Session Tail ===")
                lines.append(contentsOf: ffmpegTail)
            }

            lines.append("")
            lines.append("=== Privacy ===")
            lines.append("Paths and filenames are redacted. No media content is included.")
            lines.append("This report is only shared when you explicitly export it.")
            return lines.joined(separator: "\n")
        }

        /// Write report to a temp file suitable for UIActivityViewController.
        func exportReportFile() throws -> URL {
            let text = exportReport()
            let name = "Minamise-Diagnostics-\(Int(Date.now.timeIntervalSince1970)).txt"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }

        func clear() {
            lock.withLock { state in
                state.entries.removeAll()
                state.ffmpegSessionLines.removeAll()
            }
            info("Diagnostics cleared", category: .app)
        }

        var entryCount: Int {
            lock.withLock { $0.entries.count }
        }

        // MARK: Formatting

        private func formatLine(
            _ entry: Entry,
            dateFormatter: ISO8601DateFormatter? = nil
        ) -> String {
            let ts: String
            if let dateFormatter {
                ts = dateFormatter.string(from: entry.date)
            } else {
                ts = Self.isoFormatter.string(from: entry.date)
            }
            var line = "[\(ts)] [\(entry.level.rawValue.uppercased())] [\(entry.category.label)] \(entry.message)"
            if !entry.metadata.isEmpty {
                let pairs = entry.metadata.keys.sorted().map { "\($0)=\(entry.metadata[$0] ?? "")" }
                line += " {" + pairs.joined(separator: ", ") + "}"
            }
            return line
        }

        private func deviceLines() -> [String] {
            let device = UIDevice.current
            var lines = [
                "App: \(AppInfo.displayName) \(AppInfo.shortVersion) (\(AppInfo.buildNumber))",
                "Bundle: \(Bundle.main.bundleIdentifier ?? "?")",
                "iOS: \(device.systemName) \(device.systemVersion)",
                "Device: \(device.model) / \(machineIdentifier())",
                "Locale: \(Locale.current.identifier)",
                "Timezone: \(TimeZone.current.identifier)",
            ]
            #if DEBUG
            lines.append("Build: Debug")
            #else
            lines.append("Build: Release")
            #endif
            if let thermal = ProcessInfo.processInfo.thermalStateDescription {
                lines.append("Thermal: \(thermal)")
            }
            let mem = ProcessInfo.processInfo.physicalMemory
            lines.append("RAM: \(ByteCountFormatter.string(fromByteCount: Int64(mem), countStyle: .memory))")
            return lines
        }

        private func machineIdentifier() -> String {
            var systemInfo = utsname()
            uname(&systemInfo)
            return withUnsafePointer(to: &systemInfo.machine) {
                $0.withMemoryRebound(to: CChar.self, capacity: 1) {
                    String(validatingUTF8: $0) ?? "unknown"
                }
            }
        }
    }

    // MARK: - Redaction

    private static let containerRegex = try? NSRegularExpression(
        pattern: #"/var/mobile/Containers/[^/\s]+/[^/\s]+/[0-9A-Fa-f-]{36}"#,
        options: []
    )
    private static let uuidRegex = try? NSRegularExpression(
        pattern: #"[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"#,
        options: []
    )
    private static let homeRegex = try? NSRegularExpression(
        pattern: #"/Users/[^/\s]+"#,
        options: []
    )
    private static let pathRegex = try? NSRegularExpression(
        pattern: #"(/(?:private/)?(?:var|tmp|Users)[^\s:\"']+)"#,
        options: []
    )

    /// Strip container UUIDs, absolute home paths, and long path segments.
    static func redact(_ text: String) -> String {
        var s = text

        // /var/mobile/Containers/Data/Application/<UUID>/...
        if let regex = containerRegex {
            s = regex.stringByReplacingMatches(
                in: s,
                range: NSRange(s.startIndex..., in: s),
                withTemplate: "<AppContainer>"
            )
        }

        // Generic UUID paths
        if let regex = uuidRegex {
            s = regex.stringByReplacingMatches(
                in: s,
                range: NSRange(s.startIndex..., in: s),
                withTemplate: "<UUID>"
            )
        }

        // /Users/... home paths (sim)
        if let regex = homeRegex {
            s = regex.stringByReplacingMatches(
                in: s,
                range: NSRange(s.startIndex..., in: s),
                withTemplate: "<Home>"
            )
        }

        // Long absolute paths → keep basename only when clearly a file path
        if let regex = pathRegex {
            let matches = regex.matches(in: s, range: NSRange(s.startIndex..., in: s))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: s) else { continue }
                let path = String(s[range])
                let name = (path as NSString).lastPathComponent
                let ext = (name as NSString).pathExtension
                let replacement: String
                if ext.isEmpty {
                    replacement = "<path>"
                } else {
                    replacement = "<file>.\(ext.lowercased())"
                }
                s.replaceSubrange(range, with: replacement)
            }
        }

        // Cap runaway messages (e.g. huge ffmpeg dumps)
        if s.count > 4_000 {
            s = String(s.prefix(4_000)) + "…[truncated]"
        }
        return s
    }
}

private extension ProcessInfo {
    var thermalStateDescription: String? {
        switch thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return nil
        }
    }
}
