import Foundation
import CoreBluetooth
import Combine
import UIKit

@MainActor
final class TrainerBLEManager: NSObject, ObservableObject {

    // MARK: - Published State

    @Published var bluetoothState: CBManagerState = .unknown
    @Published var isScanning: Bool = false
    @Published var discoveredTrainers: [DiscoveredBLEDevice] = []
    @Published var discoveredHRMonitors: [DiscoveredBLEDevice] = []

    @Published var connectedTrainerName: String? = nil
    @Published var isTrainerConnected: Bool = false
    @Published var isFTMSControlReady: Bool = false

    @Published var connectedHRName: String? = nil
    @Published var isHRConnected: Bool = false

    @Published var isSimulationMode: Bool = false
    @Published var telemetry: CyclingTelemetry = CyclingTelemetry()
    @Published var isSessionRunning: Bool = false
    /// 1 Hz samples recorded while the session runs, for FIT export.
    @Published private(set) var rideSamples: [RideSample] = []
    @Published private(set) var ridePauseEvents: [RidePauseEvent] = []

    var hasExportableRide: Bool { !rideSamples.isEmpty }

    @Published var controlMode: TrainerControlMode = .erg
    @Published var baseTargetWatts: Int = 135
    @Published var baseSimGrade: Double = 1.0
    @Published var penaltyState: ResistancePenaltyState = ResistancePenaltyState()
    @Published var rewardState: ResistancePenaltyState = ResistancePenaltyState()
    @Published var correctStreak: Int = 0
    @Published var lastHRClosedLoopAdjustment: String? = nil
    @Published var lastStatusBanner: String? = nil

    @Published var settings: UserTrainingSettings {
        didSet {
            saveSettings()
            applyIdleTimerPreference()
            // Evaluate promptly when the loop is switched on instead of
            // waiting for the next 10-second tick.
            if settings.hrClosedLoopEnabled && !oldValue.hrClosedLoopEnabled {
                evaluateHRClosedLoop()
            }
        }
    }

    // Effective live resistance targets (base + penalty/reward offset).
    // Penalty and reward never stack: triggering one clears the other
    // (later trigger wins), so at most one offset is ever non-zero.
    var effectiveTargetWatts: Int {
        let offset = (penaltyState.isActive ? penaltyState.addedWatts : 0)
            + (rewardState.isActive ? rewardState.addedWatts : 0)
        return min(2000, max(40, baseTargetWatts + offset))
    }

    var effectiveSimGrade: Double {
        let offset = (penaltyState.isActive ? penaltyState.addedGrade : 0.0)
            + (rewardState.isActive ? rewardState.addedGrade : 0.0)
        return min(18.0, max(-10.0, baseSimGrade + offset))
    }

    /// One-line HR closed-loop status for the HUD.
    var hrClosedLoopStatusText: String? {
        guard settings.hrClosedLoopEnabled else { return nil }
        let low = min(settings.hrTargetLowBpm, settings.hrTargetHighBpm)
        let high = max(settings.hrTargetLowBpm, settings.hrTargetHighBpm)
        let base = "心率闭环 \(low)-\(high) · 目标 \(baseTargetWatts)W"
        if penaltyState.isActive || rewardState.isActive {
            return base + " · 惩罚/奖励期间暂停"
        }
        if controlMode != .erg {
            return base + " · 仅 ERG 模式生效"
        }
        if telemetry.heartRate <= 0 || !Self.isFresh(lastHeartRateUpdateAt, within: 5.0) {
            return base + " · 等待心率数据"
        }
        if let lastHRClosedLoopAdjustment {
            return base + " · " + lastHRClosedLoopAdjustment
        }
        return base
    }

    var currentPowerZone: PowerZone {
        PowerZone.zone(for: telemetry.threeSecondPower > 0 ? telemetry.threeSecondPower : telemetry.instantaneousPower,
                       ftp: settings.ftpWatts)
    }

    // MARK: - CoreBluetooth Internals

    private var centralManager: CBCentralManager!
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var trainerPeripheral: CBPeripheral?
    private var hrPeripheral: CBPeripheral?

    private var ftmsControlPointChar: CBCharacteristic?
    // FTMS field freshness: fallback sources (CPS/CSC) may take over a field
    // only when FTMS has not updated it within the stale window.
    private var lastFTMSPowerAt: Date?
    private var lastFTMSCadenceAt: Date?
    private var lastFTMSSpeedAt: Date?
    private var hasReceivedFTMSDistance: Bool = false

    private var hasReceivedFTMSPower: Bool { Self.isFresh(lastFTMSPowerAt) }
    private var hasReceivedFTMSCadence: Bool { Self.isFresh(lastFTMSCadenceAt) }
    private var hasReceivedFTMSSpeed: Bool { Self.isFresh(lastFTMSSpeedAt) }

    private static func isFresh(_ date: Date?, within seconds: TimeInterval = 3.0) -> Bool {
        guard let date else { return false }
        return Date().timeIntervalSince(date) <= seconds
    }

    // FTMS control point command queue: one command in flight at a time.
    // `ftmsCommandGeneration` invalidates the timeout of a command whose
    // response already arrived (and vice versa), so a late indication can
    // never clear the awaiting state of the next command.
    private var ftmsCommandQueue: [Data] = []
    private var awaitingFTMSOpcode: UInt8?
    private var ftmsCommandGeneration: Int = 0

    // Cadence & wheel delta tracking for CPS / CSC fallback.
    // Each protocol keeps its own delta state: trainers often broadcast
    // CPS and CSC simultaneously, and sharing state corrupts both.
    private enum DeltaSource { case cps, csc }
    private var cpsLastCrankRevs: UInt16?
    private var cpsLastCrankTime: UInt16?
    private var cpsLastWheelRevs: UInt32?
    private var cpsLastWheelTime: UInt16?
    private var cscLastCrankRevs: UInt16?
    private var cscLastCrankTime: UInt16?
    private var cscLastWheelRevs: UInt32?
    private var cscLastWheelTime: UInt16?

    // Telemetry field freshness for the stale-data watchdog
    private var lastPowerUpdateAt: Date?
    private var lastCadenceUpdateAt: Date?
    private var lastSpeedUpdateAt: Date?
    private var lastHeartRateUpdateAt: Date?
    private var telemetryWatchdogTimer: Timer?

    // FTMS total distance is cumulative since trainer power-on; keep a
    // baseline and accumulate deltas so the session distance starts at 0
    // and resetSession() actually resets it. Raw value is uint24 meters.
    private var lastFTMSDistanceRawMeters: Double?
    private var ftmsDistanceSessionMeters: Double = 0
    private var distanceOffsetMeters: Double = 0

    // 3-second rolling power buffer
    private var recentPowerSamples: [Int] = []
    private var sessionTimer: Timer?
    private var penaltyTimer: Timer?
    private var rewardTimer: Timer?
    private var hrClosedLoopTimer: Timer?
    private var simulationTimer: Timer?
    private var simulationTickCount: Int = 0

    private let settingsKey = "ride_architect_training_settings_v1"

    // MARK: - Init

    override init() {
        if let savedData = UserDefaults.standard.data(forKey: "ride_architect_training_settings_v1"),
           let decoded = try? JSONDecoder().decode(UserTrainingSettings.self, from: savedData) {
            self.settings = decoded
        } else {
            self.settings = UserTrainingSettings()
        }
        super.init()
        self.baseTargetWatts = settings.defaultTargetWatts
        self.baseSimGrade = settings.defaultSimGrade
        self.controlMode = settings.controlMode
        self.centralManager = CBCentralManager(delegate: self, queue: .main)
        startTelemetryWatchdog()
        startHRClosedLoopTimer()
    }

    // MARK: - Persistence & Screen Wake

    private func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    func applyIdleTimerPreference() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake && (isTrainerConnected || isSimulationMode || isSessionRunning)
    }

    // MARK: - Scanning & Connection

    func startScanning() {
        guard centralManager.state == .poweredOn else {
            lastStatusBanner = "请先在系统设置中打开蓝牙权限"
            return
        }
        discoveredTrainers.removeAll()
        discoveredHRMonitors.removeAll()
        isScanning = true

        let serviceUUIDs = [
            CBUUID(string: BLEUUIDs.ftmsService),
            CBUUID(string: BLEUUIDs.cpsService),
            CBUUID(string: BLEUUIDs.cscsService),
            CBUUID(string: BLEUUIDs.hrsService)
        ]
        centralManager.scanForPeripherals(
            withServices: serviceUUIDs,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        centralManager.stopScan()
        isScanning = false
    }

    func connectTrainer(deviceId: UUID) {
        guard let peripheral = peripheralsById[deviceId] else { return }
        if isSimulationMode {
            stopSimulationMode()
        }
        stopScanning()
        if let current = trainerPeripheral, current.identifier != deviceId {
            centralManager.cancelPeripheralConnection(current)
        }
        trainerPeripheral = peripheral
        peripheral.delegate = self
        lastStatusBanner = "正在连接 \(peripheral.name ?? "智骑 X2Max")..."
        centralManager.connect(peripheral, options: nil)
    }

    func disconnectTrainer() {
        if let peripheral = trainerPeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        resetTrainerState()
    }

    func connectHeartRateMonitor(deviceId: UUID) {
        guard let peripheral = peripheralsById[deviceId] else { return }
        if let current = hrPeripheral, current.identifier != deviceId {
            centralManager.cancelPeripheralConnection(current)
        }
        hrPeripheral = peripheral
        peripheral.delegate = self
        lastStatusBanner = "正在连接心率带 \(peripheral.name ?? "")..."
        centralManager.connect(peripheral, options: nil)
    }

    func disconnectHeartRateMonitor() {
        if let peripheral = hrPeripheral {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        hrPeripheral = nil
        connectedHRName = nil
        isHRConnected = false
        telemetry.heartRate = 0
        lastHeartRateUpdateAt = nil
    }

    private func resetTrainerState() {
        trainerPeripheral = nil
        ftmsControlPointChar = nil
        connectedTrainerName = nil
        isTrainerConnected = false
        isFTMSControlReady = false
        lastFTMSPowerAt = nil
        lastFTMSCadenceAt = nil
        lastFTMSSpeedAt = nil
        hasReceivedFTMSDistance = false
        ftmsCommandQueue.removeAll()
        awaitingFTMSOpcode = nil
        ftmsCommandGeneration += 1 // invalidate any pending command timeout
        cpsLastCrankRevs = nil
        cpsLastCrankTime = nil
        cpsLastWheelRevs = nil
        cpsLastWheelTime = nil
        cscLastCrankRevs = nil
        cscLastCrankTime = nil
        cscLastWheelRevs = nil
        cscLastWheelTime = nil
        lastFTMSDistanceRawMeters = nil
        ftmsDistanceSessionMeters = 0
        distanceOffsetMeters = 0
        // Zero live telemetry so the HUD never shows frozen "live" data and
        // the session tick cannot keep accumulating distance/calories.
        // Accumulated distance/elapsed/calories are kept for the summary.
        telemetry.instantaneousPower = 0
        telemetry.threeSecondPower = 0
        telemetry.cadence = 0
        telemetry.speedKmh = 0
        telemetry.resistanceLevel = 0
        recentPowerSamples.removeAll()
        lastPowerUpdateAt = nil
        lastCadenceUpdateAt = nil
        lastSpeedUpdateAt = nil
        if !isHRConnected {
            telemetry.heartRate = 0
            lastHeartRateUpdateAt = nil
        }
        // Mark the workout interrupted instead of silently continuing it.
        pauseSession()
        applyIdleTimerPreference()
    }

    // MARK: - Telemetry Stale-Data Watchdog

    private func startTelemetryWatchdog() {
        telemetryWatchdogTimer?.invalidate()
        telemetryWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.zeroStaleTelemetryFields()
            }
        }
    }

    /// Zero any telemetry field that has not been updated for ~3 seconds.
    /// Covers CPS/CSC cadence freezing when the rider stops pedaling
    /// (delta-based cadence produces no new value once cranks stop) and
    /// silent BLE dropouts that never deliver a disconnect event.
    private func zeroStaleTelemetryFields() {
        guard !isSimulationMode else { return }
        if isTrainerConnected {
            if !Self.isFresh(lastPowerUpdateAt) {
                telemetry.instantaneousPower = 0
                telemetry.threeSecondPower = 0
                recentPowerSamples.removeAll()
            }
            if !Self.isFresh(lastCadenceUpdateAt) {
                telemetry.cadence = 0
            }
            if !Self.isFresh(lastSpeedUpdateAt) {
                telemetry.speedKmh = 0
            }
        }
        if isTrainerConnected || isHRConnected {
            if !Self.isFresh(lastHeartRateUpdateAt) {
                telemetry.heartRate = 0
            }
        }
    }

    // MARK: - Workout Session Controls

    func startOrResumeSession() {
        guard !isSessionRunning else { return }
        isSessionRunning = true
        // Resuming after a pause: mark it so the FIT export shows the gap
        // as a timer pause instead of missing data.
        if !rideSamples.isEmpty {
            ridePauseEvents.append(RidePauseEvent(timestamp: Date(), isPause: false))
        }
        applyIdleTimerPreference()
        sessionTimer?.invalidate()
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.onSessionTick()
            }
        }
    }

    func pauseSession() {
        if isSessionRunning, !rideSamples.isEmpty {
            ridePauseEvents.append(RidePauseEvent(timestamp: Date(), isPause: true))
        }
        isSessionRunning = false
        sessionTimer?.invalidate()
        sessionTimer = nil
        applyIdleTimerPreference()
    }

    func resetSession() {
        pauseSession()
        clearResistancePenalty(restoreTarget: false)
        clearResistanceReward(restoreTarget: true)
        correctStreak = 0
        lastHRClosedLoopAdjustment = nil
        telemetry = CyclingTelemetry()
        rideSamples.removeAll()
        ridePauseEvents.removeAll()
        recentPowerSamples.removeAll()
        // Re-baseline FTMS distance: keep the last raw cumulative value so
        // the next packet's delta counts from here, not from power-on.
        ftmsDistanceSessionMeters = 0
        distanceOffsetMeters = 0
    }

    private func onSessionTick() {
        guard isSessionRunning else { return }
        telemetry.elapsedSeconds += 1

        // Energy expenditure approximation: 1W mechanical ≈ 3.6 kJ/h ≈ 0.00086 kcal/s * (1/0.24 human efficiency) ≈ 0.001 kcal/s per Watt
        let power = Double(telemetry.instantaneousPower)
        if power > 0 {
            telemetry.caloriesKcal += power / 1000.0
        }

        // Accumulate distance from speed if trainer doesn't stream total distance directly
        if !hasReceivedFTMSDistance && telemetry.speedKmh > 0 {
            telemetry.distanceMeters += (telemetry.speedKmh / 3.6)
        }

        // Record one FIT sample per session tick (paused = no tick = no
        // sample; disconnect zeroes telemetry, recorded as honest zeros).
        rideSamples.append(RideSample(
            timestamp: Date(),
            powerWatts: telemetry.instantaneousPower,
            heartRateBpm: telemetry.heartRate,
            cadenceRpm: telemetry.cadence,
            speedKmh: telemetry.speedKmh,
            distanceMeters: telemetry.distanceMeters
        ))
    }

    /// Generate a FIT activity file for the recorded ride in the temp
    /// directory, ready for the iOS share sheet (Garmin Connect import).
    /// Returns nil when nothing has been recorded yet.
    func makeFITExportFile() -> URL? {
        guard let first = rideSamples.first,
              let data = FITActivityEncoder.encode(
                samples: rideSamples,
                pauseEvents: ridePauseEvents,
                totalCaloriesKcal: telemetry.caloriesKcal
              ) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let fileName = "RideArchitect-\(formatter.string(from: first.timestamp)).fit"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            lastStatusBanner = "FIT 文件生成失败：\(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - ERG / SIM Resistance Control (FTMS 0x2AD9)

    func setControlMode(_ mode: TrainerControlMode) {
        controlMode = mode
        settings.controlMode = mode
        applyCurrentResistanceToTrainer()
    }

    func adjustTargetWatts(by delta: Int) {
        baseTargetWatts = max(50, min(600, baseTargetWatts + delta))
        settings.defaultTargetWatts = baseTargetWatts
        if controlMode != .erg {
            controlMode = .erg
            settings.controlMode = .erg
        }
        applyCurrentResistanceToTrainer()
    }

    func setTargetWatts(_ watts: Int) {
        baseTargetWatts = max(50, min(600, watts))
        settings.defaultTargetWatts = baseTargetWatts
        controlMode = .erg
        settings.controlMode = .erg
        applyCurrentResistanceToTrainer()
    }

    func applyZ2Preset() {
        setTargetWatts(settings.z2SuggestedWatts)
        lastStatusBanner = "已切换至 Z2 燃脂功率：\(settings.z2SuggestedWatts)W"
    }

    func adjustSimGrade(by delta: Double) {
        let updated = ((baseSimGrade + delta) * 10.0).rounded() / 10.0
        baseSimGrade = max(-5.0, min(18.0, updated))
        settings.defaultSimGrade = baseSimGrade
        if controlMode != .sim {
            controlMode = .sim
            settings.controlMode = .sim
        }
        applyCurrentResistanceToTrainer()
    }

    func applyCurrentResistanceToTrainer() {
        guard isTrainerConnected, isFTMSControlReady else { return }
        switch controlMode {
        case .erg:
            let cmd = BLEPacketParser.ftmsSetTargetPowerCommand(watts: effectiveTargetWatts)
            enqueueFTMSCommand(cmd)
        case .sim:
            let cmd = BLEPacketParser.ftmsSetSimulationParametersCommand(gradePercent: effectiveSimGrade)
            enqueueFTMSCommand(cmd)
        }
    }

    private func enqueueFTMSCommand(_ command: Data) {
        guard isTrainerConnected, ftmsControlPointChar != nil else { return }
        ftmsCommandQueue.append(command)
        processNextFTMSCommand()
    }

    private func processNextFTMSCommand() {
        guard awaitingFTMSOpcode == nil,
              !ftmsCommandQueue.isEmpty,
              let peripheral = trainerPeripheral,
              let char = ftmsControlPointChar,
              let opcode = ftmsCommandQueue.first?.first else { return }

        let nextCmd = ftmsCommandQueue.removeFirst()
        awaitingFTMSOpcode = opcode
        ftmsCommandGeneration += 1
        let generation = ftmsCommandGeneration
        peripheral.writeValue(nextCmd, for: char, type: .withResponse)

        // Safety fallback in case trainer firmware doesn't send the
        // indication promptly. The generation check ensures this timeout
        // only fires for the command it was scheduled for; a response that
        // arrives late (after the timeout) is ignored by opcode matching
        // in handleFTMSControlPointResponse instead of clearing the
        // awaiting state of the next command.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self,
                  self.ftmsCommandGeneration == generation,
                  self.awaitingFTMSOpcode == opcode else { return }
            self.awaitingFTMSOpcode = nil
            if opcode == 0x00 || opcode == 0x07 {
                // Handshake commands must be positively confirmed; without
                // a success response we cannot claim control is ready.
                self.isFTMSControlReady = false
                self.ftmsCommandQueue.removeAll()
                self.lastStatusBanner = "骑行台控阻握手超时，控阻未就绪（可能被其他 App 占用）"
            } else {
                self.processNextFTMSCommand()
            }
        }
    }

    /// Handle a Control Point response indication: [0x80, requestOpcode, resultCode].
    /// resultCode 0x01 = success; anything else is a rejection.
    private func handleFTMSControlPointResponse(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count >= 3, bytes[0] == 0x80 else { return }
        let opcode = bytes[1]
        let resultCode = bytes[2]

        // Ignore late/duplicate responses that do not match the command
        // currently in flight (e.g. arriving after its timeout fired).
        guard awaitingFTMSOpcode == opcode else { return }
        awaitingFTMSOpcode = nil
        ftmsCommandGeneration += 1 // invalidate the pending timeout

        guard resultCode == 0x01 else {
            switch opcode {
            case 0x00:
                isFTMSControlReady = false
                ftmsCommandQueue.removeAll()
                lastStatusBanner = "骑行台拒绝控阻请求（可能被其他 App 占用），请断开其他连接后重试"
            case 0x07:
                isFTMSControlReady = false
                ftmsCommandQueue.removeAll()
                lastStatusBanner = "骑行台启动失败，控阻未就绪"
            default:
                lastStatusBanner = "控阻指令被骑行台拒绝（opcode 0x\(String(opcode, radix: 16, uppercase: true))，结果码 0x\(String(resultCode, radix: 16, uppercase: true))）"
                processNextFTMSCommand()
            }
            return
        }

        switch opcode {
        case 0x00:
            // Request Control confirmed: only now is control ready.
            isFTMSControlReady = true
            enqueueFTMSCommand(BLEPacketParser.ftmsStartOrResumeCommand())
        case 0x07:
            // Started/resumed: push the current resistance target.
            applyCurrentResistanceToTrainer()
            processNextFTMSCommand()
        default:
            processNextFTMSCommand()
        }
    }

    /// A Control Point write itself failed (no indication will follow).
    private func handleFTMSWriteFailure(error: Error) {
        guard let opcode = awaitingFTMSOpcode else { return }
        awaitingFTMSOpcode = nil
        ftmsCommandGeneration += 1
        if opcode == 0x00 || opcode == 0x07 {
            isFTMSControlReady = false
            ftmsCommandQueue.removeAll()
            lastStatusBanner = "控阻握手写入失败：\(error.localizedDescription)"
        } else {
            lastStatusBanner = "控阻指令写入失败：\(error.localizedDescription)"
            processNextFTMSCommand()
        }
    }

    // MARK: - Quiz Wrong-Answer Resistance Penalty Linkage

    func triggerWrongAnswerPenalty() {
        correctStreak = 0
        guard settings.penaltyEnabled else { return }
        // Penalty and reward never stack: the later trigger wins, so a
        // wrong answer cancels any active reward before adding resistance.
        clearResistanceReward(restoreTarget: false)

        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.warning)

        penaltyTimer?.invalidate()

        let duration = settings.penaltyDurationSeconds
        if controlMode == .erg {
            penaltyState = ResistancePenaltyState(
                isActive: true,
                remainingSeconds: duration,
                totalSeconds: duration,
                addedWatts: settings.penaltyWattsDelta,
                addedGrade: 0,
                message: "答错加阻惩罚！+\(settings.penaltyWattsDelta)W（目标 \(baseTargetWatts + settings.penaltyWattsDelta)W）"
            )
        } else {
            penaltyState = ResistancePenaltyState(
                isActive: true,
                remainingSeconds: duration,
                totalSeconds: duration,
                addedWatts: 0,
                addedGrade: settings.penaltyGradeDelta,
                message: String(format: "答错爬坡惩罚！坡度 +%.1f%%", settings.penaltyGradeDelta)
            )
        }

        applyCurrentResistanceToTrainer()

        penaltyTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.penaltyState.remainingSeconds > 1 {
                    self.penaltyState.remainingSeconds -= 1
                } else {
                    self.clearResistancePenalty(restoreTarget: true)
                }
            }
        }
    }

    func handleCorrectAnswerReward() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)

        if penaltyState.isActive {
            clearResistancePenalty(restoreTarget: false)
            lastStatusBanner = "答对啦！阻力已恢复平稳输出"
            applyCurrentResistanceToTrainer()
        }

        guard settings.rewardEnabled else {
            correctStreak = 0
            return
        }
        correctStreak += 1
        if correctStreak >= max(1, settings.rewardStreakRequired) {
            // Streak resets on trigger so the next reward must be earned
            // with a fresh run of correct answers.
            correctStreak = 0
            triggerStreakReward()
        }
    }

    /// Consecutive-correct reward: temporarily lowers resistance.
    /// Mirrors the penalty state machine with a negative offset; triggering
    /// it clears any active penalty first (later trigger wins, no stacking).
    private func triggerStreakReward() {
        clearResistancePenalty(restoreTarget: false)
        rewardTimer?.invalidate()

        let duration = settings.rewardDurationSeconds
        if controlMode == .erg {
            rewardState = ResistancePenaltyState(
                isActive: true,
                remainingSeconds: duration,
                totalSeconds: duration,
                addedWatts: -settings.rewardWattsDelta,
                addedGrade: 0,
                message: "连对奖励！降阻 -\(settings.rewardWattsDelta)W（目标 \(effectiveTargetWattsForReward())W）"
            )
        } else {
            rewardState = ResistancePenaltyState(
                isActive: true,
                remainingSeconds: duration,
                totalSeconds: duration,
                addedWatts: 0,
                addedGrade: -settings.rewardGradeDelta,
                message: String(format: "连对奖励！坡度 -%.1f%%，轻松踩", settings.rewardGradeDelta)
            )
        }
        lastStatusBanner = rewardState.message
        applyCurrentResistanceToTrainer()

        rewardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.rewardState.remainingSeconds > 1 {
                    self.rewardState.remainingSeconds -= 1
                } else {
                    self.clearResistanceReward(restoreTarget: true)
                }
            }
        }
    }

    private func effectiveTargetWattsForReward() -> Int {
        min(2000, max(40, baseTargetWatts - settings.rewardWattsDelta))
    }

    func clearResistanceReward(restoreTarget: Bool) {
        rewardTimer?.invalidate()
        rewardTimer = nil
        let wasActive = rewardState.isActive
        rewardState = ResistancePenaltyState()
        if wasActive && restoreTarget {
            applyCurrentResistanceToTrainer()
        }
    }

    // MARK: - Heart-Rate Closed-Loop ERG Control

    private func startHRClosedLoopTimer() {
        hrClosedLoopTimer?.invalidate()
        // HR responds slowly to power changes; evaluating every ~10 s
        // avoids oscillation from chasing second-by-second noise.
        hrClosedLoopTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateHRClosedLoop()
            }
        }
    }

    /// Nudge the ERG base target so heart rate stays inside the configured
    /// band. Step is proportional to the deviation (1 W per bpm) capped at
    /// 10 W per evaluation; base target is clamped to 50...400 W.
    /// Paused while a penalty/reward offset is active (it resumes from the
    /// adjusted base afterwards) and when HR data is stale/disconnected.
    private func evaluateHRClosedLoop() {
        guard settings.hrClosedLoopEnabled,
              controlMode == .erg,
              !penaltyState.isActive,
              !rewardState.isActive,
              isSimulationMode || (isTrainerConnected && isFTMSControlReady),
              telemetry.heartRate > 0,
              Self.isFresh(lastHeartRateUpdateAt, within: 5.0) else { return }

        let low = min(settings.hrTargetLowBpm, settings.hrTargetHighBpm)
        let high = max(settings.hrTargetLowBpm, settings.hrTargetHighBpm)
        guard low < high else { return }
        let hr = telemetry.heartRate

        let delta: Int
        if hr < low {
            delta = min(10, low - hr)
        } else if hr > high {
            delta = -min(10, hr - high)
        } else {
            return // Inside the band: hold steady.
        }

        let oldTarget = baseTargetWatts
        let newTarget = max(50, min(400, oldTarget + delta))
        guard newTarget != oldTarget else { return }
        baseTargetWatts = newTarget
        settings.defaultTargetWatts = newTarget
        lastHRClosedLoopAdjustment = "目标 \(oldTarget)→\(newTarget)W（心率 \(hr)）"
        applyCurrentResistanceToTrainer()
    }

    func clearResistancePenalty(restoreTarget: Bool) {
        penaltyTimer?.invalidate()
        penaltyTimer = nil
        let wasActive = penaltyState.isActive
        penaltyState = ResistancePenaltyState()
        if wasActive && restoreTarget {
            applyCurrentResistanceToTrainer()
        }
    }

    // MARK: - Built-in ThinkRider X2Max Demo / Simulator Mode

    func toggleSimulationMode() {
        if isSimulationMode {
            stopSimulationMode()
        } else {
            startSimulationMode()
        }
    }

    func startSimulationMode() {
        if isTrainerConnected {
            disconnectTrainer()
        }
        isSimulationMode = true
        connectedTrainerName = "ThinkRider X2Max (模拟)"
        connectedHRName = "模拟心率带"
        isHRConnected = true
        isFTMSControlReady = true
        simulationTickCount = 0
        startOrResumeSession()
        lastStatusBanner = "已开启模拟骑行台，可无硬件体验全部控阻与刷题联动"

        simulationTimer?.invalidate()
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.generateSimulatedTelemetry()
            }
        }
        generateSimulatedTelemetry()
    }

    func stopSimulationMode() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        isSimulationMode = false
        connectedTrainerName = nil
        if hrPeripheral == nil {
            connectedHRName = nil
            isHRConnected = false
        }
        isFTMSControlReady = false
        applyIdleTimerPreference()
    }

    private func generateSimulatedTelemetry() {
        simulationTickCount += 1
        let targetW: Double
        if controlMode == .erg {
            targetW = Double(effectiveTargetWatts)
        } else {
            targetW = max(80.0, 125.0 + effectiveSimGrade * 16.0)
        }

        let wave = sin(Double(simulationTickCount) * 0.4) * 5.0
        let jitter = Double.random(in: -4.0...4.0)
        let power = max(0, Int((targetW + wave + jitter).rounded()))

        // Cadence naturally dips slightly during climb/penalty spikes
        let baseCadence = penaltyState.isActive ? 78.0 : (rewardState.isActive ? 90.0 : 86.0)
        let cadence = max(55.0, min(110.0, baseCadence + Double.random(in: -2.5...2.5)))

        // Approximate flat indoor speed from power
        let speedKmh = max(12.0, min(52.0, pow(Double(power) / 0.24, 1.0 / 3.0) * 3.45))

        // Heart rate gently tracks power intensity
        let targetHR = 112.0 + (Double(power) / Double(max(100, settings.ftpWatts))) * 46.0
        let currentHR = telemetry.heartRate > 0 ? Double(telemetry.heartRate) : targetHR
        let smoothedHR = currentHR + (targetHR - currentHR) * 0.15 + Double.random(in: -1.0...1.0)

        recordPowerSample(power)
        telemetry.cadence = (cadence * 10).rounded() / 10
        telemetry.speedKmh = (speedKmh * 10).rounded() / 10
        telemetry.heartRate = max(65, min(195, Int(smoothedHR.rounded())))
        // Simulated HR tracks power, so the closed loop is demonstrable
        // without hardware; stamp freshness like a real HR strap would.
        lastHeartRateUpdateAt = Date()
    }

    /// FTMS total distance is cumulative since trainer power-on (uint24
    /// meters). Accumulate deltas from a baseline so the session distance
    /// starts at 0, survives reconnects, and resetSession() works.
    private func updateDistanceFromFTMS(rawTotalMeters dist: Double) {
        if let lastRaw = lastFTMSDistanceRawMeters {
            // Handle uint24 wraparound (16,777,216 m).
            var delta = dist >= lastRaw ? dist - lastRaw : dist + 16_777_216.0 - lastRaw
            if delta > 1000 {
                // Implausible jump between packets (e.g. trainer rebooted
                // and its cumulative counter restarted): re-baseline
                // instead of crediting kilometers that were not ridden.
                delta = 0
            }
            ftmsDistanceSessionMeters += delta
        } else {
            // First packet after connect/reset: preserve any distance
            // already accumulated (e.g. via speed) as the offset.
            distanceOffsetMeters = telemetry.distanceMeters
            ftmsDistanceSessionMeters = 0
        }
        lastFTMSDistanceRawMeters = dist
        telemetry.distanceMeters = distanceOffsetMeters + ftmsDistanceSessionMeters
    }

    private func recordPowerSample(_ watts: Int) {
        lastPowerUpdateAt = Date()
        telemetry.instantaneousPower = watts
        recentPowerSamples.append(watts)
        if recentPowerSamples.count > 3 {
            recentPowerSamples.removeFirst(recentPowerSamples.count - 3)
        }
        let sum = recentPowerSamples.reduce(0, +)
        telemetry.threeSecondPower = recentPowerSamples.isEmpty ? watts : sum / recentPowerSamples.count
    }

    private func updateCadenceFromCrank(revs: UInt16, eventTime: UInt16, source: DeltaSource) {
        let prevRevs = (source == .cps) ? cpsLastCrankRevs : cscLastCrankRevs
        let prevTime = (source == .cps) ? cpsLastCrankTime : cscLastCrankTime
        if let prevRevs, let prevTime {
            let deltaRevs = revs &- prevRevs
            let deltaTime = eventTime &- prevTime
            if deltaTime > 0 && deltaRevs > 0 && deltaRevs < 20 {
                let rpm = (Double(deltaRevs) * 1024.0 * 60.0) / Double(deltaTime)
                if rpm > 10 && rpm < 180 {
                    telemetry.cadence = (rpm * 10).rounded() / 10
                    lastCadenceUpdateAt = Date()
                }
            }
            // deltaRevs == 0 (rider stopped): intentionally do not refresh
            // lastCadenceUpdateAt, so the watchdog zeroes cadence.
        }
        if source == .cps {
            cpsLastCrankRevs = revs
            cpsLastCrankTime = eventTime
        } else {
            cscLastCrankRevs = revs
            cscLastCrankTime = eventTime
        }
    }

    private func updateSpeedFromWheel(revs: UInt32, eventTime: UInt16, source: DeltaSource) {
        let prevRevs = (source == .cps) ? cpsLastWheelRevs : cscLastWheelRevs
        let prevTime = (source == .cps) ? cpsLastWheelTime : cscLastWheelTime
        if let prevRevs, let prevTime {
            let deltaRevs = revs &- prevRevs
            let deltaTime = eventTime &- prevTime
            if deltaTime > 0 && deltaRevs > 0 && deltaRevs < 50 {
                let distMeters = Double(deltaRevs) * (Double(settings.wheelCircumferenceMM) / 1000.0)
                let seconds = Double(deltaTime) / 1024.0
                let kmh = (distMeters / seconds) * 3.6
                if kmh >= 0 && kmh < 100 {
                    telemetry.speedKmh = (kmh * 10).rounded() / 10
                    lastSpeedUpdateAt = Date()
                }
            }
        }
        if source == .cps {
            cpsLastWheelRevs = revs
            cpsLastWheelTime = eventTime
        } else {
            cscLastWheelRevs = revs
            cscLastWheelTime = eventTime
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension TrainerBLEManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            self.bluetoothState = state
            if state != .poweredOn {
                self.isScanning = false
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "未知蓝牙设备"
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map { $0.uuidString.uppercased() }
        let rssiValue = RSSI.intValue

        Task { @MainActor in
            self.peripheralsById[peripheral.identifier] = peripheral

            let isHR = serviceUUIDs.contains(BLEUUIDs.hrsService) &&
                       !serviceUUIDs.contains(BLEUUIDs.ftmsService) &&
                       !serviceUUIDs.contains(BLEUUIDs.cpsService)

            let lower = name.lowercased()
            let isThinkRider = lower.contains("thinkrider") || lower.contains("x2") || lower.contains("think")

            let role: BLEDeviceRole = isHR ? .heartRate : .trainer
            let item = DiscoveredBLEDevice(
                id: peripheral.identifier,
                name: name,
                rssi: rssiValue,
                role: role,
                isThinkRiderLikely: isThinkRider,
                advertisedServices: serviceUUIDs
            )

            if role == .heartRate {
                if let idx = self.discoveredHRMonitors.firstIndex(where: { $0.id == item.id }) {
                    self.discoveredHRMonitors[idx] = item
                } else {
                    self.discoveredHRMonitors.append(item)
                }
                self.discoveredHRMonitors.sort { $0.rssi > $1.rssi }
            } else {
                if let idx = self.discoveredTrainers.firstIndex(where: { $0.id == item.id }) {
                    self.discoveredTrainers[idx] = item
                } else {
                    self.discoveredTrainers.append(item)
                }
                // Prioritize ThinkRider X2Max at top, then by signal strength
                self.discoveredTrainers.sort { lhs, rhs in
                    if lhs.isThinkRiderLikely != rhs.isThinkRiderLikely {
                        return lhs.isThinkRiderLikely
                    }
                    return lhs.rssi > rhs.rssi
                }
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        let name = peripheral.name ?? "BLE 设备"
        Task { @MainActor in
            if self.trainerPeripheral?.identifier == id {
                self.isTrainerConnected = true
                self.connectedTrainerName = name
                self.lastStatusBanner = "已连接骑行台：\(name)"
                self.startOrResumeSession()
                peripheral.discoverServices([
                    CBUUID(string: BLEUUIDs.ftmsService),
                    CBUUID(string: BLEUUIDs.cpsService),
                    CBUUID(string: BLEUUIDs.cscsService)
                ])
            } else if self.hrPeripheral?.identifier == id {
                self.isHRConnected = true
                self.connectedHRName = name
                self.lastStatusBanner = "已连接心率带：\(name)"
                peripheral.discoverServices([CBUUID(string: BLEUUIDs.hrsService)])
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let errText = error?.localizedDescription ?? "连接失败"
        Task { @MainActor in
            self.lastStatusBanner = "蓝牙连接失败：\(errText)"
            if self.trainerPeripheral?.identifier == peripheral.identifier {
                self.resetTrainerState()
            } else if self.hrPeripheral?.identifier == peripheral.identifier {
                self.hrPeripheral = nil
                self.isHRConnected = false
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        Task { @MainActor in
            if self.trainerPeripheral?.identifier == id {
                self.resetTrainerState()
                self.lastStatusBanner = "骑行台连接已断开，训练已暂停"
            } else if self.hrPeripheral?.identifier == id {
                self.hrPeripheral = nil
                self.connectedHRName = nil
                self.isHRConnected = false
                self.telemetry.heartRate = 0
                self.lastHeartRateUpdateAt = nil
                self.lastStatusBanner = "心率带连接已断开"
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension TrainerBLEManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for service in services {
            switch service.uuid.uuidString.uppercased() {
            case BLEUUIDs.ftmsService:
                peripheral.discoverCharacteristics([
                    CBUUID(string: BLEUUIDs.ftmsIndoorBikeData),
                    CBUUID(string: BLEUUIDs.ftmsControlPoint),
                    CBUUID(string: BLEUUIDs.ftmsStatus),
                    CBUUID(string: BLEUUIDs.ftmsFeature)
                ], for: service)
            case BLEUUIDs.cpsService:
                peripheral.discoverCharacteristics([CBUUID(string: BLEUUIDs.cpsMeasurement)], for: service)
            case BLEUUIDs.cscsService:
                peripheral.discoverCharacteristics([CBUUID(string: BLEUUIDs.cscsMeasurement)], for: service)
            case BLEUUIDs.hrsService:
                peripheral.discoverCharacteristics([CBUUID(string: BLEUUIDs.hrsMeasurement)], for: service)
            default:
                break
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let characteristics = service.characteristics else { return }
        for char in characteristics {
            let uuid = char.uuid.uuidString.uppercased()
            switch uuid {
            case BLEUUIDs.ftmsIndoorBikeData,
                 BLEUUIDs.ftmsStatus,
                 BLEUUIDs.cpsMeasurement,
                 BLEUUIDs.cscsMeasurement,
                 BLEUUIDs.hrsMeasurement:
                peripheral.setNotifyValue(true, for: char)
            case BLEUUIDs.ftmsControlPoint:
                peripheral.setNotifyValue(true, for: char)
                Task { @MainActor in
                    self.ftmsControlPointChar = char
                }
            default:
                break
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil else { return }
        let uuid = characteristic.uuid.uuidString.uppercased()
        if uuid == BLEUUIDs.ftmsControlPoint && characteristic.isNotifying {
            let peripheralId = peripheral.identifier
            Task { @MainActor in
                guard self.trainerPeripheral?.identifier == peripheralId else { return }
                // FTMS handshake: Request Control first. isFTMSControlReady,
                // Start/Resume and applying the target happen only after the
                // trainer confirms with a success response indication.
                guard !self.isFTMSControlReady, self.awaitingFTMSOpcode != 0x00 else { return }
                self.enqueueFTMSCommand(BLEPacketParser.ftmsRequestControlCommand())
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let uuid = characteristic.uuid.uuidString.uppercased()
        let peripheralId = peripheral.identifier

        Task { @MainActor in
            // Ignore late packets from a peripheral that is no longer the
            // connected trainer / HR monitor (e.g. after disconnect or
            // switching devices).
            let isTrainerPacket = uuid != BLEUUIDs.hrsMeasurement
            if isTrainerPacket {
                guard self.trainerPeripheral?.identifier == peripheralId else { return }
            } else {
                guard self.hrPeripheral?.identifier == peripheralId
                        || self.trainerPeripheral?.identifier == peripheralId else { return }
            }

            switch uuid {
            case BLEUUIDs.ftmsIndoorBikeData:
                if let pkt = BLEPacketParser.parseFTMSIndoorBikeData(data) {
                    if let power = pkt.instantaneousPower {
                        self.lastFTMSPowerAt = Date()
                        self.recordPowerSample(power)
                    }
                    if let cadence = pkt.cadenceRpm {
                        self.lastFTMSCadenceAt = Date()
                        self.lastCadenceUpdateAt = Date()
                        self.telemetry.cadence = (cadence * 10).rounded() / 10
                    }
                    if let speed = pkt.speedKmh {
                        self.lastFTMSSpeedAt = Date()
                        self.lastSpeedUpdateAt = Date()
                        self.telemetry.speedKmh = (speed * 10).rounded() / 10
                    }
                    if let dist = pkt.totalDistanceMeters {
                        self.hasReceivedFTMSDistance = true
                        self.updateDistanceFromFTMS(rawTotalMeters: dist)
                    }
                    if let res = pkt.resistanceLevel {
                        self.telemetry.resistanceLevel = res
                    }
                    if let hr = pkt.heartRate, !self.isHRConnected, hr > 0 {
                        self.telemetry.heartRate = hr
                        self.lastHeartRateUpdateAt = Date()
                    }
                }

            case BLEUUIDs.cpsMeasurement:
                if let pkt = BLEPacketParser.parseCyclingPowerMeasurement(data) {
                    if !self.hasReceivedFTMSPower {
                        self.recordPowerSample(pkt.instantaneousPower)
                    }
                    if !self.hasReceivedFTMSCadence,
                       let revs = pkt.cumulativeCrankRevolutions,
                       let time = pkt.lastCrankEventTime {
                        self.updateCadenceFromCrank(revs: revs, eventTime: time, source: .cps)
                    }
                    if !self.hasReceivedFTMSSpeed,
                       let wRevs = pkt.cumulativeWheelRevolutions,
                       let wTime = pkt.lastWheelEventTime {
                        self.updateSpeedFromWheel(revs: wRevs, eventTime: wTime, source: .cps)
                    }
                }

            case BLEUUIDs.cscsMeasurement:
                if let pkt = BLEPacketParser.parseCSCMeasurement(data) {
                    if !self.hasReceivedFTMSCadence,
                       let revs = pkt.cumulativeCrankRevolutions,
                       let time = pkt.lastCrankEventTime {
                        self.updateCadenceFromCrank(revs: revs, eventTime: time, source: .csc)
                    }
                    if !self.hasReceivedFTMSSpeed,
                       let wRevs = pkt.cumulativeWheelRevolutions,
                       let wTime = pkt.lastWheelEventTime {
                        self.updateSpeedFromWheel(revs: wRevs, eventTime: wTime, source: .csc)
                    }
                }

            case BLEUUIDs.hrsMeasurement:
                if let hr = BLEPacketParser.parseHeartRateMeasurement(data) {
                    self.telemetry.heartRate = hr
                    self.lastHeartRateUpdateAt = Date()
                }

            case BLEUUIDs.ftmsControlPoint:
                // Response indication [0x80, requestOpCode, resultCode]
                self.handleFTMSControlPointResponse(data)

            default:
                break
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let error,
              characteristic.uuid.uuidString.uppercased() == BLEUUIDs.ftmsControlPoint else { return }
        let peripheralId = peripheral.identifier
        Task { @MainActor in
            guard self.trainerPeripheral?.identifier == peripheralId else { return }
            self.handleFTMSWriteFailure(error: error)
        }
    }
}
