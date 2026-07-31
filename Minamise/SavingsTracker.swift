import Foundation

/// Persistent savings tracker — counts total bytes saved and files processed
/// across all sessions via `@AppStorage` / UserDefaults.
struct SavingsTracker {
    private enum Keys {
        static let totalSavedBytes = "minamise.totalSavedBytes"
        static let totalFiles = "minamise.totalFiles"
        static let totalInputBytes = "minamise.totalInputBytes"
    }

    static var totalSavedBytes: Int64 {
        UserDefaults.standard.object(forKey: Keys.totalSavedBytes) as? Int64 ?? 0
    }

    static var totalFiles: Int {
        UserDefaults.standard.object(forKey: Keys.totalFiles) as? Int ?? 0
    }

    static var totalInputBytes: Int64 {
        UserDefaults.standard.object(forKey: Keys.totalInputBytes) as? Int64 ?? 0
    }

    /// Record a completed encode.
    static func record(inputBytes: Int64, outputBytes: Int64) {
        let saved = max(0, inputBytes - outputBytes)
        let defaults = UserDefaults.standard
        let currentSaved = totalSavedBytes
        let currentFiles = totalFiles
        let currentInput = totalInputBytes
        defaults.set(currentSaved + saved, forKey: Keys.totalSavedBytes)
        defaults.set(currentFiles + 1, forKey: Keys.totalFiles)
        defaults.set(currentInput + inputBytes, forKey: Keys.totalInputBytes)
    }

    /// Reset all counters (for testing or user reset).
    static func reset() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Keys.totalSavedBytes)
        defaults.removeObject(forKey: Keys.totalFiles)
        defaults.removeObject(forKey: Keys.totalInputBytes)
    }

    /// Human-readable summary for the dashboard.
    static var savedDisplay: String {
        ByteCountFormatter.string(fromByteCount: totalSavedBytes, countStyle: .file)
    }

    static var averageSavingDisplay: String {
        guard totalFiles > 0 else { return "—" }
        let avg = totalSavedBytes / Int64(totalFiles)
        return ByteCountFormatter.string(fromByteCount: avg, countStyle: .file)
    }
}
