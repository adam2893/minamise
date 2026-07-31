import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import Minamise

final class ImageIOTranscoderTests: XCTestCase {

    /// Build a tiny JPEG with an EXIF make tag via ImageIO.
    private func makeSourceJPEGWithEXIF() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-meta-src-\(UUID().uuidString).jpg")

        let width = 8
        let height = 8
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            throw NSError(domain: "ImageIOTranscoderTests", code: 1)
        }

        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else {
            throw NSError(domain: "ImageIOTranscoderTests", code: 2)
        }

        let exif: [CFString: Any] = [
            kCGImagePropertyExifUserComment: "MinamiseTestComment",
        ]
        let tiff: [CFString: Any] = [
            kCGImagePropertyTIFFMake: "MinamiseTestMake",
        ]
        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.9,
            kCGImagePropertyExifDictionary: exif,
            kCGImagePropertyTIFFDictionary: tiff,
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.5,
                kCGImagePropertyGPSLongitude: -122.3,
            ],
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func readMake(from url: URL) -> String? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        else { return nil }
        return tiff[kCGImagePropertyTIFFMake] as? String
    }

    private func hasGPS(from url: URL) -> Bool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        else { return false }
        return !gps.isEmpty
    }

    func testPreserveMetadataWhenStripOff() throws {
        let source = try makeSourceJPEGWithEXIF()
        defer { try? FileManager.default.removeItem(at: source) }

        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-meta-keep-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: dest) }

        let ok = ImageIOTranscoder.convert(
            from: source,
            to: dest,
            type: .jpeg,
            lossyQuality: 0.85,
            stripMetadata: false
        )
        XCTAssertTrue(ok)
        XCTAssertEqual(readMake(from: dest), "MinamiseTestMake")
        XCTAssertTrue(hasGPS(from: dest))
    }

    func testStripMetadataWhenStripOn() throws {
        let source = try makeSourceJPEGWithEXIF()
        defer { try? FileManager.default.removeItem(at: source) }

        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("minamise-meta-strip-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: dest) }

        let ok = ImageIOTranscoder.convert(
            from: source,
            to: dest,
            type: .jpeg,
            lossyQuality: 0.85,
            stripMetadata: true
        )
        XCTAssertTrue(ok)
        XCTAssertNil(readMake(from: dest))
        XCTAssertFalse(hasGPS(from: dest))
    }
}
