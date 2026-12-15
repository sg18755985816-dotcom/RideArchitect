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

final class FITActivityEncoderTests: XCTestCase {

    // Fixed start: 2026-12-15 09:30:00 UTC
    private let start = Date(timeIntervalSince1970: 1_797_327_000)

    private func makeSamples(count: Int) -> [RideSample] {
        (0..<count).map { i in
            RideSample(
                timestamp: start.addingTimeInterval(TimeInterval(i)),
                powerWatts: 150 + i,
                heartRateBpm: 135,
                cadenceRpm: 88,
                speedKmh: 30.0,
                distanceMeters: Double(i) * 8.33
            )
        }
    }

    func testFITTimestampEpoch() {
        // FIT epoch is 1989-12-31 00:00:00 UTC = Unix 631065600.
        XCTAssertEqual(FITActivityEncoder.fitTimestamp(for: Date(timeIntervalSince1970: 631_065_600)), 0)
        XCTAssertEqual(FITActivityEncoder.fitTimestamp(for: start),
                       UInt32(1_797_327_000 - 631_065_600))
    }

    func testEncodeHeaderSignatureAndCRC() throws {
        let data = try XCTUnwrap(FITActivityEncoder.encode(
            samples: makeSamples(count: 60),
            totalCaloriesKcal: 120,
            timeZone: TimeZone(secondsFromGMT: 8 * 3600)!
        ))
        let bytes = [UInt8](data)

        XCTAssertEqual(bytes[0], 14)                 // header size
        XCTAssertEqual(bytes[1], 0x20)               // protocol version 2.0
        XCTAssertEqual(Array(bytes[8..<12]), [0x2E, 0x46, 0x49, 0x54]) // ".FIT"

        let dataSize = Int(bytes[4]) | Int(bytes[5]) << 8
            | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
        XCTAssertEqual(dataSize, bytes.count - 14 - 2)

        // Header CRC covers the first 12 bytes.
        let headerCRC = UInt16(bytes[12]) | UInt16(bytes[13]) << 8
        XCTAssertEqual(headerCRC, FITActivityEncoder.crc16(Data(bytes[0..<12])))

        // File CRC covers header + all records.
        let fileCRC = UInt16(bytes[bytes.count - 2]) | UInt16(bytes[bytes.count - 1]) << 8
        XCTAssertEqual(fileCRC, FITActivityEncoder.crc16(Data(bytes[0..<(bytes.count - 2)])))
    }

    func testEncodeRecordCountMatchesSamples() throws {
        let sampleCount = 90
        let data = try XCTUnwrap(FITActivityEncoder.encode(
            samples: makeSamples(count: sampleCount),
            pauseEvents: [
                RidePauseEvent(timestamp: start.addingTimeInterval(30), isPause: true),
                RidePauseEvent(timestamp: start.addingTimeInterval(45), isPause: false),
            ],
            timeZone: TimeZone(secondsFromGMT: 0)!
        ))

        // Walk the record stream using the definition messages and count
        // data messages per local type (2 = record, 1 = event).
        let bytes = [UInt8](data)
        var definitions: [UInt8: Int] = [:] // local type -> data message size
        var counts: [UInt8: Int] = [:]
        var offset = 14
        let end = bytes.count - 2
        while offset < end {
            let header = bytes[offset]
            offset += 1
            let localType = header & 0x0F
            if header & 0x40 != 0 {
                // Definition: reserved, architecture, global number (2),
                // field count, then 3 bytes per field.
                let fieldCount = Int(bytes[offset + 4])
                var size = 0
                for i in 0..<fieldCount {
                    size += Int(bytes[offset + 5 + i * 3 + 1])
                }
                definitions[localType] = size
                offset += 5 + fieldCount * 3
            } else {
                let size = try XCTUnwrap(definitions[localType])
                counts[localType, default: 0] += 1
                offset += size
            }
        }
        XCTAssertEqual(offset, end)
        XCTAssertEqual(counts[2], sampleCount) // one record per sample
        XCTAssertEqual(counts[1], 4)           // start, pause, resume, stop_all
        XCTAssertEqual(counts[0], 1)           // file_id
        XCTAssertEqual(counts[3], 1)           // lap
        XCTAssertEqual(counts[4], 1)           // session
        XCTAssertEqual(counts[5], 1)           // activity
    }

    func testEncodeEmptySamplesReturnsNil() {
        XCTAssertNil(FITActivityEncoder.encode(samples: []))
    }
}
