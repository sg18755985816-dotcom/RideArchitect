import Foundation
import SwiftUI

// MARK: - Power Zones (Coggan 7-Zone Model)

enum PowerZone: Int, CaseIterable, Identifiable {
    case z1 = 1
    case z2 = 2
    case z3 = 3
    case z4 = 4
    case z5 = 5
    case z6 = 6
    case z7 = 7

    var id: Int { rawValue }

    var shortName: String { "Z\(rawValue)" }

    var title: String {
        switch self {
        case .z1: return "积极恢复"
        case .z2: return "有氧耐力"
        case .z3: return "节奏骑行"
        case .z4: return "乳酸阈值"
        case .z5: return "最大摄氧"
        case .z6: return "无氧耐力"
        case .z7: return "神经冲刺"
        }
    }

    var color: Color {
        switch self {
        case .z1: return Color(red: 0.56, green: 0.64, blue: 0.72)
        case .z2: return Color(red: 0.18, green: 0.68, blue: 0.98)
        case .z3: return Color(red: 0.16, green: 0.82, blue: 0.56)
        case .z4: return Color(red: 0.98, green: 0.76, blue: 0.18)
        case .z5: return Color(red: 0.99, green: 0.48, blue: 0.22)
        case .z6: return Color(red: 0.95, green: 0.25, blue: 0.34)
        case .z7: return Color(red: 0.78, green: 0.24, blue: 0.96)
        }
    }

    static func zone(for watts: Int, ftp: Int) -> PowerZone {
        let safeFTP = max(50, ftp)
        let ratio = Double(watts) / Double(safeFTP)
        switch ratio {
        case ..<0.55: return .z1
        case 0.55..<0.75: return .z2
        case 0.75..<0.90: return .z3
        case 0.90..<1.05: return .z4
        case 1.05..<1.20: return .z5
        case 1.20..<1.50: return .z6
        default: return .z7
        }
    }
}

// MARK: - Trainer Control Mode

enum TrainerControlMode: String, Codable, CaseIterable, Identifiable {
    case erg = "ERG 恒功率"
    case sim = "坡度模拟"

    var id: String { rawValue }
}

// MARK: - Live Telemetry Snapshot

struct CyclingTelemetry: Equatable {
    var instantaneousPower: Int = 0
    var threeSecondPower: Int = 0
    var cadence: Double = 0
    var speedKmh: Double = 0
    var heartRate: Int = 0
    var distanceMeters: Double = 0
    var elapsedSeconds: Int = 0
    var caloriesKcal: Double = 0
    var resistanceLevel: Int = 0

    var distanceKm: Double { distanceMeters / 1000.0 }

    var formattedDuration: String {
        let h = elapsedSeconds / 3600
        let m = (elapsedSeconds % 3600) / 60
        let s = elapsedSeconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Discovered BLE Device

enum BLEDeviceRole: String {
    case trainer = "骑行台"
    case heartRate = "心率带"
}

struct DiscoveredBLEDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
    let role: BLEDeviceRole
    let isThinkRiderLikely: Bool
    let advertisedServices: [String]
}

// MARK: - Resistance Penalty / Reward State
// Reward reuses this shape with negative addedWatts/addedGrade.

struct ResistancePenaltyState: Equatable {
    var isActive: Bool = false
    var remainingSeconds: Int = 0
    var totalSeconds: Int = 15
    var addedWatts: Int = 0
    var addedGrade: Double = 0
    var message: String = ""

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(remainingSeconds) / Double(totalSeconds)
    }
}

// MARK: - User Settings

struct UserTrainingSettings: Codable, Equatable {
    var ftpWatts: Int = 200
    var defaultTargetWatts: Int = 135
    var defaultSimGrade: Double = 1.0
    var controlMode: TrainerControlMode = .erg
    var penaltyEnabled: Bool = true
    var penaltyWattsDelta: Int = 30
    var penaltyGradeDelta: Double = 4.0
    var penaltyDurationSeconds: Int = 15
    // Correct-answer streak reward (降阻奖励)
    var rewardEnabled: Bool = true
    var rewardStreakRequired: Int = 3
    var rewardWattsDelta: Int = 20
    var rewardGradeDelta: Double = 2.0
    var rewardDurationSeconds: Int = 30
    // Heart-rate closed-loop ERG control (心率闭环控阻)
    var hrClosedLoopEnabled: Bool = false
    var hrTargetLowBpm: Int = 130
    var hrTargetHighBpm: Int = 140
    var questionsPerSegment: Int = 4
    var preferredClipMinutes: Int = 7
    var keepScreenAwake: Bool = true
    var wheelCircumferenceMM: Int = 2105 // 700x25c default
    var shanganzhiServerURL: String = "http://124.70.89.149:8080"
    var useRemoteQuestionBank: Bool = true

    var z2SuggestedWatts: Int {
        Int(Double(ftpWatts) * 0.68)
    }

    init() {}
}

// Tolerant decoding: settings saved by older app versions lack newer keys;
// decodeIfPresent keeps the user's existing values instead of resetting all
// settings to defaults when a field is added.
extension UserTrainingSettings {
    private enum CodingKeys: String, CodingKey {
        case ftpWatts, defaultTargetWatts, defaultSimGrade, controlMode
        case penaltyEnabled, penaltyWattsDelta, penaltyGradeDelta, penaltyDurationSeconds
        case rewardEnabled, rewardStreakRequired, rewardWattsDelta, rewardGradeDelta, rewardDurationSeconds
        case hrClosedLoopEnabled, hrTargetLowBpm, hrTargetHighBpm
        case questionsPerSegment, preferredClipMinutes, keepScreenAwake, wheelCircumferenceMM
        case shanganzhiServerURL, useRemoteQuestionBank
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = UserTrainingSettings()
        ftpWatts = try container.decodeIfPresent(Int.self, forKey: .ftpWatts) ?? defaults.ftpWatts
        defaultTargetWatts = try container.decodeIfPresent(Int.self, forKey: .defaultTargetWatts) ?? defaults.defaultTargetWatts
        defaultSimGrade = try container.decodeIfPresent(Double.self, forKey: .defaultSimGrade) ?? defaults.defaultSimGrade
        controlMode = try container.decodeIfPresent(TrainerControlMode.self, forKey: .controlMode) ?? defaults.controlMode
        penaltyEnabled = try container.decodeIfPresent(Bool.self, forKey: .penaltyEnabled) ?? defaults.penaltyEnabled
        penaltyWattsDelta = try container.decodeIfPresent(Int.self, forKey: .penaltyWattsDelta) ?? defaults.penaltyWattsDelta
        penaltyGradeDelta = try container.decodeIfPresent(Double.self, forKey: .penaltyGradeDelta) ?? defaults.penaltyGradeDelta
        penaltyDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .penaltyDurationSeconds) ?? defaults.penaltyDurationSeconds
        rewardEnabled = try container.decodeIfPresent(Bool.self, forKey: .rewardEnabled) ?? defaults.rewardEnabled
        rewardStreakRequired = try container.decodeIfPresent(Int.self, forKey: .rewardStreakRequired) ?? defaults.rewardStreakRequired
        rewardWattsDelta = try container.decodeIfPresent(Int.self, forKey: .rewardWattsDelta) ?? defaults.rewardWattsDelta
        rewardGradeDelta = try container.decodeIfPresent(Double.self, forKey: .rewardGradeDelta) ?? defaults.rewardGradeDelta
        rewardDurationSeconds = try container.decodeIfPresent(Int.self, forKey: .rewardDurationSeconds) ?? defaults.rewardDurationSeconds
        hrClosedLoopEnabled = try container.decodeIfPresent(Bool.self, forKey: .hrClosedLoopEnabled) ?? defaults.hrClosedLoopEnabled
        hrTargetLowBpm = try container.decodeIfPresent(Int.self, forKey: .hrTargetLowBpm) ?? defaults.hrTargetLowBpm
        hrTargetHighBpm = try container.decodeIfPresent(Int.self, forKey: .hrTargetHighBpm) ?? defaults.hrTargetHighBpm
        questionsPerSegment = try container.decodeIfPresent(Int.self, forKey: .questionsPerSegment) ?? defaults.questionsPerSegment
        preferredClipMinutes = try container.decodeIfPresent(Int.self, forKey: .preferredClipMinutes) ?? defaults.preferredClipMinutes
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? defaults.keepScreenAwake
        wheelCircumferenceMM = try container.decodeIfPresent(Int.self, forKey: .wheelCircumferenceMM) ?? defaults.wheelCircumferenceMM
        shanganzhiServerURL = try container.decodeIfPresent(String.self, forKey: .shanganzhiServerURL) ?? defaults.shanganzhiServerURL
        useRemoteQuestionBank = try container.decodeIfPresent(Bool.self, forKey: .useRemoteQuestionBank) ?? defaults.useRemoteQuestionBank
    }
}
