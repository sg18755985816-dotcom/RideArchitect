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

    @Published var controlMode: TrainerControlMode = .erg
    @Published var baseTargetWatts: Int = 135
    @Published var baseSimGrade: Double = 1.0
    @Published var penaltyState: ResistancePenaltyState = ResistancePenaltyState()
    @Published var lastStatusBanner: String? = nil

    @Published var settings: UserTrainingSettings {
        didSet {
            saveSettings()
            applyIdleTimerPreference()
        }
    }

    // Effective live resistance targets (base + active penalty)
    var effectiveTargetWatts: Int {
        min(2000, max(40, baseTargetWatts + (penaltyState.isActive ? penaltyState.addedWatts : 0)))
    }

    var effectiveSimGrade: Double {
        min(18.0, max(-10.0, baseSimGrade + (penaltyState.isActive ? penaltyState.addedGrade : 0.0)))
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
    private var hasReceivedFTMSPower: Bool = false
    private var hasReceivedFTMSCadence: Bool = false
    private var hasReceivedFTMSSpeed: Bool = false
    private var hasReceivedFTMSDistance: Bool = false

    private var ftmsCommandQueue: [Data] = []
    private var isAwaitingFTMSResponse: Bool = false

    // Cadence & wheel delta tracking for CPS / CSC fallback
    private var lastCrankRevs: UInt16?
    private var lastCrankTime: UInt16?
    private var lastWheelRevs: UInt32?
    private var lastWheelTime: UInt16?

    // 3-second rolling power buffer
    private var recentPowerSamples: [Int] = []
    private var sessionTimer: Timer?
    private var penaltyTimer: Timer?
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
    }

    private func resetTrainerState() {
        trainerPeripheral = nil
        ftmsControlPointChar = nil
        connectedTrainerName = nil
        isTrainerConnected = false
        isFTMSControlReady = false
        hasReceivedFTMSPower = false
        hasReceivedFTMSCadence = false
        hasReceivedFTMSSpeed = false
        hasReceivedFTMSDistance = false
        ftmsCommandQueue.removeAll()
        isAwaitingFTMSResponse = false
        lastCrankRevs = nil
        lastCrankTime = nil
        lastWheelRevs = nil
        lastWheelTime = nil
        applyIdleTimerPreference()
    }

    // MARK: - Workout Session Controls

    func startOrResumeSession() {
        guard !isSessionRunning else { return }
        isSessionRunning = true
        applyIdleTimerPreference()
        sessionTimer?.invalidate()
        sessionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.onSessionTick()
            }
        }
    }

    func pauseSession() {
        isSessionRunning = false
        sessionTimer?.invalidate()
        sessionTimer = nil
        applyIdleTimerPreference()
    }

    func resetSession() {
        pauseSession()
        clearResistancePenalty(restoreTarget: true)
        telemetry = CyclingTelemetry()
        recentPowerSamples.removeAll()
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
        guard !isAwaitingFTMSResponse,
              !ftmsCommandQueue.isEmpty,
              let peripheral = trainerPeripheral,
              let char = ftmsControlPointChar else { return }

        let nextCmd = ftmsCommandQueue.removeFirst()
        isAwaitingFTMSResponse = true
        peripheral.writeValue(nextCmd, for: char, type: .withResponse)

        // Safety fallback in case trainer firmware doesn't send indication promptly
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            if self.isAwaitingFTMSResponse {
                self.isAwaitingFTMSResponse = false
                self.processNextFTMSCommand()
            }
        }
    }

    // MARK: - Quiz Wrong-Answer Resistance Penalty Linkage

    func triggerWrongAnswerPenalty() {
        guard settings.penaltyEnabled else { return }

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
            clearResistancePenalty(restoreTarget: true)
            lastStatusBanner = "答对啦！阻力已恢复平稳输出"
        }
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
        let baseCadence = penaltyState.isActive ? 78.0 : 86.0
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
    }

    private func recordPowerSample(_ watts: Int) {
        telemetry.instantaneousPower = watts
        recentPowerSamples.append(watts)
        if recentPowerSamples.count > 3 {
            recentPowerSamples.removeFirst(recentPowerSamples.count - 3)
        }
        let sum = recentPowerSamples.reduce(0, +)
        telemetry.threeSecondPower = recentPowerSamples.isEmpty ? watts : sum / recentPowerSamples.count
    }

    private func updateCadenceFromCrank(revs: UInt16, eventTime: UInt16) {
        if let prevRevs = lastCrankRevs, let prevTime = lastCrankTime {
            let deltaRevs = revs &- prevRevs
            let deltaTime = eventTime &- prevTime
            if deltaTime > 0 && deltaRevs > 0 && deltaRevs < 20 {
                let rpm = (Double(deltaRevs) * 1024.0 * 60.0) / Double(deltaTime)
                if rpm > 10 && rpm < 180 {
                    telemetry.cadence = (rpm * 10).rounded() / 10
                }
            }
        }
        lastCrankRevs = revs
        lastCrankTime = eventTime
    }

    private func updateSpeedFromWheel(revs: UInt32, eventTime: UInt16) {
        if let prevRevs = lastWheelRevs, let prevTime = lastWheelTime {
            let deltaRevs = revs &- prevRevs
            let deltaTime = eventTime &- prevTime
            if deltaTime > 0 && deltaRevs > 0 && deltaRevs < 50 {
                let distMeters = Double(deltaRevs) * (Double(settings.wheelCircumferenceMM) / 1000.0)
                let seconds = Double(deltaTime) / 1024.0
                let kmh = (distMeters / seconds) * 3.6
                if kmh >= 0 && kmh < 100 {
                    telemetry.speedKmh = (kmh * 10).rounded() / 10
                }
            }
        }
        lastWheelRevs = revs
        lastWheelTime = eventTime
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
                self.lastStatusBanner = "骑行台连接已断开"
            } else if self.hrPeripheral?.identifier == id {
                self.hrPeripheral = nil
                self.connectedHRName = nil
                self.isHRConnected = false
                self.telemetry.heartRate = 0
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
            Task { @MainActor in
                // Perform standard FTMS handshake: Request Control -> Start/Resume -> Apply Target
                self.isFTMSControlReady = true
                self.enqueueFTMSCommand(BLEPacketParser.ftmsRequestControlCommand())
                self.enqueueFTMSCommand(BLEPacketParser.ftmsStartOrResumeCommand())
                self.applyCurrentResistanceToTrainer()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        let uuid = characteristic.uuid.uuidString.uppercased()

        Task { @MainActor in
            switch uuid {
            case BLEUUIDs.ftmsIndoorBikeData:
                if let pkt = BLEPacketParser.parseFTMSIndoorBikeData(data) {
                    if let power = pkt.instantaneousPower {
                        self.hasReceivedFTMSPower = true
                        self.recordPowerSample(power)
                    }
                    if let cadence = pkt.cadenceRpm {
                        self.hasReceivedFTMSCadence = true
                        self.telemetry.cadence = (cadence * 10).rounded() / 10
                    }
                    if let speed = pkt.speedKmh {
                        self.hasReceivedFTMSSpeed = true
                        self.telemetry.speedKmh = (speed * 10).rounded() / 10
                    }
                    if let dist = pkt.totalDistanceMeters {
                        self.hasReceivedFTMSDistance = true
                        self.telemetry.distanceMeters = dist
                    }
                    if let res = pkt.resistanceLevel {
                        self.telemetry.resistanceLevel = res
                    }
                    if let hr = pkt.heartRate, !self.isHRConnected, hr > 0 {
                        self.telemetry.heartRate = hr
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
                        self.updateCadenceFromCrank(revs: revs, eventTime: time)
                    }
                    if !self.hasReceivedFTMSSpeed,
                       let wRevs = pkt.cumulativeWheelRevolutions,
                       let wTime = pkt.lastWheelEventTime {
                        self.updateSpeedFromWheel(revs: wRevs, eventTime: wTime)
                    }
                }

            case BLEUUIDs.cscsMeasurement:
                if let pkt = BLEPacketParser.parseCSCMeasurement(data) {
                    if !self.hasReceivedFTMSCadence,
                       let revs = pkt.cumulativeCrankRevolutions,
                       let time = pkt.lastCrankEventTime {
                        self.updateCadenceFromCrank(revs: revs, eventTime: time)
                    }
                    if !self.hasReceivedFTMSSpeed,
                       let wRevs = pkt.cumulativeWheelRevolutions,
                       let wTime = pkt.lastWheelEventTime {
                        self.updateSpeedFromWheel(revs: wRevs, eventTime: wTime)
                    }
                }

            case BLEUUIDs.hrsMeasurement:
                if let hr = BLEPacketParser.parseHeartRateMeasurement(data) {
                    self.telemetry.heartRate = hr
                }

            case BLEUUIDs.ftmsControlPoint:
                // Response indication [0x80, requestOpCode, resultCode]
                self.isAwaitingFTMSResponse = false
                self.processNextFTMSCommand()

            default:
                break
            }
        }
    }
}
