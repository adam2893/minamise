import Foundation

/// Shared container + handoff between the Share Extension and the main app.
///
/// Flow:
/// 1. Share Extension copies one or more shared media files into the App Group inbox.
/// 2. Extension writes pending-import.json (an array) and opens minamise://import.
/// 3. Main app reads all pending files, stages them into Documents, clears pending.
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

    private struct PendingManifest: Codable {
        var items: [PendingItem]
    }

    /// Write all pending items in one atomic manifest write.
    static func writePending(items: [PendingItem]) throws {
        guard !items.isEmpty else { return }
        guard let url = pendingManifestURL else {
            throw SharedImportError.noAppGroup
        }
        var merged = items
        if let existing = try? Data(contentsOf: url),
           let previous = try? pendingItems(from: existing) {
            merged = previous + items
        }
        let data = try pendingData(items: merged)
        try data.write(to: url, options: .atomic)
    }

    /// Pure manifest encoder (unit-testable without an App Group).
    static func pendingData(items: [PendingItem]) throws -> Data {
        try JSONEncoder().encode(PendingManifest(items: items))
    }

    /// Pure manifest decoder with legacy single-item fallback.
    static func pendingItems(from data: Data) throws -> [PendingItem] {
        if let manifest = try? JSONDecoder().decode(PendingManifest.self, from: data) {
            return manifest.items
        }
        if let item = try? JSONDecoder().decode(PendingItem.self, from: data) {
            return [item]
        }
        throw SharedImportError.invalidManifest
    }

    /// Single-item convenience used by older call sites and tests.
    static func writePending(fileName: String, displayName: String?) throws {
        let item = PendingItem(
            fileName: fileName,
            displayName: displayName,
            createdAt: Date()
        )
        try writePending(items: [item])
    }

    /// Read and clear the pending import, returning every inbox file that still exists.
    static func consumePendingItems() -> [(url: URL, displayName: String?)] {
        guard let manifestURL = pendingManifestURL,
              let inbox = inboxURL,
              let data = try? Data(contentsOf: manifestURL)
        else { return [] }

        let items: [PendingItem]
        do {
            items = try pendingItems(from: data)
        } catch {
            try? FileManager.default.removeItem(at: manifestURL)
            return []
        }

        try? FileManager.default.removeItem(at: manifestURL)

        return items.compactMap { item in
            let fileName = (item.fileName as NSString).lastPathComponent
            let fileURL = inbox.appendingPathComponent(fileName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
            return (fileURL, item.displayName)
        }
    }

    /// Backwards-compatible single-item read.
    static func consumePending() -> (url: URL, displayName: String?)? {
        consumePendingItems().first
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

    /// Remove stale inbox files older than maxAge (default 24h).
    static func cleanupInbox(maxAge: TimeInterval = 86_400) {
        guard let inbox = inboxURL,
              let entries = try? FileManager.default.contentsOfDirectory(
                at: inbox,
                includingPropertiesForKeys: [.addedToDirectoryDateKey]
              )
        else { return }

        let cutoff = Date().addingTimeInterval(-maxAge)
        for url in entries {
            // Not creationDate: copies keep the original's, so a just-shared old file
            // would be deleted before the app imports it.
            if let date = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate,
               date < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

enum SharedImportError: Error {
    case noAppGroup
    case invalidManifest
}
