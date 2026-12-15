import SwiftUI

struct QuestionBankView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var questionBank: QuestionBankStore

    @Binding var selectedTab: Int
    @Binding var activeQuizSession: QuizRunSession?

    @State private var searchKeyword: String = ""
    @State private var expandedChapterIds: Set<String> = []
    @State private var passwordInput: String = ""
    @State private var showResetConfirm: Bool = false

    var body: some View {
        NavigationStack {
            ZStack {
                CockpitTheme.background.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        connectionBannerCard

                        if questionBank.needsPasswordUnlock {
                            passwordUnlockCard
                        }

                        if let remote = questionBank.remoteChaptersResponse, ble.settings.useRemoteQuestionBank {
                            remoteSummaryCard(remote.summary)
                            sourceFilterPicker(remote.summary)
                            keywordSearchBar(isRemote: true)
                            quickPracticeRow(
                                totalCount: remote.summary.total_questions,
                                wrongCount: remote.summary.active_mistakes,
                                isRemote: true
                            )
                            remoteChaptersSection(remote.chapters)
                        } else {
                            offlineSummaryCard
                            keywordSearchBar(isRemote: false)
                            quickPracticeRow(
                                totalCount: questionBank.allQuestions.count,
                                wrongCount: questionBank.progress.wrongQuestionIds.count,
                                isRemote: false
                            )
                            offlineChaptersSection
                        }
                    }
                    .padding(14)
                }
                .refreshable {
                    await questionBank.testAndRefreshRemote(
                        baseURL: ble.settings.shanganzhiServerURL,
                        useRemote: ble.settings.useRemoteQuestionBank
                    )
                }

                if questionBank.isFetchingQuiz {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 10) {
                        ProgressView().tint(CockpitTheme.accentCyan).scaleEffect(1.2)
                        Text("正在从上岸志拉取架构师题目...")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(20)
                    .background(CockpitTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .navigationTitle("系统架构师题库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task {
                            await questionBank.testAndRefreshRemote(
                                baseURL: ble.settings.shanganzhiServerURL,
                                useRemote: ble.settings.useRemoteQuestionBank
                            )
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(CockpitTheme.accentCyan)
                    }
                }
            }
            .onAppear {
                if ble.settings.useRemoteQuestionBank && questionBank.remoteChaptersResponse == nil {
                    Task {
                        await questionBank.testAndRefreshRemote(
                            baseURL: ble.settings.shanganzhiServerURL,
                            useRemote: true
                        )
                    }
                }
            }
            .confirmationDialog("确定清空本地离线刷题进度？", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("清空重置", role: .destructive) {
                    questionBank.resetAllProgress()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    // MARK: - Remote Connection Status Banner

    private var connectionBannerCard: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(questionBank.isRemoteConnected ? CockpitTheme.accentGreen : CockpitTheme.accentAmber)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(questionBank.isRemoteConnected ? "已接入上岸志在线架构师题库" : "题库数据源状态")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                Text(questionBank.remoteConnectionStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(CockpitTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            if questionBank.isLoadingRemote {
                ProgressView().tint(CockpitTheme.accentCyan)
            } else {
                Button {
                    selectedTab = 3
                } label: {
                    Text("配置")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CockpitTheme.accentCyan)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(CockpitTheme.accentCyan.opacity(0.16))
                        .clipShape(Capsule())
                }
            }
        }
        .cockpitCard(cornerRadius: 14, padding: 11)
    }

    // MARK: - Password Unlock Card (If ShangAnZhi Access Lock Enabled)

    private var passwordUnlockCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("上岸志服务器已开启访问口令", systemImage: "lock.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(CockpitTheme.accentAmber)

            HStack(spacing: 8) {
                SecureField("请输入访问口令", text: $passwordInput)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(.white)

                Button {
                    Task {
                        let ok = await questionBank.unlockRemoteServer(
                            baseURL: ble.settings.shanganzhiServerURL,
                            password: passwordInput
                        )
                        if ok { passwordInput = "" }
                    }
                } label: {
                    Text("解锁")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 16)
                        .frame(height: 40)
                        .background(CockpitTheme.accentAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if let err = questionBank.lastRemoteError {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(CockpitTheme.accentRed)
            }
        }
        .cockpitCard(cornerRadius: 14, padding: 12)
    }

    // MARK: - Remote Live Summary Card

    private func remoteSummaryCard(_ summary: RemoteArchitectSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("系统架构设计师 · 13 章完整题库")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("来自你的上岸志后端 · 骑行答题进度与错题本双向实时同步")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                statTile(title: "今日已刷", value: "\(summary.today_done)", color: CockpitTheme.accentCyan)
                statTile(title: "累计已刷", value: "\(summary.total_attempted)/\(summary.total_questions)", color: .white)
                statTile(title: "正确率", value: summary.overall_accuracy.map { "\($0)%" } ?? "--", color: CockpitTheme.accentGreen)
                statTile(title: "错题数", value: "\(summary.active_mistakes)", color: CockpitTheme.accentRed)
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private func sourceFilterPicker(_ summary: RemoteArchitectSummary) -> some View {
        HStack(spacing: 8) {
            sourceChip(.all, title: "全部 \(summary.total_questions)")
            sourceChip(.real, title: "历年真题 \(summary.real_count)")
            sourceChip(.mock, title: "2026模拟 \(summary.mock_count)")
        }
    }

    private func sourceChip(_ type: RemoteQuestionSourceType, title: String) -> some View {
        let active = (questionBank.selectedSourceType == type)
        return Button {
            questionBank.selectedSourceType = type
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? .black : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(active ? CockpitTheme.accentCyan : CockpitTheme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(active ? Color.clear : CockpitTheme.border, lineWidth: 1)
                )
        }
    }

    // MARK: - Keyword Search Bar

    private func keywordSearchBar(isRemote: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(CockpitTheme.textSecondary)
                TextField("搜索章节考点，或输入关键词直接搜题骑行刷", text: $searchKeyword)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                    .font(.system(size: 13.5))
                if !searchKeyword.isEmpty {
                    Button {
                        searchKeyword = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(CockpitTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(CockpitTheme.border, lineWidth: 1)
            )

            let kw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !kw.isEmpty {
                Button {
                    launchDynamicQuiz(
                        title: "关键词刷题：\(kw)",
                        subtitle: isRemote ? "上岸志全库检索「\(kw)」" : "离线库检索「\(kw)」",
                        keyword: kw
                    )
                } label: {
                    HStack {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(.black)
                        Text("按关键词「\(kw)」立刻边骑边刷")
                            .font(.system(size: 13.5, weight: .heavy))
                            .foregroundStyle(.black)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.black)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(CockpitTheme.accentAmber)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    // MARK: - Quick Practice Buttons

    private func quickPracticeRow(totalCount: Int, wrongCount: Int, isRemote: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                launchDynamicQuiz(
                    title: "全章节随机骑行刷",
                    subtitle: isRemote ? "上岸志 13 章混合 · 未做优先" : "离线精选混合刷题"
                )
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: "shuffle.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.black)
                    Text("全章节随机刷")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.black)
                    Text("题库共 \(totalCount) 题 · 每次 \(max(5, ble.settings.questionsPerSegment)) 题")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.75))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(CockpitTheme.accentCyan)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                guard wrongCount > 0 else { return }
                launchDynamicQuiz(
                    title: "系统架构师 · 错题攻坚",
                    subtitle: isRemote ? "上岸志错题本实时同步" : "本地错题本专项复习",
                    onlyWrong: true
                )
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: "flame.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(wrongCount > 0 ? .white : CockpitTheme.textSecondary)
                    Text("错题本攻坚")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(wrongCount > 0 ? .white : CockpitTheme.textSecondary)
                    Text(wrongCount > 0 ? "当前错题 \(wrongCount) 道" : "目前零错题！")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(wrongCount > 0 ? .white.opacity(0.85) : CockpitTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(wrongCount > 0 ? CockpitTheme.accentRed : CockpitTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(wrongCount == 0)
        }
    }

    // MARK: - Remote 13-Chapter Expandable Tree

    private func remoteChaptersSection(_ chapters: [RemoteArchitectChapter]) -> some View {
        let kw = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = chapters.filter { ch in
            if kw.isEmpty { return true }
            return ch.full_name.localizedCaseInsensitiveContains(kw)
                || ch.subtitle.localizedCaseInsensitiveContains(kw)
                || ch.subtopics.contains(where: { $0.name.localizedCaseInsensitiveContains(kw) })
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("系统架构设计师 13 章（点击展开细分考点）")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(CockpitTheme.textSecondary)

            ForEach(filtered) { ch in
                let isOpen = !kw.isEmpty || expandedChapterIds.contains(ch.id)
                let catColor = ch.mappedCategory.accentColor
                let countInSource = ch.count(for: questionBank.selectedSourceType)
                let ratio = countInSource > 0 ? min(1.0, Double(ch.attempted) / Double(countInSource)) : 0

                VStack(alignment: .leading, spacing: 10) {
                    // Chapter Header
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if expandedChapterIds.contains(ch.id) {
                                expandedChapterIds.remove(ch.id)
                            } else {
                                expandedChapterIds.insert(ch.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text(ch.code)
                                .font(.system(size: 14, weight: .heavy, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(width: 34, height: 34)
                                .background(catColor)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(ch.full_name)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text("已做 \(ch.attempted)/\(countInSource) 题")
                                    if let acc = ch.accuracy {
                                        Text("· 正确率 \(acc)%")
                                            .foregroundStyle(CockpitTheme.accentGreen)
                                    }
                                    if ch.wrong_active > 0 {
                                        Text("· 错 \(ch.wrong_active)")
                                            .foregroundStyle(CockpitTheme.accentRed)
                                    }
                                }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(CockpitTheme.textSecondary)

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.10))
                                        Capsule().fill(catColor).frame(width: geo.size.width * ratio)
                                    }
                                }
                                .frame(height: 4)
                            }

                            Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(CockpitTheme.textSecondary)
                        }
                    }
                    .buttonStyle(.plain)

                    if isOpen {
                        Divider().overlay(CockpitTheme.border)

                        // Whole Chapter Drill Button
                        Button {
                            launchDynamicQuiz(
                                title: ch.full_name,
                                subtitle: "本章综合 · 共 \(countInSource) 题",
                                category: ch.mappedCategory,
                                moduleNameOverride: ch.full_name
                            )
                        } label: {
                            HStack {
                                Label("骑行刷本章（\(ch.subtopics.count) 个考点 · \(countInSource) 题）", systemImage: "bicycle")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.black)
                                Spacer()
                                Image(systemName: "play.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.black)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(catColor)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        // Subtopics List
                        let visibleSubs = ch.subtopics.filter {
                            kw.isEmpty || $0.name.localizedCaseInsensitiveContains(kw) || ch.full_name.localizedCaseInsensitiveContains(kw)
                        }
                        VStack(spacing: 6) {
                            ForEach(visibleSubs) { sub in
                                Button {
                                    launchDynamicQuiz(
                                        title: "\(ch.code) · \(sub.name)",
                                        subtitle: "\(ch.full_name) · 细分考点（\(sub.total) 题）",
                                        category: ch.mappedCategory,
                                        moduleNameOverride: ch.full_name,
                                        subtopicPrefix: sub.name
                                    )
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(sub.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .multilineTextAlignment(.leading)
                                            HStack(spacing: 6) {
                                                Text("已做 \(sub.attempted)/\(sub.total)")
                                                if let acc = sub.accuracy {
                                                    Text("· \(acc)%")
                                                        .foregroundStyle(CockpitTheme.accentGreen)
                                                }
                                                if sub.wrong_active > 0 {
                                                    Text("· 错 \(sub.wrong_active)")
                                                        .foregroundStyle(CockpitTheme.accentRed)
                                                }
                                            }
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(CockpitTheme.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11))
                                            .foregroundStyle(CockpitTheme.textSecondary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(CockpitTheme.surfaceElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .cockpitCard(cornerRadius: 14, padding: 12)
            }
        }
    }

    // MARK: - Offline Fallback Summary & Chapters

    private var offlineSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("离线内置精选架构师题库")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("当前未连上岸志服务器，可下拉刷新重连或在设置中检查地址")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
                Spacer()
                Button("重置") {
                    showResetConfirm = true
                }
                .font(.system(size: 12))
                .foregroundStyle(CockpitTheme.textSecondary)
            }

            HStack(spacing: 10) {
                statTile(title: "离线题量", value: "\(questionBank.allQuestions.count)", color: CockpitTheme.accentCyan)
                statTile(title: "累计作答", value: "\(questionBank.progress.totalAnswered)", color: .white)
                statTile(title: "正确率", value: "\(questionBank.progress.accuracyPercent)%", color: CockpitTheme.accentGreen)
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private var offlineChaptersSection: some View {
        let nonEmptyCats = ArchitectCategory.allCases.filter { questionBank.questionCount(for: $0) > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            Text("离线章节精选（连上岸志后自动解锁完整 13 章真题与模拟库）")
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(CockpitTheme.textSecondary)

            ForEach(nonEmptyCats) { cat in
                let total = questionBank.questionCount(for: cat)
                let mastered = questionBank.masteredCount(for: cat)
                Button {
                    launchDynamicQuiz(
                        title: cat.title,
                        subtitle: "离线专项 · \(cat.title)",
                        category: cat
                    )
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: cat.iconName)
                            .font(.system(size: 20))
                            .foregroundStyle(cat.accentColor)
                            .frame(width: 34, height: 34)
                            .background(cat.accentColor.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cat.title)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                            Text("离线精选 \(total) 题 · 已掌握 \(mastered) 题")
                                .font(.system(size: 11))
                                .foregroundStyle(CockpitTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                    .cockpitCard(cornerRadius: 13, padding: 11)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 17, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(CockpitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(CockpitTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Launch Live or Offline Riding Quiz

    private func launchDynamicQuiz(
        title: String,
        subtitle: String,
        category: ArchitectCategory? = nil,
        moduleNameOverride: String? = nil,
        subtopicPrefix: String? = nil,
        keyword: String? = nil,
        onlyWrong: Bool = false
    ) {
        let count = max(5, ble.settings.questionsPerSegment)
        Task {
            let result = await questionBank.fetchQuizQuestions(
                baseURL: ble.settings.shanganzhiServerURL,
                useRemote: ble.settings.useRemoteQuestionBank,
                category: category,
                moduleNameOverride: moduleNameOverride,
                subtopicPrefix: subtopicPrefix,
                sourceType: questionBank.selectedSourceType,
                onlyWrong: onlyWrong,
                keyword: keyword,
                count: count
            )
            guard !result.questions.isEmpty else { return }
            activeQuizSession = QuizRunSession(
                title: title,
                subtitle: subtitle,
                questions: result.questions,
                sourceCourseId: nil,
                sourceSegmentId: nil,
                hasNextVideoSegment: false,
                usedRemoteBank: result.usedRemote,
                retryCategory: category,
                retryModuleName: moduleNameOverride,
                retrySubtopicPrefix: subtopicPrefix,
                retryKeyword: keyword,
                retryOnlyWrong: onlyWrong
            )
            selectedTab = 0
        }
    }
}
