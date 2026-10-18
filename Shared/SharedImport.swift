import Foundation

/// Shared container + handoff between the Share Extension and the main app.
///
/// Flow:
/// 1. Share Extension copies shared media into the App Group `inbox/`.
/// 2. Extension writes `pending-import.json` and opens `minamise://import`.
/// 3. Main app reads the pending file, stages it into Documents, clears pending.
enum SharedImport {

    /// Must match entitlements on both targets.
    static let appGroupID = "group.com.adamnewbold.minamise"

    /// Custom URL scheme registered on the main app.
    static let urlScheme = "minamise"

    /// Host for import handoff URLs.
    static let importHost = "import"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static var inboxURL: URL? {
        guard let container = containerURL else { return nil }
        let inbox = container.appendingPathComponent("inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    static var pendingManifestURL: URL? {
        containerURL?.appendingPathComponent("pending-import.json")
    }

    /// Open-URL used by the extension to bring the main app forward.
    static var importURL: URL {
        URL(string: "\(urlScheme)://\(importHost)")!
    }

    // MARK: - Pending manifest

    struct PendingItem: Codable, Equatable {
        /// File name inside the App Group inbox (not a full path).
        var fileName: String
        /// Original display name if known.
        var displayName: String?
        var createdAt: Date
    }

    /// Write a pending import record after copying into the inbox.
    static func writePending(fileName: String, displayName: String?) throws {
        guard let url = pendingManifestURL else {
            throw SharedImportError.noAppGroup
        }
        let item = PendingItem(
            fileName: fileName,
            displayName: displayName,
            createdAt: Date()
        )
        let data = try JSONEncoder().encode(item)
        try data.write(to: url, options: .atomic)
    }

    /// Read and clear the pending import, returning the inbox file URL if present.
    static func consumePending() -> (url: URL, displayName: String?)? {
        guard let manifestURL = pendingManifestURL,
              let inbox = inboxURL,
              let data = try? Data(contentsOf: manifestURL),
              let item = try? JSONDecoder().decode(PendingItem.self, from: data)
        else { return nil }

        let fileURL = inbox.appendingPathComponent(item.fileName)
        try? FileManager.default.removeItem(at: manifestURL)

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        return (fileURL, item.displayName)
    }

    /// Copy an external file into the shared inbox. Returns the inbox file name.
    /// Copies off the caller's executor: shared videos can be large.
    static func copyIntoInbox(from source: URL, preferredName: String?) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            try copyIntoInboxSynchronously(from: source, preferredName: preferredName)
        }.value
    }

    private static func copyIntoInboxSynchronously(from source: URL, preferredName: String?) throws -> String {
        guard let inbox = inboxURL else { throw SharedImportError.noAppGroup }

        let ext: String
        if !source.pathExtension.isEmpty {
            ext = source.pathExtension
        } else if let preferredName, preferredName.contains(".") {
            ext = (preferredName as NSString).pathExtension
        } else {
            ext = "bin"
        }

        let base = UUID().uuidString
        let fileName = "\(base).\(ext)"
        let dest = inbox.appendingPathComponent(fileName)

        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }

        // Shared files from the system are often security-scoped / temporary.
        let didStart = source.startAccessingSecurityScopedResource()
        defer {
            if didStart { source.stopAccessingSecurityScopedResource() }
        }

        try FileManager.default.copyItem(at: source, to: dest)
        return fileName
    }

    /// Remove stale inbox files older than `maxAge` (default 24h).
    static func cleanupInbox(maxAge: TimeInterval = 86_400) {
        guard let inbox = inboxURL,
              let entries = try? FileManager.default.contentsOfDirectory(
                at: inbox,
                includingPropertiesForKeys: [.creationDateKey]
              )
        else { return }

        let cutoff = Date().addingTimeInterval(-maxAge)
        for url in entries {
            if let date = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate,
               date < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

enum SharedImportError: Error {
    case noAppGroup
}
