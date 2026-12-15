import Foundation

// MARK: - Ride Sample (1 Hz recording)

/// One second of recorded riding data, captured on each session tick.
/// Values are the live telemetry at that moment; after a disconnect the
/// watchdog zeroes them, so a dropout is recorded honestly as zeros.
struct RideSample: Equatable {
    var timestamp: Date
    var powerWatts: Int
    var heartRateBpm: Int      // 0 = no HR data
    var cadenceRpm: Double
    var speedKmh: Double
    var distanceMeters: Double // cumulative session distance
}

/// A timer pause/resume marker, written as a FIT `event` message so
/// Garmin Connect shows the pause instead of a data gap.
struct RidePauseEvent: Equatable {
    var timestamp: Date
    var isPause: Bool // true = timer stopped, false = timer resumed
}

// MARK: - FIT Activity Encoder
//
// Pure-Swift, dependency-free encoder for a minimal FIT activity file
// (Garmin FIT protocol 2.0). Layout:
//
//   [14-byte header][data records][2-byte file CRC]
//
// Header: headerSize(14), protocolVersion(0x20), profileVersion(u16 LE),
// dataSize(u32 LE, records only), ".FIT" signature, header CRC-16 of the
// first 12 bytes. The trailing file CRC-16 covers header + all records.
//
// Records are definition/data message pairs. A definition declares a
// local message type (0-15) mapping to a global message number plus a
// field list of (field number, size, base type); data messages then carry
// raw little-endian values in exactly that order. We use:
//   local 0 = file_id  (global 0)
//   local 1 = event    (global 21)  timer start/pause/resume/stop_all
//   local 2 = record   (global 20)  1 Hz samples
//   local 3 = lap      (global 19)  single lap summary
//   local 4 = session  (global 18)  whole-ride summary
//   local 5 = activity (global 34)  closing summary
//
// Timestamps are FIT date_time: seconds since 1989-12-31 00:00:00 UTC.
// Scaled fields: distance/total_distance x100 (cm), speed/avg_speed
// x1000 (mm/s), total_elapsed_time/total_timer_time x1000 (ms).

enum FITActivityEncoder {

    /// Seconds between the Unix epoch and the FIT epoch (1989-12-31 UTC).
    static let fitEpochOffset: TimeInterval = 631_065_600

    static func fitTimestamp(for date: Date) -> UInt32 {
        let seconds = date.timeIntervalSince1970 - fitEpochOffset
        return UInt32(clamping: Int64(seconds.rounded()))
    }

    /// Encode a ride into FIT activity data. Returns nil with no samples.
    static func encode(samples: [RideSample],
                       pauseEvents: [RidePauseEvent] = [],
                       totalCaloriesKcal: Double = 0,
                       timeZone: TimeZone = .current) -> Data? {
        guard let first = samples.first, let last = samples.last else { return nil }

        let startTime = first.timestamp
        let endTime = last.timestamp
        let elapsedSeconds = max(1.0, endTime.timeIntervalSince(startTime) + 1)
        // Each sample is one 1-second session tick; pauses produce no
        // samples, so the sample count is the timer (moving) time.
        let timerSeconds = Double(samples.count)
        let totalDistance = max(0, last.distanceMeters)

        let avgPower = samples.reduce(0) { $0 + $1.powerWatts } / samples.count
        let maxPower = samples.map(\.powerWatts).max() ?? 0
        let hrSamples = samples.filter { $0.heartRateBpm > 0 }
        let avgHeartRate = hrSamples.isEmpty ? 0
            : hrSamples.reduce(0) { $0 + $1.heartRateBpm } / hrSamples.count
        let maxHeartRate = hrSamples.map(\.heartRateBpm).max() ?? 0
        let avgCadence = samples.reduce(0.0) { $0 + $1.cadenceRpm } / Double(samples.count)
        let maxCadence = samples.map(\.cadenceRpm).max() ?? 0
        let avgSpeedMps = timerSeconds > 0 ? totalDistance / timerSeconds : 0
        let maxSpeedMps = (samples.map(\.speedKmh).max() ?? 0) / 3.6
        let calories = UInt16(clamping: Int(totalCaloriesKcal.rounded()))

        var records = Data()

        // MARK: file_id (global 0)
        // 0 type enum=4 (activity), 1 manufacturer u16=255 (development),
        // 2 product u16=0, 3 serial_number u32z, 4 time_created date_time
        records.append(definition(localType: 0, globalNumber: 0, fields: [
            (0, 1, .enum), (1, 2, .uint16), (2, 2, .uint16),
            (3, 4, .uint32z), (4, 4, .uint32),
        ]))
        records.append(dataMessage(localType: 0) { w in
            w.uint8(4)                              // type: activity
            w.uint16(255)                           // manufacturer: development
            w.uint16(0)                             // product
            w.uint32(0x5249_4445)                   // serial_number ("RIDE")
            w.uint32(fitTimestamp(for: startTime))  // time_created
        })

        // MARK: event (global 21)
        // 253 timestamp, 0 event enum (0=timer), 1 event_type enum
        // (0=start, 1=stop, 4=stop_all)
        records.append(definition(localType: 1, globalNumber: 21, fields: [
            (253, 4, .uint32), (0, 1, .enum), (1, 1, .enum),
        ]))
        func timerEvent(at date: Date, type: UInt8) {
            records.append(dataMessage(localType: 1) { w in
                w.uint32(fitTimestamp(for: date))
                w.uint8(0)    // event: timer
                w.uint8(type) // event_type
            })
        }
        timerEvent(at: startTime, type: 0) // timer start

        // MARK: record (global 20), 1 Hz samples
        // 253 timestamp, 3 heart_rate u8 (0xFF = invalid), 4 cadence u8,
        // 5 distance u32 (cm), 6 speed u16 (mm/s), 7 power u16 (W)
        records.append(definition(localType: 2, globalNumber: 20, fields: [
            (253, 4, .uint32), (3, 1, .uint8), (4, 1, .uint8),
            (5, 4, .uint32), (6, 2, .uint16), (7, 2, .uint16),
        ]))

        // Interleave pause/resume events at their timestamps.
        let sortedPauses = pauseEvents.sorted { $0.timestamp < $1.timestamp }
        var pauseIndex = 0
        for sample in samples {
            while pauseIndex < sortedPauses.count,
                  sortedPauses[pauseIndex].timestamp <= sample.timestamp {
                let pause = sortedPauses[pauseIndex]
                timerEvent(at: pause.timestamp, type: pause.isPause ? 1 : 0)
                pauseIndex += 1
            }
            records.append(dataMessage(localType: 2) { w in
                w.uint32(fitTimestamp(for: sample.timestamp))
                w.uint8(sample.heartRateBpm > 0
                        ? UInt8(clamping: sample.heartRateBpm) : 0xFF)
                w.uint8(UInt8(clamping: Int(sample.cadenceRpm.rounded())))
                w.uint32(UInt32(clamping: Int64((max(0, sample.distanceMeters) * 100).rounded())))
                w.uint16(UInt16(clamping: Int((max(0, sample.speedKmh) / 3.6 * 1000).rounded())))
                w.uint16(UInt16(clamping: sample.powerWatts))
            })
        }
        while pauseIndex < sortedPauses.count {
            let pause = sortedPauses[pauseIndex]
            timerEvent(at: pause.timestamp, type: pause.isPause ? 1 : 0)
            pauseIndex += 1
        }

        // Shared summary values for lap/session (field numbers differ).
        let elapsedMs = UInt32(clamping: Int64((elapsedSeconds * 1000).rounded()))
        let timerMs = UInt32(clamping: Int64((timerSeconds * 1000).rounded()))
        let distanceCm = UInt32(clamping: Int64((totalDistance * 100).rounded()))
        let avgSpeedMmps = UInt16(clamping: Int((avgSpeedMps * 1000).rounded()))
        let maxSpeedMmps = UInt16(clamping: Int((maxSpeedMps * 1000).rounded()))

        // MARK: lap (global 19), single lap
        // 254 message_index u16, 253 timestamp, 0 event enum=9 (lap),
        // 1 event_type enum=1 (stop), 2 start_time, 7 total_elapsed_time,
        // 8 total_timer_time, 9 total_distance, 11 total_calories u16,
        // 13 avg_speed, 14 max_speed, 15 avg_heart_rate, 16 max_heart_rate,
        // 17 avg_cadence, 18 max_cadence, 19 avg_power, 20 max_power,
        // 25 sport enum=2 (cycling), 39 sub_sport enum=6 (indoor_cycling)
        records.append(definition(localType: 3, globalNumber: 19, fields: [
            (254, 2, .uint16), (253, 4, .uint32), (0, 1, .enum), (1, 1, .enum),
            (2, 4, .uint32), (7, 4, .uint32), (8, 4, .uint32), (9, 4, .uint32),
            (11, 2, .uint16), (13, 2, .uint16), (14, 2, .uint16),
            (15, 1, .uint8), (16, 1, .uint8), (17, 1, .uint8), (18, 1, .uint8),
            (19, 2, .uint16), (20, 2, .uint16), (25, 1, .enum), (39, 1, .enum),
        ]))
        records.append(dataMessage(localType: 3) { w in
            w.uint16(0)                             // message_index
            w.uint32(fitTimestamp(for: endTime))    // timestamp
            w.uint8(9)                              // event: lap
            w.uint8(1)                              // event_type: stop
            w.uint32(fitTimestamp(for: startTime))  // start_time
            w.uint32(elapsedMs)
            w.uint32(timerMs)
            w.uint32(distanceCm)
            w.uint16(calories)
            w.uint16(avgSpeedMmps)
            w.uint16(maxSpeedMmps)
            w.uint8(avgHeartRate > 0 ? UInt8(clamping: avgHeartRate) : 0xFF)
            w.uint8(maxHeartRate > 0 ? UInt8(clamping: maxHeartRate) : 0xFF)
            w.uint8(UInt8(clamping: Int(avgCadence.rounded())))
            w.uint8(UInt8(clamping: Int(maxCadence.rounded())))
            w.uint16(UInt16(clamping: avgPower))
            w.uint16(UInt16(clamping: maxPower))
            w.uint8(2)                              // sport: cycling
            w.uint8(6)                              // sub_sport: indoor_cycling
        })

        // MARK: session (global 18)
        // 254 message_index, 253 timestamp, 0 event enum=8 (session),
        // 1 event_type enum=1 (stop), 2 start_time, 5 sport, 6 sub_sport,
        // 7 total_elapsed_time, 8 total_timer_time, 9 total_distance,
        // 11 total_calories, 14 avg_speed, 15 max_speed, 16 avg_heart_rate,
        // 17 max_heart_rate, 18 avg_cadence, 19 max_cadence, 20 avg_power,
        // 21 max_power, 25 first_lap_index u16, 26 num_laps u16
        records.append(definition(localType: 4, globalNumber: 18, fields: [
            (254, 2, .uint16), (253, 4, .uint32), (0, 1, .enum), (1, 1, .enum),
            (2, 4, .uint32), (5, 1, .enum), (6, 1, .enum),
            (7, 4, .uint32), (8, 4, .uint32), (9, 4, .uint32),
            (11, 2, .uint16), (14, 2, .uint16), (15, 2, .uint16),
            (16, 1, .uint8), (17, 1, .uint8), (18, 1, .uint8), (19, 1, .uint8),
            (20, 2, .uint16), (21, 2, .uint16), (25, 2, .uint16), (26, 2, .uint16),
        ]))
        records.append(dataMessage(localType: 4) { w in
            w.uint16(0)                             // message_index
            w.uint32(fitTimestamp(for: endTime))    // timestamp
            w.uint8(8)                              // event: session
            w.uint8(1)                              // event_type: stop
            w.uint32(fitTimestamp(for: startTime))  // start_time
            w.uint8(2)                              // sport: cycling
            w.uint8(6)                              // sub_sport: indoor_cycling
            w.uint32(elapsedMs)
            w.uint32(timerMs)
            w.uint32(distanceCm)
            w.uint16(calories)
            w.uint16(avgSpeedMmps)
            w.uint16(maxSpeedMmps)
            w.uint8(avgHeartRate > 0 ? UInt8(clamping: avgHeartRate) : 0xFF)
            w.uint8(maxHeartRate > 0 ? UInt8(clamping: maxHeartRate) : 0xFF)
            w.uint8(UInt8(clamping: Int(avgCadence.rounded())))
            w.uint8(UInt8(clamping: Int(maxCadence.rounded())))
            w.uint16(UInt16(clamping: avgPower))
            w.uint16(UInt16(clamping: maxPower))
            w.uint16(0)                             // first_lap_index
            w.uint16(1)                             // num_laps
        })

        timerEvent(at: endTime, type: 4) // timer stop_all

        // MARK: activity (global 34)
        // 253 timestamp, 0 total_timer_time, 1 num_sessions u16,
        // 2 type enum=0 (manual), 3 event enum=26 (activity),
        // 4 event_type enum=1 (stop), 5 local_timestamp (FIT epoch + tz)
        records.append(definition(localType: 5, globalNumber: 34, fields: [
            (253, 4, .uint32), (0, 4, .uint32), (1, 2, .uint16),
            (2, 1, .enum), (3, 1, .enum), (4, 1, .enum), (5, 4, .uint32),
        ]))
        let localTimestamp = fitTimestamp(for: endTime)
            &+ UInt32(bitPattern: Int32(timeZone.secondsFromGMT(for: endTime)))
        records.append(dataMessage(localType: 5) { w in
            w.uint32(fitTimestamp(for: endTime))    // timestamp
            w.uint32(timerMs)                       // total_timer_time
            w.uint16(1)                             // num_sessions
            w.uint8(0)                              // type: manual
            w.uint8(26)                             // event: activity
            w.uint8(1)                              // event_type: stop
            w.uint32(localTimestamp)                // local_timestamp
        })

        // MARK: File header + trailing CRC
        var file = Data()
        file.append(14)          // header size
        file.append(0x20)        // protocol version 2.0
        appendUInt16LE(2132, to: &file)                 // profile version 21.32
        appendUInt32LE(UInt32(records.count), to: &file) // data size
        file.append(contentsOf: [0x2E, 0x46, 0x49, 0x54]) // ".FIT"
        appendUInt16LE(crc16(file), to: &file)          // header CRC (first 12 bytes)
        file.append(records)
        appendUInt16LE(crc16(file), to: &file)          // file CRC (header + records)
        return file
    }

    // MARK: - FIT CRC-16 (nibble table, per FIT protocol spec)

    private static let crcTable: [UInt16] = [
        0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
        0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
    ]

    static func crc16(_ data: Data, seed: UInt16 = 0) -> UInt16 {
        var crc = seed
        for byte in data {
            var tmp = crcTable[Int(crc & 0x0F)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ crcTable[Int(byte & 0x0F)]
            tmp = crcTable[Int(crc & 0x0F)]
            crc = (crc >> 4) & 0x0FFF
            crc = crc ^ tmp ^ crcTable[Int((byte >> 4) & 0x0F)]
        }
        return crc
    }

    // MARK: - Record building helpers

    /// FIT base types used here (value = base type byte in definitions).
    private enum BaseType: UInt8 {
        case `enum` = 0x00
        case uint8 = 0x02
        case uint16 = 0x84
        case uint32 = 0x86
        case uint32z = 0x8C
    }

    /// Definition message: header 0x40|localType, reserved 0,
    /// architecture 0 (little-endian), global number u16 LE,
    /// field count, then (field number, size, base type) triples.
    private static func definition(localType: UInt8,
                                   globalNumber: UInt16,
                                   fields: [(number: UInt8, size: UInt8, base: BaseType)]) -> Data {
        var data = Data()
        data.append(0x40 | (localType & 0x0F))
        data.append(0) // reserved
        data.append(0) // architecture: little-endian
        appendUInt16LE(globalNumber, to: &data)
        data.append(UInt8(fields.count))
        for field in fields {
            data.append(field.number)
            data.append(field.size)
            data.append(field.base.rawValue)
        }
        return data
    }

    /// Data message: header byte = local type, then field values in
    /// definition order, little-endian.
    private static func dataMessage(localType: UInt8,
                                    write: (inout Writer) -> Void) -> Data {
        var writer = Writer()
        writer.data.append(localType & 0x0F)
        write(&writer)
        return writer.data
    }

    private struct Writer {
        var data = Data()
        mutating func uint8(_ value: UInt8) { data.append(value) }
        mutating func uint16(_ value: UInt16) { appendUInt16LE(value, to: &data) }
        mutating func uint32(_ value: UInt32) { appendUInt32LE(value, to: &data) }
    }

    private static func appendUInt16LE(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
