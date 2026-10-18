import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

enum HDRKind: String, Sendable, Equatable {
    case hdr10
    case hlg
    case dolbyVision

    var displayName: String {
        switch self {
        case .hdr10: return "HDR10"
        case .hlg: return "HLG"
        case .dolbyVision: return "Dolby Vision"
        }
    }
}

enum HDRDetector {
    static func kind(for formats: [CMFormatDescription]) -> HDRKind? {
        formats.lazy.compactMap { kind(for: $0) }.first
    }

    static func kind(for format: CMFormatDescription) -> HDRKind? {
        let extensions = CMFormatDescriptionGetExtensions(format) as? [CFString: Any] ?? [:]
        return kind(
            forCodecType: CMFormatDescriptionGetMediaSubType(format),
            extensions: extensions
        )
    }

    /// Pure detection, exposed for tests.
    static func kind(
        forCodecType codec: FourCharCode,
        extensions: [CFString: Any]
    ) -> HDRKind? {
        if codec == fourCC("dvh1") || codec == fourCC("dvhe") {
            return .dolbyVision
        }

        if let atoms = extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms]
            as? [String: Any],
           atoms["dvcC"] != nil || atoms["dvvC"] != nil {
            return .dolbyVision
        }

        if let transfer = extensions[kCMFormatDescriptionExtension_TransferFunction] as? String {
            if transfer == (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String) {
                return .hdr10
            }
            if transfer == (kCVImageBufferTransferFunction_ITU_R_2100_HLG as String) {
                return .hlg
            }
        }

        if extensions[kCMFormatDescriptionExtension_MasteringDisplayColorVolume] != nil {
            return .hdr10
        }

        return nil
    }

    /// Inspect a local media file's first video track.
    static func kind(forMediaAt url: URL) async -> HDRKind? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let formats = try? await track.load(.formatDescriptions) else {
            return nil
        }
        return kind(for: formats)
    }

    static func fourCC(_ value: String) -> FourCharCode {
        value.utf8.reduce(FourCharCode(0)) { ($0 << 8) + FourCharCode($1) }
    }
}
