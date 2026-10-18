import Foundation

/// Estimated time remaining for an encode.
///
/// Uses wall-clock elapsed time divided by completed fraction. Fractions are
/// published at ~1% steps, so the estimate settles quickly and needs no
/// per-engine duration or speed maths.
enum EncodeETA {
    /// Estimated seconds left, or nil before 5% progress / once finished.
    static func remaining(elapsed: TimeInterval, fraction: Double) -> TimeInterval? {
        guard elapsed > 0, fraction >= 0.05, fraction < 1 else { return nil }
        return elapsed * (1 - fraction) / fraction
    }
}
