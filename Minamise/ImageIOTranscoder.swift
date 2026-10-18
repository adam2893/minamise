import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - ImageIO still transcoder

/// Converts still images with optional EXIF/TIFF/GPS preservation.
///
/// Previous path used `UIImage.jpegData` / `pngData`, which **always** dropped
/// metadata even when “Strip Metadata” was off.
enum ImageIOTranscoder {

    /// - Parameters:
    ///   - stripMetadata: When `true`, write pixels (+ orientation) only.
    ///     When `false`, copy source properties (EXIF, GPS, TIFF, etc.) via ImageIO.
    @discardableResult
    static func convert(
        from source: URL,
        to destination: URL,
        type: UTType,
        lossyQuality: Double?,
        stripMetadata: Bool
    ) -> Bool {
        let srcOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceShouldAllowFloat: true,
        ]
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, srcOptions as CFDictionary),
              CGImageSourceGetCount(imageSource) > 0
        else { return false }

        let typeId = type.identifier as CFString
        guard let dest = CGImageDestinationCreateWithURL(
            destination as CFURL, typeId, 1, nil
        ) else { return false }

        var destOpts: [CFString: Any] = [:]
        if let lossyQuality {
            destOpts[kCGImageDestinationLossyCompressionQuality] = lossyQuality
        }

        if stripMetadata {
            // Pixels only — do not copy EXIF/GPS/TIFF bags from the source.
            let decodeOpts: [CFString: Any] = [
                kCGImageSourceShouldCache: true,
                kCGImageSourceShouldAllowFloat: true,
            ]
            guard let cgImage = CGImageSourceCreateImageAtIndex(
                imageSource, 0, decodeOpts as CFDictionary
            ) else { return false }

            var props: [CFString: Any] = destOpts
            // Keep orientation so the image isn't sideways after strip.
            if let srcProps = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any],
               let orientation = srcProps[kCGImagePropertyOrientation] {
                props[kCGImagePropertyOrientation] = orientation
            }
            CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        } else {
            // Copy frame + metadata dictionaries from the source (works RAW→JPEG/HEIC).
            CGImageDestinationAddImageFromSource(
                dest,
                imageSource,
                0,
                destOpts as CFDictionary
            )
        }

        return CGImageDestinationFinalize(dest)
    }
}
