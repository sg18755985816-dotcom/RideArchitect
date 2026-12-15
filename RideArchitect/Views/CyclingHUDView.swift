import SwiftUI

struct CyclingHUDView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    var isCompactLandscapeSidebar: Bool = false
    var onOpenDeviceSheet: () -> Void
    @State private var fitExportURL: URL?
    @State private var showFITShareSheet: Bool = false

    var body: some View {
        VStack(spacing: 8) {
            if ble.penaltyState.isActive {
                resistanceBanner(state: ble.penaltyState, isReward: false)
            } else if ble.rewardState.isActive {
                resistanceBanner(state: ble.rewardState, isReward: true)
            }

            if let hrStatus = ble.hrClosedLoopStatusText {
                HStack(spacing: 6) {
                    Image(systemName: "heart.circle.fill")
                        .foregroundStyle(CockpitTheme.accentRed)
                    Text(hrStatus)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    if ble.settings.rewardEnabled && ble.correctStreak > 0 {
                        Text("连对 \(ble.correctStreak)/\(ble.settings.rewardStreakRequired)")
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(CockpitTheme.accentGreen)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(CockpitTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if isCompactLandscapeSidebar {
                landscapeSidebarLayout
            } else {
                portraitHeaderLayout
            }
        }
        .sheet(isPresented: $showFITShareSheet) {
            if let fitExportURL {
                ShareSheet(items: [fitExportURL])
            }
        }
    }

    // MARK: - FIT Export (Garmin Connect)

    private var fitExportButton: some View {
        Button {
            fitExportURL = ble.makeFITExportFile()
            showFITShareSheet = fitExportURL != nil
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ble.hasExportableRide ? CockpitTheme.accentCyan : CockpitTheme.textSecondary)
        }
        .disabled(!ble.hasExportableRide)
        .accessibilityLabel("导出 FIT 文件到佳明")
    }

    // MARK: - Penalty / Reward Alert Banner

    private func resistanceBanner(state: ResistancePenaltyState, isReward: Bool) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Image(systemName: isReward ? "gift.fill" : "flame.fill")
                    .foregroundStyle(.white)
                    .font(.system(size: 15, weight: .bold))
                Text(state.message)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                Text("\(state.remainingSeconds)s")
                    .font(.system(size: 15, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.28))
                    .clipShape(Capsule())
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(4, geo.size.width * state.progress))
                }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            LinearGradient(
                colors: isReward
                    ? [CockpitTheme.accentGreen, Color(red: 0.10, green: 0.62, blue: 0.45)]
                    : [CockpitTheme.accentRed, Color(red: 0.96, green: 0.45, blue: 0.18)],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Portrait Handlebar HUD (Compact Top Strip + ERG Control)

    private var portraitHeaderLayout: some View {
        VStack(spacing: 8) {
            // Top Status Row: Connection + Session Time + Distance + Play/Pause Ride
            HStack(spacing: 8) {
                Button(action: onOpenDeviceSheet) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(connectionDotColor)
                            .frame(width: 8, height: 8)
                        Text(ble.connectedTrainerName ?? "未连接智骑 X2Max")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(Capsule())
                }

                Spacer()

                HStack(spacing: 10) {
                    Label(ble.telemetry.formattedDuration, systemImage: "timer")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CockpitTheme.textSecondary)

                    Text(String(format: "%.1f km", ble.telemetry.distanceKm))
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(CockpitTheme.textSecondary)

                    Button {
                        if ble.isSessionRunning {
                            ble.pauseSession()
                        } else {
                            ble.startOrResumeSession()
                        }
                    } label: {
                        Image(systemName: ble.isSessionRunning ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(ble.isSessionRunning ? CockpitTheme.accentAmber : CockpitTheme.accentGreen)
                    }

                    fitExportButton
                }
            }

            // 4 Core Telemetry Metrics (Power / Cadence / HR / Speed)
            HStack(spacing: 8) {
                powerMetricBox(compact: false)
                metricBox(
                    label: "踏频",
                    value: "\(Int(ble.telemetry.cadence.rounded()))",
                    unit: "RPM",
                    color: CockpitTheme.accentCyan
                )
                metricBox(
                    label: "心率",
                    value: ble.telemetry.heartRate > 0 ? "\(ble.telemetry.heartRate)" : "--",
                    unit: "BPM",
                    color: CockpitTheme.accentRed
                )
                metricBox(
                    label: "速度",
                    value: String(format: "%.1f", ble.telemetry.speedKmh),
                    unit: "km/h",
                    color: CockpitTheme.accentGreen
                )
            }

            // Sweat-Proof Quick Resistance Control Strip (ERG / SIM)
            resistanceControlBar(compact: false)
        }
        .cockpitCard(cornerRadius: 16, padding: 10)
    }

    // MARK: - Landscape Handlebar Right Sidebar HUD

    private var landscapeSidebarLayout: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                Button(action: onOpenDeviceSheet) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(connectionDotColor)
                            .frame(width: 8, height: 8)
                        Text(ble.connectedTrainerName ?? "连接智骑 X2Max")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Text(ble.telemetry.formattedDuration)
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                powerMetricBox(compact: true)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    metricBox(label: "踏频", value: "\(Int(ble.telemetry.cadence.rounded()))", unit: "RPM", color: CockpitTheme.accentCyan)
                    metricBox(label: "心率", value: ble.telemetry.heartRate > 0 ? "\(ble.telemetry.heartRate)" : "--", unit: "BPM", color: CockpitTheme.accentRed)
                    metricBox(label: "速度", value: String(format: "%.1f", ble.telemetry.speedKmh), unit: "km/h", color: CockpitTheme.accentGreen)
                    metricBox(label: "里程", value: String(format: "%.1f", ble.telemetry.distanceKm), unit: "km", color: CockpitTheme.accentAmber)
                }

                resistanceControlBar(compact: true)

                HStack(spacing: 6) {
                    fitExportButton
                    Text(ble.hasExportableRide ? "导出 FIT（佳明）" : "暂无骑行记录可导出")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }
            .padding(8)
        }
        .background(CockpitTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(CockpitTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Metric Tiles

    private func powerMetricBox(compact: Bool) -> some View {
        let zone = ble.currentPowerZone
        let watts = ble.telemetry.threeSecondPower > 0 ? ble.telemetry.threeSecondPower : ble.telemetry.instantaneousPower
        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text("功率")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CockpitTheme.textSecondary)
                Text(zone.shortName)
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(zone.color)
                    .clipShape(Capsule())
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(watts)")
                    .font(.system(size: compact ? 30 : 24, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(zone.color)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("W")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(CockpitTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, compact ? 8 : 6)
        .padding(.horizontal, 4)
        .background(zone.color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(zone.color.opacity(0.45), lineWidth: 1)
        )
    }

    private func metricBox(label: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(CockpitTheme.textSecondary)
            Text(value)
                .font(.system(size: 21, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(unit)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .background(CockpitTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - ERG / SIM Sweat-Proof Control Strip

    private func resistanceControlBar(compact: Bool) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                // Mode Toggle Pill
                Button {
                    let next: TrainerControlMode = (ble.controlMode == .erg) ? .sim : .erg
                    ble.setControlMode(next)
                } label: {
                    Text(ble.controlMode == .erg ? "ERG" : "坡度")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .background(ble.controlMode == .erg ? CockpitTheme.accentCyan : CockpitTheme.accentAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // Minus Button
                Button {
                    if ble.controlMode == .erg {
                        ble.adjustTargetWatts(by: -10)
                    } else {
                        ble.adjustSimGrade(by: -1.0)
                    }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: compact ? 36 : 42, height: 34)
                        .background(CockpitTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // Current Target Readout
                VStack(spacing: 1) {
                    if ble.controlMode == .erg {
                        Text("目标 \(ble.effectiveTargetWatts)W")
                            .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ble.penaltyState.isActive ? CockpitTheme.accentRed : (ble.rewardState.isActive ? CockpitTheme.accentGreen : .white))
                        Text(PowerZone.zone(for: ble.effectiveTargetWatts, ftp: ble.settings.ftpWatts).title)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CockpitTheme.textSecondary)
                    } else {
                        Text(String(format: "坡度 %.1f%%", ble.effectiveSimGrade))
                            .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(ble.penaltyState.isActive ? CockpitTheme.accentRed : (ble.rewardState.isActive ? CockpitTheme.accentGreen : .white))
                        Text("X2Max 阻力模拟")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity)

                // Plus Button
                Button {
                    if ble.controlMode == .erg {
                        ble.adjustTargetWatts(by: 10)
                    } else {
                        ble.adjustSimGrade(by: 1.0)
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: compact ? 36 : 42, height: 34)
                        .background(CockpitTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // Quick Z2 Button (Portrait or if space allows)
                if !compact {
                    Button {
                        ble.applyZ2Preset()
                    } label: {
                        Text("Z2")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(CockpitTheme.accentCyan)
                            .frame(width: 38, height: 34)
                            .background(CockpitTheme.accentCyan.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
    }

    private var connectionDotColor: Color {
        if ble.isTrainerConnected { return CockpitTheme.accentGreen }
        if ble.isSimulationMode { return CockpitTheme.accentCyan }
        return CockpitTheme.accentRed
    }
}

// MARK: - iOS Share Sheet Bridge

/// UIActivityViewController bridge used to hand the exported .fit file to
/// Files / Garmin Connect / AirDrop etc.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
