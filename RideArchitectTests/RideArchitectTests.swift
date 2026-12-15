import XCTest
@testable import RideArchitect

final class BLEPacketParserTests: XCTestCase {

    func testParseFTMSIndoorBikeData_SpeedCadencePower() {
        // Flags: 0x0044 -> Bit 0 = 0 (Speed present), Bit 2 = 1 (Cadence present), Bit 6 = 1 (Power present)
        let bytes: [UInt8] = [0x44, 0x00, 0xB2, 0x0C, 0xB4, 0x00, 0xD7, 0x00]
        let packet = BLEPacketParser.parseFTMSIndoorBikeData(Data(bytes))

        XCTAssertNotNil(packet)
        XCTAssertEqual(packet?.speedKmh ?? -1, 32.5, accuracy: 0.01)
        XCTAssertEqual(packet?.cadenceRpm ?? -1, 90.0, accuracy: 0.01)
        XCTAssertEqual(packet?.instantaneousPower, 215)
    }

    func testParseHeartRate8BitAnd16Bit() {
        let hr8 = BLEPacketParser.parseHeartRateMeasurement(Data([0x00, 148]))
        XCTAssertEqual(hr8, 148)

        let hr16 = BLEPacketParser.parseHeartRateMeasurement(Data([0x01, 0xA2, 0x00]))
        XCTAssertEqual(hr16, 162)
    }

    func testFTMSSetTargetPowerCommand() {
        let cmd = BLEPacketParser.ftmsSetTargetPowerCommand(watts: 180)
        XCTAssertEqual([UInt8](cmd), [0x05, 0xB4, 0x00])
    }

    func testBalancedVideoSplitting_45Minutes_Target7Min() {
        let segments = VideoSplitterService.buildBalancedSegments(
            totalDuration: 45 * 60,
            targetMinutes: 7,
            defaultCategory: .ch05ArchitectureCore,
            courseTitle: "分布式高并发架构精讲"
        )
        XCTAssertEqual(segments.count, 6)
        for seg in segments {
            XCTAssertGreaterThanOrEqual(seg.duration, 300) // >= 5 min
            XCTAssertLessThanOrEqual(seg.duration, 600)    // <= 10 min
        }
        XCTAssertEqual(segments.first?.startTime ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(segments.last?.endTime ?? -1, 45 * 60, accuracy: 0.01)
    }

    func testRichContentParser_ExtractsImagesAndPlainText() {
        let html = "<p>某系统结构如图所示：<img src=\"/90-图片/arch01.png\"/>请问采用哪种风格？</p>"
        let imgs = RichContentParser.extractImageURLs(from: html, baseURL: "http://124.70.89.149:8080/")
        XCTAssertEqual(imgs, ["http://124.70.89.149:8080/90-图片/arch01.png"])

        let clean = RichContentParser.plainText(from: html)
        XCTAssertEqual(clean, "某系统结构如图所示：请问采用哪种风格？")
    }
}
