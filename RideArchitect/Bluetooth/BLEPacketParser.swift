import Foundation

// MARK: - Bluetooth SIG Standard UUIDs for ThinkRider X2Max & Heart Rate Monitors

enum BLEUUIDs {
    // Fitness Machine Service (FTMS) - primary protocol for ThinkRider X2Max
    static let ftmsService = "1826"
    static let ftmsFeature = "2ACC"
    static let ftmsIndoorBikeData = "2AD2"
    static let ftmsControlPoint = "2AD9"
    static let ftmsStatus = "2ADA"
    static let ftmsSupportedPowerRange = "2AD8"
    static let ftmsSupportedResistanceRange = "2AD6"

    // Cycling Power Service (CPS)
    static let cpsService = "1818"
    static let cpsMeasurement = "2A63"

    // Cycling Speed and Cadence Service (CSCS)
    static let cscsService = "1816"
    static let cscsMeasurement = "2A5B"

    // Heart Rate Service (HRS)
    static let hrsService = "180D"
    static let hrsMeasurement = "2A37"
}

// MARK: - Parsed Packet Models

struct FTMSIndoorBikePacket: Equatable {
    var speedKmh: Double?
    var cadenceRpm: Double?
    var totalDistanceMeters: Double?
    var resistanceLevel: Int?
    var instantaneousPower: Int?
    var heartRate: Int?
    var elapsedTimeSeconds: Int?
}

struct CPSPowerPacket: Equatable {
    var instantaneousPower: Int
    var cumulativeCrankRevolutions: UInt16?
    var lastCrankEventTime: UInt16?
    var cumulativeWheelRevolutions: UInt32?
    var lastWheelEventTime: UInt16?
}

struct CSCPacket: Equatable {
    var cumulativeWheelRevolutions: UInt32?
    var lastWheelEventTime: UInt16?
    var cumulativeCrankRevolutions: UInt16?
    var lastCrankEventTime: UInt16?
}

// MARK: - Pure Swift Binary Parsers (Bluetooth SIG Spec Compliant)

enum BLEPacketParser {

    /// Parses FTMS Indoor Bike Data (Characteristic 0x2AD2) per Bluetooth SIG FTMS 1.0 spec.
    /// Note: Bit 0 ("More Data") is inverted: 0 means Instantaneous Speed IS present.
    static func parseFTMSIndoorBikeData(_ data: Data) -> FTMSIndoorBikePacket? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let flags = readUInt16(bytes, offset: 0)
        var offset = 2
        var packet = FTMSIndoorBikePacket()

        // Bit 0 == 0 => Instantaneous Speed present (uint16, 0.01 km/h)
        if (flags & 0x0001) == 0 {
            guard offset + 2 <= bytes.count else { return packet }
            let rawSpeed = readUInt16(bytes, offset: offset)
            packet.speedKmh = Double(rawSpeed) * 0.01
            offset += 2
        }

        // Bit 1 => Average Speed present (uint16, 0.01 km/h)
        if (flags & 0x0002) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            offset += 2
        }

        // Bit 2 => Instantaneous Cadence present (uint16, 0.5 rpm)
        if (flags & 0x0004) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            let rawCadence = readUInt16(bytes, offset: offset)
            packet.cadenceRpm = Double(rawCadence) * 0.5
            offset += 2
        }

        // Bit 3 => Average Cadence present (uint16, 0.5 rpm)
        if (flags & 0x0008) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            offset += 2
        }

        // Bit 4 => Total Distance present (uint24, 1 meter)
        if (flags & 0x0010) != 0 {
            guard offset + 3 <= bytes.count else { return packet }
            let dist = UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
            packet.totalDistanceMeters = Double(dist)
            offset += 3
        }

        // Bit 5 => Resistance Level present (sint16)
        if (flags & 0x0020) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            packet.resistanceLevel = Int(readInt16(bytes, offset: offset))
            offset += 2
        }

        // Bit 6 => Instantaneous Power present (sint16, 1 W)
        if (flags & 0x0040) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            packet.instantaneousPower = max(0, Int(readInt16(bytes, offset: offset)))
            offset += 2
        }

        // Bit 7 => Average Power present (sint16, 1 W)
        if (flags & 0x0080) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            offset += 2
        }

        // Bit 8 => Expended Energy present (uint16 total + uint16/hr + uint8/min = 5 bytes)
        if (flags & 0x0100) != 0 {
            guard offset + 5 <= bytes.count else { return packet }
            offset += 5
        }

        // Bit 9 => Heart Rate present (uint8, bpm)
        if (flags & 0x0200) != 0 {
            guard offset + 1 <= bytes.count else { return packet }
            packet.heartRate = Int(bytes[offset])
            offset += 1
        }

        // Bit 10 => Metabolic Equivalent present (uint8)
        if (flags & 0x0400) != 0 {
            guard offset + 1 <= bytes.count else { return packet }
            offset += 1
        }

        // Bit 11 => Elapsed Time present (uint16, seconds)
        if (flags & 0x0800) != 0 {
            guard offset + 2 <= bytes.count else { return packet }
            packet.elapsedTimeSeconds = Int(readUInt16(bytes, offset: offset))
            offset += 2
        }

        return packet
    }

    /// Parses Cycling Power Measurement (Characteristic 0x2A63)
    static func parseCyclingPowerMeasurement(_ data: Data) -> CPSPowerPacket? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        let flags = readUInt16(bytes, offset: 0)
        let power = max(0, Int(readInt16(bytes, offset: 2)))
        var offset = 4

        var packet = CPSPowerPacket(instantaneousPower: power)

        // Bit 0: Pedal Power Balance Present (uint8)
        if (flags & 0x0001) != 0 {
            offset += 1
        }
        // Bit 2: Accumulated Torque Present (uint16)
        if (flags & 0x0004) != 0 {
            offset += 2
        }
        // Bit 4: Wheel Revolution Data Present (uint32 revs + uint16 event time)
        if (flags & 0x0010) != 0, offset + 6 <= bytes.count {
            packet.cumulativeWheelRevolutions = readUInt32(bytes, offset: offset)
            packet.lastWheelEventTime = readUInt16(bytes, offset: offset + 4)
            offset += 6
        }
        // Bit 5: Crank Revolution Data Present (uint16 revs + uint16 event time)
        if (flags & 0x0020) != 0, offset + 4 <= bytes.count {
            packet.cumulativeCrankRevolutions = readUInt16(bytes, offset: offset)
            packet.lastCrankEventTime = readUInt16(bytes, offset: offset + 2)
            offset += 4
        }

        return packet
    }

    /// Parses CSC Measurement (Characteristic 0x2A5B)
    static func parseCSCMeasurement(_ data: Data) -> CSCPacket? {
        guard data.count >= 1 else { return nil }
        let bytes = [UInt8](data)
        let flags = bytes[0]
        var offset = 1
        var packet = CSCPacket()

        if (flags & 0x01) != 0, offset + 6 <= bytes.count {
            packet.cumulativeWheelRevolutions = readUInt32(bytes, offset: offset)
            packet.lastWheelEventTime = readUInt16(bytes, offset: offset + 4)
            offset += 6
        }
        if (flags & 0x02) != 0, offset + 4 <= bytes.count {
            packet.cumulativeCrankRevolutions = readUInt16(bytes, offset: offset)
            packet.lastCrankEventTime = readUInt16(bytes, offset: offset + 2)
            offset += 4
        }

        return packet
    }

    /// Parses Heart Rate Measurement (Characteristic 0x2A37)
    static func parseHeartRateMeasurement(_ data: Data) -> Int? {
        guard data.count >= 2 else { return nil }
        let bytes = [UInt8](data)
        let is16Bit = (bytes[0] & 0x01) != 0
        if is16Bit {
            guard bytes.count >= 3 else { return nil }
            return Int(readUInt16(bytes, offset: 1))
        } else {
            return Int(bytes[1])
        }
    }

    // MARK: - FTMS Control Point Command Builders (0x2AD9)

    static func ftmsRequestControlCommand() -> Data {
        Data([0x00])
    }

    static func ftmsStartOrResumeCommand() -> Data {
        Data([0x07])
    }

    /// ERG Target Power command (OpCode 0x05 + sint16 watts)
    static func ftmsSetTargetPowerCommand(watts: Int) -> Data {
        let clamped = Int16(clamping: max(30, min(2000, watts)))
        let low = UInt8(clamped & 0x00FF)
        let high = UInt8((UInt16(bitPattern: clamped) >> 8) & 0x00FF)
        return Data([0x05, low, high])
    }

    /// Indoor Bike Simulation Parameters (OpCode 0x11)
    /// - Parameter gradePercent: Slope in %, e.g. 4.5 for +4.5% climb (X2Max supports up to 18%)
    static func ftmsSetSimulationParametersCommand(
        windSpeedMs: Double = 0.0,
        gradePercent: Double,
        crr: Double = 0.0040,
        cw: Double = 0.51
    ) -> Data {
        let clampedGrade = max(-10.0, min(18.0, gradePercent))
        let windRaw = Int16(clamping: Int((windSpeedMs * 1000.0).rounded()))
        let gradeRaw = Int16(clamping: Int((clampedGrade * 100.0).rounded()))
        let crrRaw = UInt8(clamping: Int((crr * 10000.0).rounded()))
        let cwRaw = UInt8(clamping: Int((cw * 100.0).rounded()))

        var bytes = [UInt8]()
        bytes.append(0x11)
        bytes.append(UInt8(UInt16(bitPattern: windRaw) & 0xFF))
        bytes.append(UInt8((UInt16(bitPattern: windRaw) >> 8) & 0xFF))
        bytes.append(UInt8(UInt16(bitPattern: gradeRaw) & 0xFF))
        bytes.append(UInt8((UInt16(bitPattern: gradeRaw) >> 8) & 0xFF))
        bytes.append(crrRaw)
        bytes.append(cwRaw)
        return Data(bytes)
    }

    // MARK: - Little-Endian Helpers

    private static func readUInt16(_ bytes: [UInt8], offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readInt16(_ bytes: [UInt8], offset: Int) -> Int16 {
        Int16(bitPattern: readUInt16(bytes, offset: offset))
    }

    private static func readUInt32(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
