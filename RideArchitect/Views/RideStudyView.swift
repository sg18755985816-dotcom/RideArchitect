import SwiftUI
import UniformTypeIdentifiers

struct RideStudyView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var courseStore: CourseLibraryStore
    @EnvironmentObject var questionBank: QuestionBankStore

    @Binding var activeQuizSession: QuizRunSession?
    @Binding var selectedTab: Int

    @StateObject private var playerController = SegmentPlayerController()
    @State private var showFileImporter: Bool = false
    @State private var showQuickDeviceSheet: Bool = false
    @State private var loadedSegmentId: UUID? = nil

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height

            ZStack {
                CockpitTheme.background.ignoresSafeArea()

                if isLandscape {
                    landscapeContent
                } else {
                    portraitContent
                }

                if questionBank.isFetchingQuiz {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView().tint(CockpitTheme.accentCyan).scaleEffect(1.2)
                        Text("正在从上岸志拉取本节对应考题...")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(20)
                    .background(CockpitTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .onAppear {
                wireSegmentCompletion()
                syncPlayerWithActiveSegment(autoPlay: false)
            }
            .onChange(of: courseStore.activeCourseId) { _ in
                syncPlayerWithActiveSegment(autoPlay: false)
            }
            .onChange(of: courseStore.activeSegmentIndex) { _ in
                syncPlayerWithActiveSegment(autoPlay: true)
            }
            .onChange(of: activeQuizSession?.id) { quizId in
                // Entering a quiz pauses the video but keeps the player
                // loaded, so landscape can keep showing the segment card
                // on the left while answering on the right.
                if quizId != nil {
                    playerController.pause()
                }
            }
            .onChange(of: courseStore.courses) { _ in
                // Re-slicing replaces segment UUIDs and deleting a course
                // removes them, neither of which necessarily changes
                // activeCourseId/activeSegmentIndex. Re-sync so the player
                // never keeps playing a stale segment or a deleted file.
                syncPlayerWithActiveSegment(autoPlay: playerController.isPlaying)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task {
                        await courseStore.importVideo(
                            from: url,
                            targetClipMinutes: ble.settings.preferredClipMinutes
                        )
                    }
                }
            }
            .sheet(isPresented: $showQuickDeviceSheet) {
                NavigationStack {
                    DeviceSettingsView(isSheetMode: true)
                }
            }
        }
    }

    // MARK: - Portrait Layout (iPhone Handlebar Vertical)

    private var portraitContent: some View {
        VStack(spacing: 10) {
            CyclingHUDView(isCompactLandscapeSidebar: false) {
                showQuickDeviceSheet = true
            }

            if let quiz = activeQuizSession {
                quizSection(quiz)
                    .frame(maxHeight: .infinity)
            } else if let course = courseStore.activeCourse, let segment = courseStore.activeSegment {
                SegmentVideoPlayerCard(
                    controller: playerController,
                    segment: segment,
                    totalSegments: course.segments.count,
                    isCompactLandscape: false
                ) {
                    launchQuizForSegment(course: course, segment: segment)
                }

                segmentPlaylistCard(course: course, activeSegment: segment)
                    .frame(maxHeight: .infinity)
            } else {
                emptyOnboardingCard
                    .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Landscape Layout (iPhone Handlebar Horizontal)

    private var landscapeContent: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 10
            let availableWidth = geo.size.width - 20 - spacing
            let leftWidth = availableWidth * 0.58
            let rightWidth = availableWidth * 0.42

            HStack(spacing: spacing) {
                // Left (~58%): video fills the height; during a quiz the
                // segment card stays loaded (paused), never unloaded.
                Group {
                    if let course = courseStore.activeCourse, let segment = courseStore.activeSegment {
                        SegmentVideoPlayerCard(
                            controller: playerController,
                            segment: segment,
                            totalSegments: course.segments.count,
                            isCompactLandscape: true,
                            fillsAvailableHeight: true
                        ) {
                            launchQuizForSegment(course: course, segment: segment)
                        }
                    } else {
                        emptyOnboardingCard
                    }
                }
                .frame(width: leftWidth)
                .frame(maxHeight: .infinity)

                // Right (~42%): compact telemetry strip on top, then the
                // text panel for this segment (or the quiz while answering).
                VStack(spacing: 8) {
                    landscapeTelemetryBar

                    if let quiz = activeQuizSession {
                        quizSection(quiz)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let course = courseStore.activeCourse, let segment = courseStore.activeSegment {
                        landscapeTextPanel(course: course, segment: segment)
                    } else {
                        landscapeGuidePanel
                    }
                }
                .frame(width: rightWidth)
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    // MARK: - Landscape Compact Telemetry Bar

    /// One-line ride data strip so power / HR / cadence / speed stay
    /// visible in landscape without the old 245pt HUD sidebar.
    private var landscapeTelemetryBar: some View {
        let t = ble.telemetry
        let watts = t.threeSecondPower > 0 ? t.threeSecondPower : t.instantaneousPower
        return HStack(spacing: 6) {
            telemetryCell(label: "功率", value: "\(watts)", unit: "W", color: CockpitTheme.accentAmber)
            telemetryCell(label: "心率", value: t.heartRate > 0 ? "\(t.heartRate)" : "--", unit: "BPM", color: CockpitTheme.accentRed)
            telemetryCell(label: "踏频", value: "\(Int(t.cadence.rounded()))", unit: "RPM", color: CockpitTheme.accentCyan)
            telemetryCell(label: "速度", value: String(format: "%.1f", t.speedKmh), unit: "km/h", color: CockpitTheme.accentGreen)

            Button {
                showQuickDeviceSheet = true
            } label: {
                Image(systemName: ble.isTrainerConnected || ble.isSimulationMode ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ble.isTrainerConnected || ble.isSimulationMode ? CockpitTheme.accentGreen : CockpitTheme.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .cockpitCard(cornerRadius: 14, padding: 8)
    }

    private func telemetryCell(label: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 19, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CockpitTheme.textSecondary)
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(CockpitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Landscape Text Panel (Right Side)

    private func landscapeTextPanel(course: VideoCourse, segment: VideoSegment) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                // Segment header: title / domain / range / status
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: segment.category.iconName)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(segment.category.accentColor)
                        Text(segment.category.title)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(segment.category.accentColor)
                            .lineLimit(1)
                        Spacer()
                        Text("第 \(segment.index) / \(course.segments.count) 节")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }

                    Text(segment.title)
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Label(segment.formattedRange, systemImage: "clock")
                        Label("时长 \(segment.formattedDuration)", systemImage: "timer")
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(CockpitTheme.textSecondary)

                    HStack(spacing: 6) {
                        statusPill(
                            text: segment.isWatched ? "已观看" : "未观看",
                            color: segment.isWatched ? CockpitTheme.accentGreen : CockpitTheme.textSecondary
                        )
                        if segment.quizCompleted {
                            statusPill(
                                text: "已刷题 \(segment.lastQuizCorrect)/\(segment.lastQuizTotal)",
                                color: CockpitTheme.accentGreen
                            )
                        } else {
                            statusPill(text: "未刷题", color: CockpitTheme.accentAmber)
                        }
                        Spacer()
                        Button {
                            selectedTab = 1
                        } label: {
                            Text("换课")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(CockpitTheme.accentCyan)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(CockpitTheme.accentCyan.opacity(0.16))
                                .clipShape(Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cockpitCard(cornerRadius: 16, padding: 12)

                // Key points for this segment's knowledge domain
                VStack(alignment: .leading, spacing: 8) {
                    Label("本节考点提要", systemImage: "target")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(.white)

                    ForEach(Array(segment.category.keyPoints.enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .top, spacing: 7) {
                            Circle()
                                .fill(segment.category.accentColor)
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                            Text(point)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("看完本节自动出 \(ble.settings.questionsPerSegment) 道「\(segment.category.shortTitle)」题，答错自动加阻。")
                        .font(.system(size: 11))
                        .foregroundStyle(CockpitTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cockpitCard(cornerRadius: 16, padding: 12)

                // Vertical segment list
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(course.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        Text("已刷 \(course.quizCompletedCount)/\(course.segments.count) 节")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                    segmentListRows(course: course, activeSegment: segment)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cockpitCard(cornerRadius: 16, padding: 12)
            }
        }
    }

    private func statusPill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }

    /// Right-side guide shown in landscape before any course is imported.
    private var landscapeGuidePanel: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                Label("横屏骑考模式", systemImage: "rectangle.split.2x1.fill")
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(.white)

                Text("左边看视频，右边显示本节对应的文字内容：所属知识域、时间范围、考点提要和小节列表。答题时题目也会出现在这里，视频保持暂停不卸载。")
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 8) {
                    guideRow(icon: "film.fill", text: "导入录播课后自动切成 5–10 分钟短视频")
                    guideRow(icon: "target", text: "每节右侧给出该知识域的核心考点提要")
                    guideRow(icon: "checkmark.bubble.fill", text: "看完自动出题，答错智骑 X2Max 自动加阻")
                    guideRow(icon: "heart.fill", text: "顶部数据条实时显示功率、心率、踏频、速度")
                }

                Text("从左侧导入课程，或生成演示课程开始体验。")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(CockpitTheme.accentCyan)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cockpitCard(cornerRadius: 16, padding: 14)
        }
    }

    private func guideRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(CockpitTheme.accentCyan)
                .frame(width: 20)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Quiz Wrapper

    private func quizSection(_ quiz: QuizRunSession) -> some View {
        SweatProofQuizView(
            session: quiz,
            onRecordScore: { correct, total in
                if let cid = quiz.sourceCourseId, let sid = quiz.sourceSegmentId {
                    courseStore.recordSegmentQuizResult(
                        courseId: cid,
                        segmentId: sid,
                        correct: correct,
                        total: total
                    )
                }
            },
            onFinishAndNextSegment: {
                activeQuizSession = nil
                if let course = courseStore.activeCourse {
                    let nextIdx = courseStore.activeSegmentIndex + 1
                    if nextIdx < course.segments.count {
                        courseStore.selectSegment(index: nextIdx)
                    }
                }
            },
            onRetryMoreQuestions: {
                let exclude = quiz.questions.compactMap { $0.remoteId }
                Task {
                    let result = await questionBank.fetchQuizQuestions(
                        baseURL: ble.settings.shanganzhiServerURL,
                        useRemote: ble.settings.useRemoteQuestionBank,
                        category: quiz.retryCategory ?? quiz.questions.first?.category,
                        moduleNameOverride: quiz.retryModuleName,
                        subtopicPrefix: quiz.retrySubtopicPrefix,
                        sourceType: questionBank.selectedSourceType,
                        onlyWrong: quiz.retryOnlyWrong,
                        keyword: quiz.retryKeyword,
                        count: max(quiz.questions.count, ble.settings.questionsPerSegment),
                        excludeRemoteIds: exclude
                    )
                    guard !result.questions.isEmpty else { return }
                    activeQuizSession = QuizRunSession(
                        title: quiz.title,
                        subtitle: "巩固加练 · 跳过已刷题",
                        questions: result.questions,
                        sourceCourseId: quiz.sourceCourseId,
                        sourceSegmentId: quiz.sourceSegmentId,
                        hasNextVideoSegment: quiz.hasNextVideoSegment,
                        usedRemoteBank: result.usedRemote,
                        retryCategory: quiz.retryCategory,
                        retryModuleName: quiz.retryModuleName,
                        retrySubtopicPrefix: quiz.retrySubtopicPrefix,
                        retryKeyword: quiz.retryKeyword,
                        retryOnlyWrong: quiz.retryOnlyWrong
                    )
                }
            },
            onCloseQuiz: {
                activeQuizSession = nil
            }
        )
        .id(quiz.id)
    }

    // MARK: - Segment Playlist (Portrait Bottom List)

    private func segmentPlaylistCard(course: VideoCourse, activeSegment: VideoSegment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(course.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text("已自动切分 \(course.segments.count) 个短视频 · 看完每节自动出 \(ble.settings.questionsPerSegment) 道软考架构题")
                        .font(.system(size: 11))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
                Spacer()
                Button {
                    selectedTab = 1
                } label: {
                    Text("换课")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CockpitTheme.accentCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(CockpitTheme.accentCyan.opacity(0.16))
                        .clipShape(Capsule())
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                segmentListRows(course: course, activeSegment: activeSegment)
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 12)
    }

    /// Vertical segment rows shared by the portrait playlist card and
    /// the landscape right-side text panel (no nested ScrollView).
    private func segmentListRows(course: VideoCourse, activeSegment: VideoSegment) -> some View {
        VStack(spacing: 6) {
            ForEach(Array(course.segments.enumerated()), id: \.element.id) { idx, seg in
                let isCurrent = (seg.id == activeSegment.id)
                Button {
                    courseStore.selectSegment(index: idx)
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(isCurrent ? seg.category.accentColor : CockpitTheme.surfaceElevated)
                                .frame(width: 28, height: 28)
                            if seg.quizCompleted {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .heavy))
                                    .foregroundStyle(isCurrent ? .black : CockpitTheme.accentGreen)
                            } else {
                                Text("\(seg.index)")
                                    .font(.system(size: 12, weight: .bold).monospacedDigit())
                                    .foregroundStyle(isCurrent ? .black : .white)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(seg.title)
                                .font(.system(size: 13, weight: isCurrent ? .bold : .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(seg.category.shortTitle)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(seg.category.accentColor)
                                Text("· 时长 \(seg.formattedDuration)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(CockpitTheme.textSecondary)
                            }
                        }

                        Spacer()

                        if isCurrent {
                            Text("播放中")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(CockpitTheme.accentCyan)
                        } else if seg.quizCompleted {
                            Text("已刷题")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(CockpitTheme.accentGreen)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(isCurrent ? seg.category.accentColor.opacity(0.14) : CockpitTheme.surfaceElevated.opacity(0.65))
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(isCurrent ? seg.category.accentColor : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Empty Onboarding Card

    private var emptyOnboardingCard: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                Image(systemName: "bicycle.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(CockpitTheme.accentCyan)

                VStack(spacing: 4) {
                    Text("骑考架构师 · 边踩台边过软考高级")
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("导入你的架构师录播课，自动切分成 5–10 分钟短视频；每看完一节自动出对应考题，答错智骑 X2Max 自动加阻！")
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 10) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("从「文件」导入课程视频（自动切片）", systemImage: "folder.badge.plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(CockpitTheme.accentCyan)
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }

                    Button {
                        Task {
                            await courseStore.createDemoCourse()
                        }
                    } label: {
                        Label(
                            courseStore.isImporting ? "正在生成体验课程..." : "一键生成演示课程（24秒快速体验）",
                            systemImage: "sparkles.tv.fill"
                        )
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(CockpitTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(CockpitTheme.accentAmber.opacity(0.6), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .disabled(courseStore.isImporting)

                    Button {
                        Task {
                            let result = await questionBank.fetchQuizQuestions(
                                baseURL: ble.settings.shanganzhiServerURL,
                                useRemote: ble.settings.useRemoteQuestionBank,
                                sourceType: questionBank.selectedSourceType,
                                count: max(5, ble.settings.questionsPerSegment)
                            )
                            guard !result.questions.isEmpty else { return }
                            activeQuizSession = QuizRunSession(
                                title: "全科随机刷题骑行",
                                subtitle: result.usedRemote ? "上岸志 13 章在线题库 · 未做优先" : "软考高级·系统架构设计师 离线精选",
                                questions: result.questions,
                                usedRemoteBank: result.usedRemote
                            )
                        }
                    } label: {
                        Label("先不看视频，直接边骑边刷真题", systemImage: "bolt.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CockpitTheme.accentGreen)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(CockpitTheme.accentGreen.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                }

                if !ble.isTrainerConnected && !ble.isSimulationMode {
                    Button {
                        ble.startSimulationMode()
                    } label: {
                        Text("还没有连骑行台？点击开启「模拟智骑 X2Max」体验实时数据")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(CockpitTheme.textSecondary)
                            .underline()
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.vertical, 12)
        }
        .cockpitCard(cornerRadius: 16, padding: 16)
    }

    // MARK: - Player & Quiz Wiring

    private func wireSegmentCompletion() {
        playerController.onSegmentCompleted = { finishedSegment in
            // Ignore completions from a segment that no longer exists in
            // the active course (re-sliced or deleted while playing).
            guard let course = courseStore.activeCourse,
                  course.segments.contains(where: { $0.id == finishedSegment.id }) else { return }
            courseStore.markSegmentWatched(courseId: course.id, segmentId: finishedSegment.id)
            launchQuizForSegment(course: course, segment: finishedSegment)
        }
    }

    private func syncPlayerWithActiveSegment(autoPlay: Bool) {
        guard let course = courseStore.activeCourse,
              let segment = courseStore.activeSegment else {
            // No course/segment left (e.g. the last course was deleted):
            // stop instead of continuing to play the deleted file.
            if loadedSegmentId != nil {
                loadedSegmentId = nil
                playerController.stop()
            }
            return
        }
        // The loaded segment must still be the active one; after a
        // re-slice the active segment has a new UUID even when
        // activeSegmentIndex did not change, so this reloads it.
        guard loadedSegmentId != segment.id else { return }
        loadedSegmentId = segment.id
        let url = VideoSplitterService.videoURL(for: course.localFilename)
        playerController.load(videoURL: url, segment: segment, autoPlay: autoPlay)
    }

    private func launchQuizForSegment(course: VideoCourse, segment: VideoSegment) {
        let hasNext = (courseStore.activeSegmentIndex + 1) < course.segments.count
        Task {
            let result = await questionBank.fetchQuizQuestions(
                baseURL: ble.settings.shanganzhiServerURL,
                useRemote: ble.settings.useRemoteQuestionBank,
                category: segment.category,
                moduleNameOverride: segment.category.apiModuleName,
                sourceType: questionBank.selectedSourceType,
                keyword: segment.customKeyword,
                count: ble.settings.questionsPerSegment
            )
            guard !result.questions.isEmpty else { return }
            let kwSuffix = segment.customKeyword.map { " · 关键词「\($0)」" } ?? ""
            activeQuizSession = QuizRunSession(
                title: segment.title,
                subtitle: "对应章节：\(segment.category.title)\(kwSuffix)",
                questions: result.questions,
                sourceCourseId: course.id,
                sourceSegmentId: segment.id,
                hasNextVideoSegment: hasNext,
                usedRemoteBank: result.usedRemote,
                retryCategory: segment.category,
                retryModuleName: segment.category.apiModuleName,
                retryKeyword: segment.customKeyword
            )
        }
    }
}
