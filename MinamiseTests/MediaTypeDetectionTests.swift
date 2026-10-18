import XCTest
@testable import Minamise

final class MediaTypeDetectionTests: XCTestCase {

    func testVideoExtensions() {
        for ext in ["mov", "mp4", "m4v", "avi", "mkv", "3gp", "webm", "MOV", "MP4"] {
            let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
            XCTAssertEqual(
                MinamiseViewModel.detectMediaType(url),
                .video,
                "Expected video for .\(ext)"
            )
        }
    }

    func testAudioExtensions() {
        for ext in ["mp3", "wav", "aac", "m4a", "flac", "ogg", "opus", "wma"] {
            let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
            XCTAssertEqual(
                MinamiseViewModel.detectMediaType(url),
                .audio,
                "Expected audio for .\(ext)"
            )
        }
    }

    func testImageExtensions() {
        for ext in ["jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "gif", "tiff", "tif"] {
            let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
            XCTAssertEqual(
                MinamiseViewModel.detectMediaType(url),
                .image,
                "Expected image for .\(ext)"
            )
        }
    }

    func testRawImageExtensions() {
        // Apple ProRAW + common camera RAW — must surface JPEG/PNG/HEIC convert profiles.
        for ext in ["dng", "raw", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"] {
            let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
            XCTAssertEqual(
                MinamiseViewModel.detectMediaType(url),
                .image,
                "Expected image for RAW .\(ext)"
            )
        }
    }

    func testUnknownExtensionReturnsNil() {
        let url = URL(fileURLWithPath: "/tmp/sample.bin")
        XCTAssertNil(MinamiseViewModel.detectMediaType(url))
    }

    func testNoExtensionReturnsNil() {
        let url = URL(fileURLWithPath: "/tmp/sample")
        XCTAssertNil(MinamiseViewModel.detectMediaType(url))
    }

    func testRAWExtensions() {
        for ext in ["dng", "raw", "cr2", "nef", "arw", "rw2", "pef"] {
            XCTAssertTrue(
                MediaImporter.MediaTypeDetector.isRAW(URL(fileURLWithPath: "/tmp/sample.\(ext)")),
                "Expected RAW for .\(ext)"
            )
        }
        XCTAssertFalse(
            MediaImporter.MediaTypeDetector.isRAW(URL(fileURLWithPath: "/tmp/sample.heic"))
        )
    }

    func testStripOnlyImageOutputExtension() {
        XCTAssertEqual(
            MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: URL(fileURLWithPath: "/tmp/a.jpg")),
            "jpg"
        )
        XCTAssertEqual(
            MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: URL(fileURLWithPath: "/tmp/a.png")),
            "png"
        )
        XCTAssertEqual(
            MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: URL(fileURLWithPath: "/tmp/a.heic")),
            "heic"
        )
        for ext in ["dng", "tiff", "gif", "bmp", "webp"] {
            XCTAssertEqual(
                MediaImporter.MediaTypeDetector.stripOnlyImageExtension(for: URL(fileURLWithPath: "/tmp/a.\(ext)")),
                "heic",
                "Expected HEIC conversion for .\(ext)"
            )
        }
    }
}
