import SwiftUI
import CoreBluetooth

struct DeviceSettingsView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var questionBank: QuestionBankStore
    @Environment(\.dismiss) private var dismiss

    var isSheetMode: Bool = false
    @State private var unlockPassword: String = ""

    var body: some View {
        ZStack {
            CockpitTheme.background.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 14) {
                    if let banner = ble.lastStatusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(CockpitTheme.accentCyan)
                            Text(banner)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .cockpitCard(cornerRadius: 12, padding: 10)
                    }

                    bluetoothConnectionCard
                    shanganzhiServerCard
                    simulationModeCard
                    penaltyLinkageCard
                    trainingParametersCard
                    studyPreferencesCard
                }
                .padding(14)
            }
        }
        .navigationTitle("设备与骑行设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheetMode {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(CockpitTheme.accentCyan)
                }
            }
        }
    }

    // MARK: - Bluetooth Scanner & Dual-Device Connection (ThinkRider X2Max + HR Strap)

    private var bluetoothConnectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("智骑 X2Max 与心率带蓝牙连接", systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    if ble.isScanning {
                        ble.stopScanning()
                    } else {
                        ble.startScanning()
                    }
                } label: {
                    HStack(spacing: 5) {
                        if ble.isScanning {
                            ProgressView().tint(.black).scaleEffect(0.75)
                        }
                        Text(ble.isScanning ? "停止扫描" : "扫描设备")
                    }
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(CockpitTheme.accentCyan)
                    .clipShape(Capsule())
                }
            }

            if ble.bluetoothState != .poweredOn {
                Text("当前蓝牙状态：\(bluetoothStateText)（请确认 iPhone 蓝牙已开启并授权本 App；且智骑 X2Max 未被顽鹿/Zwift 占用，蓝灯闪烁即等待连接）")
                    .font(.system(size: 12))
                    .foregroundStyle(CockpitTheme.accentAmber)
            }

            // Connected Trainer Status Row
            connectedDeviceRow(
                title: "智能骑行台（FTMS / CPS）",
                deviceName: ble.isTrainerConnected ? (ble.connectedTrainerName ?? "智骑 X2Max") : (ble.isSimulationMode ? "模拟骑行台运行中" : "未连接"),
                isConnected: ble.isTrainerConnected,
                badge: ble.isFTMSControlReady ? "FTMS控阻就绪" : nil
            ) {
                ble.disconnectTrainer()
            }

            // Connected HR Monitor Status Row
            connectedDeviceRow(
                title: "蓝牙心率带（HRS 0x180D）",
                deviceName: ble.isHRConnected ? (ble.connectedHRName ?? "心率带") : "未连接",
                isConnected: ble.isHRConnected && !ble.isSimulationMode,
                badge: ble.telemetry.heartRate > 0 ? "\(ble.telemetry.heartRate) BPM" : nil
            ) {
                ble.disconnectHeartRateMonitor()
            }

            // Discovered Trainers List
            if !ble.discoveredTrainers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("发现的骑行台")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CockpitTheme.textSecondary)

                    ForEach(ble.discoveredTrainers) { dev in
                        Button {
                            ble.connectTrainer(deviceId: dev.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(dev.name)
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(.white)
                                        if dev.isThinkRiderLikely {
                                            Text("推荐 · 智骑")
                                                .font(.system(size: 10, weight: .heavy))
                                                .foregroundStyle(.black)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(CockpitTheme.accentGreen)
                                                .clipShape(Capsule())
                                        }
                                    }
                                    Text("信号 \(dev.rssi) dBm · 协议 \(dev.advertisedServices.joined(separator: "/"))")
                                        .font(.system(size: 11))
                                        .foregroundStyle(CockpitTheme.textSecondary)
                                }
                                Spacer()
                                Text("连接")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CockpitTheme.accentCyan)
                            }
                            .padding(10)
                            .background(CockpitTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Discovered Heart Rate Monitors List
            if !ble.discoveredHRMonitors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("发现的心率带（可与骑行台同时连接）")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CockpitTheme.textSecondary)

                    ForEach(ble.discoveredHRMonitors) { dev in
                        Button {
                            ble.connectHeartRateMonitor(deviceId: dev.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dev.name)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text("信号 \(dev.rssi) dBm · HRS 心率协议")
                                        .font(.system(size: 11))
                                        .foregroundStyle(CockpitTheme.textSecondary)
                                }
                                Spacer()
                                Text("连接")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CockpitTheme.accentRed)
                            }
                            .padding(10)
                            .background(CockpitTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private func connectedDeviceRow(
        title: String,
        deviceName: String,
        isConnected: Bool,
        badge: String?,
        onDisconnect: @escaping () -> Void
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CockpitTheme.textSecondary)
                HStack(spacing: 6) {
                    Circle()
                        .fill(isConnected ? CockpitTheme.accentGreen : CockpitTheme.textSecondary.opacity(0.4))
                        .frame(width: 8, height: 8)
                    Text(deviceName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(CockpitTheme.accentCyan)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CockpitTheme.accentCyan.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
            }
            Spacer()
            if isConnected {
                Button("断开", action: onDisconnect)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CockpitTheme.accentRed)
            }
        }
        .padding(10)
        .background(CockpitTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - ShangAnZhi Remote Question Bank Server Card

    private var shanganzhiServerCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            Toggle(isOn: $ble.settings.useRemoteQuestionBank) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("接入「上岸志」在线架构师题库", systemImage: "server.rack")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text("拉取 13 章海量历年真题与 2026 模拟题，作答与错题本双向实时同步")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
            }
            .tint(CockpitTheme.accentCyan)

            if ble.settings.useRemoteQuestionBank {
                Divider().overlay(CockpitTheme.border)

                VStack(alignment: .leading, spacing: 6) {
                    Text("上岸志后端服务器地址")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CockpitTheme.textSecondary)

                    TextField("http://124.70.89.149:8080", text: $ble.settings.shanganzhiServerURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(size: 13.5, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 40)
                        .background(CockpitTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                HStack(spacing: 8) {
                    Circle()
                        .fill(questionBank.isRemoteConnected ? CockpitTheme.accentGreen : CockpitTheme.accentAmber)
                        .frame(width: 8, height: 8)
                    Text(questionBank.remoteConnectionStatus)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(questionBank.isRemoteConnected ? CockpitTheme.accentGreen : CockpitTheme.textSecondary)
                    Spacer()
                }

                Button {
                    Task {
                        await questionBank.testAndRefreshRemote(
                            baseURL: ble.settings.shanganzhiServerURL,
                            useRemote: true
                        )
                    }
                } label: {
                    HStack(spacing: 6) {
                        if questionBank.isLoadingRemote {
                            ProgressView().tint(.black).scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(questionBank.isLoadingRemote ? "正在连接..." : "保存并测试连接（刷新 13 章题库）")
                    }
                    .font(.system(size: 13.5, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(CockpitTheme.accentCyan)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(questionBank.isLoadingRemote)

                if questionBank.needsPasswordUnlock {
                    HStack(spacing: 8) {
                        SecureField("输入上岸志访问口令解锁", text: $unlockPassword)
                            .padding(.horizontal, 10)
                            .frame(height: 38)
                            .background(CockpitTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .foregroundStyle(.white)
                        Button("解锁") {
                            Task {
                                let ok = await questionBank.unlockRemoteServer(
                                    baseURL: ble.settings.shanganzhiServerURL,
                                    password: unlockPassword
                                )
                                if ok { unlockPassword = "" }
                            }
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(CockpitTheme.accentAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Simulator Toggle Card

    private var simulationModeCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Label("模拟智骑 X2Max + 心率带", systemImage: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text("没开骑行台或在室内调试时，开启模拟数据体验完整控阻与答错加阻效果")
                    .font(.system(size: 11.5))
                    .foregroundStyle(CockpitTheme.textSecondary)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { ble.isSimulationMode },
                set: { enabled in
                    if enabled {
                        ble.startSimulationMode()
                    } else {
                        ble.stopSimulationMode()
                    }
                }
            ))
            .labelsHidden()
            .tint(CockpitTheme.accentCyan)
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Quiz Wrong-Answer Resistance Penalty Card

    private var penaltyLinkageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $ble.settings.penaltyEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("趣味联动：答错题自动加阻惩罚", systemImage: "flame.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                    Text("答错时通过 FTMS 立即提升目标瓦数/坡度，倒计时结束或答对下一题自动恢复")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
            }
            .tint(CockpitTheme.accentRed)

            if ble.settings.penaltyEnabled {
                Divider().overlay(CockpitTheme.border)

                HStack {
                    Text("ERG 模式加阻幅度")
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                    Stepper("+\(ble.settings.penaltyWattsDelta) W", value: $ble.settings.penaltyWattsDelta, in: 10...100, step: 5)
                        .font(.system(size: 14, weight: .bold).monospacedDigit())
                        .foregroundStyle(CockpitTheme.accentRed)
                        .fixedSize()
                }

                HStack {
                    Text("坡度模式额外爬坡")
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                    Stepper(String(format: "+%.1f%%", ble.settings.penaltyGradeDelta), value: $ble.settings.penaltyGradeDelta, in: 1.0...10.0, step: 0.5)
                        .font(.system(size: 14, weight: .bold).monospacedDigit())
                        .foregroundStyle(CockpitTheme.accentAmber)
                        .fixedSize()
                }

                HStack {
                    Text("惩罚持续时长")
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                    Stepper("\(ble.settings.penaltyDurationSeconds) 秒", value: $ble.settings.penaltyDurationSeconds, in: 5...45, step: 5)
                        .font(.system(size: 14, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .fixedSize()
                }
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Personal Training & FTP Settings

    private var trainingParametersCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("FTP 与功率区间设置", systemImage: "bolt.circle.fill")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)

            HStack {
                Text("个人 FTP（功能阈值功率）")
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                Spacer()
                Stepper("\(ble.settings.ftpWatts) W", value: $ble.settings.ftpWatts, in: 80...450, step: 5)
                    .font(.system(size: 14, weight: .heavy).monospacedDigit())
                    .foregroundStyle(CockpitTheme.accentCyan)
                    .fixedSize()
            }

            HStack {
                Text("默认 ERG 燃脂功率")
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                Spacer()
                Stepper("\(ble.baseTargetWatts) W", value: Binding(
                    get: { ble.baseTargetWatts },
                    set: { ble.setTargetWatts($0) }
                ), in: 60...400, step: 5)
                .font(.system(size: 14, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize()
            }

            // Compact Z1-Z6 Reference Strip
            HStack(spacing: 4) {
                ForEach(Array(PowerZone.allCases.prefix(6))) { z in
                    VStack(spacing: 2) {
                        Text(z.shortName)
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(.black)
                        Text(zoneWattRangeText(zone: z, ftp: ble.settings.ftpWatts))
                            .font(.system(size: 8.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(.black.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(z.color)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }

            Button {
                ble.resetSession()
            } label: {
                Text("重置当前骑行统计（时长 / 里程 / 卡路里）")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CockpitTheme.accentAmber)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(CockpitTheme.accentAmber.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Study & Display Preferences

    private var studyPreferencesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("学习与车把防息屏设置", systemImage: "iphone.radiowaves.left.and.right")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)

            HStack {
                Text("每看完一段视频出题数")
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                Spacer()
                Stepper("\(ble.settings.questionsPerSegment) 题", value: $ble.settings.questionsPerSegment, in: 2...8, step: 1)
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                    .foregroundStyle(CockpitTheme.accentGreen)
                    .fixedSize()
            }

            Toggle(isOn: $ble.settings.keepScreenAwake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("骑行期间屏幕常亮")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("防止装在车把支架上的 iPhone 自动锁屏")
                        .font(.system(size: 11))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
            }
            .tint(CockpitTheme.accentCyan)
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private var bluetoothStateText: String {
        switch ble.bluetoothState {
        case .poweredOn: return "已开启"
        case .poweredOff: return "已关闭"
        case .unauthorized: return "未授权蓝牙权限"
        case .unsupported: return "当前设备不支持 BLE（如模拟器）"
        case .resetting: return "正在重置"
        default: return "初始化中"
        }
    }

    private func zoneWattRangeText(zone: PowerZone, ftp: Int) -> String {
        switch zone {
        case .z1: return "<\(Int(Double(ftp) * 0.55))"
        case .z2: return "\(Int(Double(ftp) * 0.55))-\(Int(Double(ftp) * 0.75))"
        case .z3: return "\(Int(Double(ftp) * 0.75))-\(Int(Double(ftp) * 0.90))"
        case .z4: return "\(Int(Double(ftp) * 0.90))-\(Int(Double(ftp) * 1.05))"
        case .z5: return "\(Int(Double(ftp) * 1.05))-\(Int(Double(ftp) * 1.20))"
        case .z6: return ">\(Int(Double(ftp) * 1.20))"
        case .z7: return "MAX"
        }
    }
}
