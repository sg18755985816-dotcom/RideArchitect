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
        HStack(spacing: 10) {
            // Left Primary Panel (~64%): Video Player or Quiz
            Group {
                if let quiz = activeQuizSession {
                    quizSection(quiz)
                } else if let course = courseStore.activeCourse, let segment = courseStore.activeSegment {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            SegmentVideoPlayerCard(
                                controller: playerController,
                                segment: segment,
                                totalSegments: course.segments.count,
                                isCompactLandscape: true
                            ) {
                                launchQuizForSegment(course: course, segment: segment)
                            }
                            horizontalSegmentRibbon(course: course, activeSegment: segment)
                        }
                    }
                } else {
                    emptyOnboardingCard
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Cockpit HUD Sidebar (~36%)
            CyclingHUDView(isCompactLandscapeSidebar: true) {
                showQuickDeviceSheet = true
            }
            .frame(width: 245)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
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
        }
        .cockpitCard(cornerRadius: 16, padding: 12)
    }

    private func horizontalSegmentRibbon(course: VideoCourse, activeSegment: VideoSegment) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(course.segments.enumerated()), id: \.element.id) { idx, seg in
                    let isCurrent = (seg.id == activeSegment.id)
                    Button {
                        courseStore.selectSegment(index: idx)
                    } label: {
                        HStack(spacing: 5) {
                            if seg.quizCompleted {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(CockpitTheme.accentGreen)
                            }
                            Text("第\(seg.index)节 (\(seg.formattedDuration))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(isCurrent ? .black : .white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(isCurrent ? seg.category.accentColor : CockpitTheme.surfaceElevated)
                        .clipShape(Capsule())
                    }
                }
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
