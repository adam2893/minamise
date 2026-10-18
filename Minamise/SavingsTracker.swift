import Foundation

/// Persistent savings tracker — counts total bytes saved and files processed
/// across all sessions via `@AppStorage` / UserDefaults.
struct SavingsTracker {
    static let didChange = Notification.Name("MinamiseSavingsDidChange")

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
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Reset all counters (for testing or user reset).
    static func reset() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Keys.totalSavedBytes)
        defaults.removeObject(forKey: Keys.totalFiles)
        defaults.removeObject(forKey: Keys.totalInputBytes)
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Share of all processed input that was saved, clamped to 0...1.
    static func savedFraction(savedBytes: Int64, inputBytes: Int64) -> Double {
        guard inputBytes > 0 else { return 0 }
        return min(1, max(0, Double(savedBytes) / Double(inputBytes)))
    }

    /// Human-readable summary for the dashboard.
    static var savedDisplay: String {
        // ByteCountFormatter renders 0 as "Zero KB" in English; show a plain zero.
        guard totalSavedBytes > 0 else { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: totalSavedBytes, countStyle: .file)
    }
}
