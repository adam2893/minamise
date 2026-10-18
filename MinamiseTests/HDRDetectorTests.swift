import XCTest
import CoreMedia
import CoreVideo
@testable import Minamise

final class HDRDetectorTests: XCTestCase {

    func testPQIsHDR10() {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_TransferFunction:
                kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ,
        ]
        XCTAssertEqual(
            HDRDetector.kind(forCodecType: kCMVideoCodecType_HEVC, extensions: extensions),
            .hdr10
        )
    }

    func testHLGIsHLG() {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_TransferFunction:
                kCVImageBufferTransferFunction_ITU_R_2100_HLG,
        ]
        XCTAssertEqual(
            HDRDetector.kind(forCodecType: kCMVideoCodecType_HEVC, extensions: extensions),
            .hlg
        )
    }

    func testRec709IsNotHDR() {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_TransferFunction:
                kCVImageBufferTransferFunction_ITU_R_709_2,
        ]
        XCTAssertNil(
            HDRDetector.kind(forCodecType: kCMVideoCodecType_HEVC, extensions: extensions)
        )
    }

    func testDolbyVisionCodec() {
        XCTAssertEqual(
            HDRDetector.kind(forCodecType: HDRDetector.fourCC("dvh1"), extensions: [:]),
            .dolbyVision
        )
    }

    func testDolbyVisionAtoms() {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: ["dvcC": Data([0])],
        ]
        XCTAssertEqual(
            HDRDetector.kind(forCodecType: kCMVideoCodecType_HEVC, extensions: extensions),
            .dolbyVision
        )
    }

    func testMasteringDisplayFallback() {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_MasteringDisplayColorVolume: Data([0]),
        ]
        XCTAssertEqual(
            HDRDetector.kind(forCodecType: kCMVideoCodecType_HEVC, extensions: extensions),
            .hdr10
        )
    }
}
