import XCTest
@testable import ImproverCore

final class VideoCoreTests: XCTestCase {
    func testOutputSizeScalesAndCaps() {
        XCTAssertEqual(VideoCore.outputSize(width: 640, height: 360, scale: 2)?.width, 1280)
        XCTAssertEqual(VideoCore.outputSize(width: 641, height: 361, scale: 1)?.width, 640)
        XCTAssertNil(VideoCore.outputSize(width: 1920, height: 1080, scale: 4))
        XCTAssertNil(VideoCore.outputSize(width: 640, height: 360, scale: 3))
    }
    func testAutoAIEdge() {
        XCTAssertEqual(VideoCore.autoAIEdge(sourceLongest: 1920, outputLongest: 3840), 1280)
        XCTAssertEqual(VideoCore.autoAIEdge(sourceLongest: 640, outputLongest: 1280), 640)
        XCTAssertEqual(VideoCore.effectiveAIEdge(setting: 320, sourceLongest: 1920, outputLongest: 3840), 320)
    }
    func testTemporalStages() {
        let a = ImageBuffer(width: 4, height: 4, fill: (100, 100, 100, 255))
        let b = ImageBuffer(width: 4, height: 4, fill: (110, 110, 110, 255))
        XCTAssertEqual(VideoCore.frameDifference(a, a), 0, accuracy: 0.001)
        XCTAssertGreaterThan(VideoCore.frameDifference(a, b), 0)
        XCTAssertEqual(VideoCore.temporalDenoise(current: b, previous: a).pixels[0], 108)
        let cut = ImageBuffer(width: 4, height: 4, fill: (255, 255, 255, 255))
        XCTAssertEqual(VideoCore.temporalBlend(current: cut, previous: a).pixels[0], 255)
        XCTAssertLessThan(VideoCore.motionAdaptiveDetail(detailPercent: 85, difference: 0.2), 85)
    }
    func testNearDuplicateAndETA() {
        let a = ImageBuffer(width: 8, height: 8, fill: (100, 100, 100, 255))
        let same = ImageBuffer(width: 8, height: 8, fill: (100, 100, 100, 255))
        let moved = ImageBuffer(width: 8, height: 8, fill: (140, 100, 100, 255))
        XCTAssertTrue(VideoCore.isNearDuplicate(a, same))
        XCTAssertFalse(VideoCore.isNearDuplicate(a, moved))
        XCTAssertNil(VideoCore.etaSeconds(done: 1, total: 100, elapsed: 10))
        XCTAssertEqual(VideoCore.etaSeconds(done: 10, total: 110, elapsed: 20) ?? 0, 200, accuracy: 0.001)
        XCTAssertEqual(VideoCore.formatDuration(45), "45s")
        XCTAssertEqual(VideoCore.formatDuration(185), "3m 05s")
        XCTAssertEqual(VideoCore.formatDuration(3720), "1h 02m")
    }
}
