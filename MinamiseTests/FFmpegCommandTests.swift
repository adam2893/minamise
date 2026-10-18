import XCTest
@testable import Minamise

final class FFmpegCommandTests: XCTestCase {

    private let source = URL(fileURLWithPath: "/tmp/input.mov")
    private let dest = URL(fileURLWithPath: "/tmp/output.mp4")

    func testAV1CommandUsesLibaomAndFaststart() {
        var profile = EncodingProfile.preset(for: .nextGenWeb)
        profile.qualityCRF = 32
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: dest)

        XCTAssertTrue(cmd.contains("libaom-av1"))
        XCTAssertTrue(cmd.contains("-crf"))
        XCTAssertTrue(cmd.contains("32"))
        XCTAssertTrue(cmd.contains("+faststart"))
        XCTAssertEqual(cmd.last, dest.path)
        XCTAssertTrue(cmd.contains(source.path))
    }

    func testExtractAudioMapsFirstAudioStreamToMP3() {
        let profile = EncodingProfile.preset(for: .extractAudio)
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: dest)

        XCTAssertTrue(cmd.contains("libmp3lame"))
        XCTAssertTrue(cmd.contains("-vn"))
        XCTAssertTrue(cmd.contains("0:a:0"))
        XCTAssertEqual(cmd.last, dest.path)
    }

    func testMP3CommandUsesVBRQuality() {
        var profile = EncodingProfile.preset(for: .convertToMP3)
        profile.qualityCRF = 4
        let out = URL(fileURLWithPath: "/tmp/out.mp3")
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: out)

        XCTAssertTrue(cmd.contains("libmp3lame"))
        XCTAssertTrue(cmd.contains("-q:a"))
        XCTAssertTrue(cmd.contains("4"))
    }

    func testOGGCommandUsesOpusBitrate() {
        var profile = EncodingProfile.preset(for: .convertToOGG)
        profile.qualityCRF = 0  // Best → highest bitrate
        let out = URL(fileURLWithPath: "/tmp/out.ogg")
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: out)

        XCTAssertTrue(cmd.contains("libopus"))
        XCTAssertTrue(cmd.contains("-b:a"))
        // CRF 0 → 24 + (10-0)*23 = 254k
        XCTAssertTrue(cmd.contains("254k"), "Expected 254k for CRF 0, got \(cmd)")
    }

    func testFLACCommandUsesCompressionLevel() {
        var profile = EncodingProfile.preset(for: .convertToFLAC)
        profile.qualityCRF = 12
        let out = URL(fileURLWithPath: "/tmp/out.flac")
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: out)

        XCTAssertTrue(cmd.contains("flac"))
        XCTAssertTrue(cmd.contains("-compression_level"))
        XCTAssertTrue(cmd.contains("12"))
    }

    func testStripMetadataInjectsMapFlagsBeforeDestination() {
        var profile = EncodingProfile.preset(for: .nextGenWeb)
        profile.stripMetadata = true
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: dest)

        guard let metaIdx = cmd.firstIndex(of: "-map_metadata"),
              let chaptersIdx = cmd.firstIndex(of: "-map_chapters"),
              let destIdx = cmd.lastIndex(of: dest.path) else {
            return XCTFail("Missing strip-metadata flags or destination: \(cmd)")
        }
        XCTAssertEqual(cmd[metaIdx + 1], "-1")
        XCTAssertEqual(cmd[chaptersIdx + 1], "-1")
        XCTAssertLessThan(metaIdx, destIdx)
        XCTAssertLessThan(chaptersIdx, destIdx)
    }

    func testNoStripMetadataOmitsMapFlags() {
        var profile = EncodingProfile.preset(for: .convertToMP3)
        profile.stripMetadata = false
        let out = URL(fileURLWithPath: "/tmp/out.mp3")
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: out)

        XCTAssertFalse(cmd.contains("-map_metadata"))
        XCTAssertFalse(cmd.contains("-map_chapters"))
    }

    func testStripMetadataOnlyUsesStreamCopy() {
        let profile = EncodingProfile.preset(for: .stripMetadataOnly)
        let cmd = FFmpegEngine.command(for: profile, source: source, destination: dest)
        XCTAssertTrue(cmd.contains("-c"))
        XCTAssertTrue(cmd.contains("copy"))
        XCTAssertTrue(cmd.contains("-map_metadata"))
        XCTAssertTrue(cmd.contains("-map_chapters"))
        XCTAssertTrue(cmd.contains("+faststart")) // mp4 dest
        XCTAssertEqual(cmd.last, dest.path)
    }

    func testHardwareProfilesReturnEmptyCommand() {
        let hevc = EncodingProfile.preset(for: .highEfficiency)
        let h264 = EncodingProfile.preset(for: .maxCompatibility)
        XCTAssertTrue(FFmpegEngine.command(for: hevc, source: source, destination: dest).isEmpty)
        XCTAssertTrue(FFmpegEngine.command(for: h264, source: source, destination: dest).isEmpty)
    }

    func testImageProfilesReturnEmptyCommand() {
        for kind in [EncodingProfile.Kind.convertToPNG, .convertToJPEG, .convertToHEIC] {
            let profile = EncodingProfile.preset(for: kind)
            XCTAssertTrue(
                FFmpegEngine.command(for: profile, source: source, destination: dest).isEmpty,
                "Image profile \(kind) should not build an ffmpeg command"
            )
        }
    }

    func testAV1TargetSizeComputesBitrateFromDuration() {
        var profile = EncodingProfile.preset(for: .nextGenWeb)
        profile.targetFileSizeBytes = 10_000_000
        profile.sourceDurationSeconds = 60

        let commands = FFmpegEngine.commands(for: profile, source: source, destination: dest)
        XCTAssertEqual(commands.count, 2)

        let pass2 = commands[1]
        guard let bitrateIndex = pass2.firstIndex(of: "-b:v") else {
            return XCTFail("Missing -b:v in pass 2: \(pass2)")
        }
        XCTAssertEqual(pass2[bitrateIndex + 1], "1200000")
        XCTAssertTrue(pass2.contains("-cpu-used"))
        XCTAssertTrue(pass2.contains("-pass"))
        XCTAssertEqual(pass2.last, dest.path)
    }

    func testAV1TargetSizeWithoutDurationFallsBackToCRF() {
        var profile = EncodingProfile.preset(for: .nextGenWeb)
        profile.targetFileSizeBytes = 10_000_000
        profile.sourceDurationSeconds = nil

        let commands = FFmpegEngine.commands(for: profile, source: source, destination: dest)
        XCTAssertEqual(commands.count, 2)

        let pass2 = commands[1]
        guard let bitrateIndex = pass2.firstIndex(of: "-b:v") else {
            return XCTFail("Missing -b:v in pass 2: \(pass2)")
        }
        XCTAssertEqual(pass2[bitrateIndex + 1], "0")
        XCTAssertTrue(pass2.contains("-crf"))
    }

    func testStripOnlyNeverAddsScaleFilter() {
        var profile = EncodingProfile.preset(for: .stripMetadataOnly)
        profile.maxResolution = 720

        for command in FFmpegEngine.commands(for: profile, source: source, destination: dest) {
            XCTAssertFalse(command.contains("-vf"), "Stream copy must not filter: \(command)")
        }
    }

    func testScaleFilterCapsLongestSide() {
        var profile = EncodingProfile.preset(for: .nextGenWeb)
        profile.maxResolution = 720

        let command = FFmpegEngine.command(for: profile, source: source, destination: dest)
        guard let filterIndex = command.firstIndex(of: "-vf") else {
            return XCTFail("Missing -vf: \(command)")
        }
        let filter = command[filterIndex + 1]
        XCTAssertTrue(filter.contains("min(iw,720)"))
        XCTAssertTrue(filter.contains("min(ih,720)"))
        XCTAssertFalse(filter.contains("scale=-2:720"))
    }
}
