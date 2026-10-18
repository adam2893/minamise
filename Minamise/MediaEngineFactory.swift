import Foundation

/// Chooses the same hardware/software engines as the main app.
enum MediaEngineFactory {
    static func make(for profile: EncodingProfile) -> any MediaEncoderProtocol {
        if let hardware = HardwareEncoder.encoder(for: profile) {
            return hardware
        }
        return FFmpegEngine(codecID: profile.id.rawValue)
    }
}
