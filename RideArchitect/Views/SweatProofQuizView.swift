import SwiftUI

struct QuizRunSession: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String
    let questions: [ExamQuestion]
    let sourceCourseId: UUID?
    let sourceSegmentId: UUID?
    let hasNextVideoSegment: Bool
    let usedRemoteBank: Bool
    let retryCategory: ArchitectCategory?
    let retryModuleName: String?
    let retrySubtopicPrefix: String?
    let retryKeyword: String?
    let retryOnlyWrong: Bool

    init(
        title: String,
        subtitle: String,
        questions: [ExamQuestion],
        sourceCourseId: UUID? = nil,
        sourceSegmentId: UUID? = nil,
        hasNextVideoSegment: Bool = false,
        usedRemoteBank: Bool = false,
        retryCategory: ArchitectCategory? = nil,
        retryModuleName: String? = nil,
        retrySubtopicPrefix: String? = nil,
        retryKeyword: String? = nil,
        retryOnlyWrong: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.questions = questions
        self.sourceCourseId = sourceCourseId
        self.sourceSegmentId = sourceSegmentId
        self.hasNextVideoSegment = hasNextVideoSegment
        self.usedRemoteBank = usedRemoteBank
        self.retryCategory = retryCategory
        self.retryModuleName = retryModuleName
        self.retrySubtopicPrefix = retrySubtopicPrefix
        self.retryKeyword = retryKeyword
        self.retryOnlyWrong = retryOnlyWrong
    }
}

struct SweatProofQuizView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var questionBank: QuestionBankStore

    let session: QuizRunSession
    var onRecordScore: ((Int, Int) -> Void)?
    var onFinishAndNextSegment: (() -> Void)?
    var onRetryMoreQuestions: (() -> Void)?
    var onCloseQuiz: () -> Void

    @State private var currentIndex: Int = 0
    @State private var selectedOptionIndex: Int? = nil
    @State private var correctCount: Int = 0
    @State private var isFinished: Bool = false
    @State private var questionStartTime: Date = Date()
    @State private var isMaterialExpanded: Bool = true
    @State private var bookmarkedIds: Set<String> = []

    private var currentQuestion: ExamQuestion? {
        guard currentIndex >= 0, currentIndex < session.questions.count else { return nil }
        return session.questions[currentIndex]
    }

    var body: some View {
        Group {
            if isFinished {
                summaryView
            } else if let question = currentQuestion {
                activeQuestionView(question)
            } else {
                emptyQuestionsView
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
        .onAppear {
            questionStartTime = Date()
            bookmarkedIds = Set(session.questions.filter { $0.inMistakes }.map { $0.id })
        }
    }

    // MARK: - Active Question View

    private func activeQuestionView(_ question: ExamQuestion) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                // Header Row
                HStack(spacing: 6) {
                    Text(question.displayCategoryBadge)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(question.category.accentColor)
                        .clipShape(Capsule())
                        .lineLimit(1)

                    Text(question.isRemote ? "上岸志同步" : "离线题库")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(question.isRemote ? CockpitTheme.accentGreen : CockpitTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background((question.isRemote ? CockpitTheme.accentGreen : CockpitTheme.textSecondary).opacity(0.15))
                        .clipShape(Capsule())

                    Spacer()

                    Text("\(currentIndex + 1)/\(session.questions.count)")
                        .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(CockpitTheme.accentCyan)

                    if question.isRemote {
                        let isMarked = bookmarkedIds.contains(question.id)
                        Button {
                            Task {
                                let target = !isMarked
                                let ok = await questionBank.toggleRemoteBookmark(
                                    question: question,
                                    bookmarked: target,
                                    serverURL: ble.settings.shanganzhiServerURL
                                )
                                if ok {
                                    if target { bookmarkedIds.insert(question.id) }
                                    else { bookmarkedIds.remove(question.id) }
                                }
                            }
                        } label: {
                            Image(systemName: isMarked ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 16))
                                .foregroundStyle(isMarked ? CockpitTheme.accentAmber : CockpitTheme.textSecondary)
                        }
                    }

                    Button(action: onCloseQuiz) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                }

                // Meta tags (Source / Year)
                if let src = question.sourceLabel, !src.isEmpty {
                    HStack(spacing: 6) {
                        Text(src)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CockpitTheme.textSecondary)
                            .lineLimit(1)
                        if let yr = question.year {
                            Text("· \(yr)年")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CockpitTheme.accentCyan)
                        }
                    }
                }

                // Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(question.category.accentColor)
                            .frame(width: geo.size.width * CGFloat(currentIndex + 1) / CGFloat(max(1, session.questions.count)))
                    }
                }
                .frame(height: 5)

                // Optional Collapsible Material Context
                if let material = question.material, !material.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                isMaterialExpanded.toggle()
                            }
                        } label: {
                            HStack {
                                Label("案例材料", systemImage: "doc.plaintext")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(CockpitTheme.accentAmber)
                                Spacer()
                                Image(systemName: isMaterialExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(CockpitTheme.textSecondary)
                            }
                        }
                        if isMaterialExpanded {
                            Text(material)
                                .font(.system(size: 13.5))
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineSpacing(3)
                        }
                    }
                    .padding(10)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                // Question Stem
                Text(question.stem)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)

                // Optional Stem Images (Architecture Diagrams / Formulas)
                if !question.stemImages.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(question.stemImages, id: \.self) { urlStr in
                            if let url = URL(string: urlStr) {
                                AsyncImage(url: url) { phase in
                                    switch phase {
                                    case .success(let img):
                                        img
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxHeight: 220)
                                            .padding(6)
                                            .background(Color.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    case .failure:
                                        Text("配图加载失败")
                                            .font(.caption)
                                            .foregroundStyle(CockpitTheme.textSecondary)
                                    default:
                                        ProgressView().tint(CockpitTheme.accentCyan)
                                    }
                                }
                            }
                        }
                    }
                }

                // Sweat-Proof Large Option Buttons (A / B / C / D)
                VStack(spacing: 10) {
                    ForEach(Array(question.options.enumerated()), id: \.offset) { idx, optionText in
                        let imgURL = idx < question.optionImages.count ? question.optionImages[idx] : nil
                        optionButton(question: question, index: idx, text: optionText, imageURL: imgURL)
                    }
                }

                // Instant Structured Explanation & Next Action
                if let picked = selectedOptionIndex {
                    let isRight = (picked == question.correctIndex)
                    explanationCard(question: question, isRight: isRight)

                    Button {
                        advanceQuestion()
                    } label: {
                        HStack(spacing: 8) {
                            Text(currentIndex + 1 < session.questions.count ? "下一题" : "查看本节战报")
                            Image(systemName: "arrow.right.circle.fill")
                        }
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(CockpitTheme.accentCyan)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func explanationCard(question: ExamQuestion, isRight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: isRight ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(isRight ? CockpitTheme.accentGreen : CockpitTheme.accentRed)
                Text(isRight ? correctFeedbackText : wrongFeedbackText)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(isRight ? CockpitTheme.accentGreen : CockpitTheme.accentRed)
            }

            if let fastest = question.fastestShortcut, !fastest.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("⚡ 最快解法")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(CockpitTheme.accentAmber)
                    Text(fastest)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.white)
                        .lineSpacing(3)
                }
            }

            if let model = question.analysisModel, !model.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("🧭 审题模型")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(CockpitTheme.accentCyan)
                    Text(model)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineSpacing(3)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("📖 考点解析")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(CockpitTheme.accentGreen)
                Text(question.explanation)
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !question.pitfalls.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("⚠️ 易错避坑")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(CockpitTheme.accentRed)
                    ForEach(question.pitfalls, id: \.self) { pit in
                        Text("• \(pit)")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.white.opacity(0.88))
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((isRight ? CockpitTheme.accentGreen : CockpitTheme.accentRed).opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke((isRight ? CockpitTheme.accentGreen : CockpitTheme.accentRed).opacity(0.45), lineWidth: 1)
        )
    }

    private var correctFeedbackText: String {
        if ble.rewardState.isActive {
            return ble.rewardState.message
        }
        if ble.settings.rewardEnabled && ble.correctStreak > 0 {
            return "回答正确！已连对 \(ble.correctStreak)/\(ble.settings.rewardStreakRequired) 题"
        }
        return "回答正确！保持节奏继续踩踏"
    }

    private var wrongFeedbackText: String {
        if ble.settings.penaltyEnabled && (ble.isTrainerConnected || ble.isSimulationMode) {
            if ble.controlMode == .erg {
                return "答错了！智骑 X2Max 已加阻 +\(ble.settings.penaltyWattsDelta)W"
            } else {
                return String(format: "答错了！模拟爬坡 +%.1f%%", ble.settings.penaltyGradeDelta)
            }
        }
        return session.usedRemoteBank ? "回答错误，已自动同步至上岸志错题本" : "回答错误，已自动加入架构错题本"
    }

    private func optionButton(question: ExamQuestion, index: Int, text: String, imageURL: String?) -> some View {
        let letter = index < question.optionLetters.count ? question.optionLetters[index] : "\(index + 1)"
        let hasAnswered = (selectedOptionIndex != nil)
        let isSelected = (selectedOptionIndex == index)
        let isCorrectOption = (index == question.correctIndex)

        let bgColor: Color = {
            guard hasAnswered else { return CockpitTheme.surfaceElevated }
            if isCorrectOption { return CockpitTheme.accentGreen.opacity(0.22) }
            if isSelected { return CockpitTheme.accentRed.opacity(0.24) }
            return CockpitTheme.surfaceElevated.opacity(0.55)
        }()

        let borderColor: Color = {
            guard hasAnswered else { return Color.white.opacity(0.12) }
            if isCorrectOption { return CockpitTheme.accentGreen }
            if isSelected { return CockpitTheme.accentRed }
            return Color.white.opacity(0.06)
        }()

        let badgeColor: Color = {
            guard hasAnswered else { return CockpitTheme.accentCyan }
            if isCorrectOption { return CockpitTheme.accentGreen }
            if isSelected { return CockpitTheme.accentRed }
            return CockpitTheme.textSecondary
        }()

        return Button {
            guard selectedOptionIndex == nil else { return }
            selectedOptionIndex = index
            let isCorrect = (index == question.correctIndex)
            let elapsed = max(1, Int(Date().timeIntervalSince(questionStartTime)))
            if isCorrect {
                correctCount += 1
                ble.handleCorrectAnswerReward()
            } else {
                bookmarkedIds.insert(question.id)
                ble.triggerWrongAnswerPenalty()
            }
            questionBank.recordAnswer(
                question: question,
                selectedLetter: letter,
                isCorrect: isCorrect,
                timeSpentSec: elapsed,
                serverURL: ble.settings.shanganzhiServerURL,
                useRemote: ble.settings.useRemoteQuestionBank
            )
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Text(letter)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
                    .frame(width: 32, height: 32)
                    .background(badgeColor)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 6) {
                    if let imgStr = imageURL, let url = URL(string: imgStr) {
                        AsyncImage(url: url) { phase in
                            if case .success(let img) = phase {
                                img.resizable().scaledToFit()
                                    .frame(maxHeight: 110)
                                    .padding(4)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    Text(text)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if hasAnswered && isCorrectOption {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(CockpitTheme.accentGreen)
                } else if hasAnswered && isSelected && !isCorrectOption {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(CockpitTheme.accentRed)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(bgColor)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(borderColor, lineWidth: hasAnswered && (isCorrectOption || isSelected) ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func advanceQuestion() {
        if currentIndex + 1 < session.questions.count {
            currentIndex += 1
            selectedOptionIndex = nil
            questionStartTime = Date()
            isMaterialExpanded = true
        } else {
            isFinished = true
            questionBank.recordSessionCompleted(
                serverURL: ble.settings.shanganzhiServerURL,
                useRemote: ble.settings.useRemoteQuestionBank
            )
            onRecordScore?(correctCount, session.questions.count)
        }
    }

    // MARK: - Session Summary View

    private var summaryView: some View {
        let total = max(1, session.questions.count)
        let accuracy = Int((Double(correctCount) / Double(total) * 100).rounded())

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 16) {
                Image(systemName: accuracy >= 75 ? "trophy.fill" : "flame.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(accuracy >= 75 ? CockpitTheme.accentAmber : CockpitTheme.accentCyan)

                VStack(spacing: 4) {
                    Text("本轮架构刷题完成！")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(.white)
                    Text(session.subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    if session.usedRemoteBank {
                        Text("作答进度与错题已实时同步至上岸志")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(CockpitTheme.accentGreen)
                    }
                }

                HStack(spacing: 12) {
                    statPill(title: "答对题数", value: "\(correctCount)/\(total)", color: CockpitTheme.accentGreen)
                    statPill(title: "正确率", value: "\(accuracy)%", color: CockpitTheme.accentCyan)
                    statPill(title: "当前功率", value: "\(ble.telemetry.instantaneousPower)W", color: ble.currentPowerZone.color)
                }

                VStack(spacing: 10) {
                    if session.hasNextVideoSegment, let onNext = onFinishAndNextSegment {
                        Button(action: onNext) {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                Text("继续播放下一节短视频")
                            }
                            .font(.system(size: 17, weight: .heavy))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(CockpitTheme.accentGreen)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    if let onRetry = onRetryMoreQuestions {
                        Button(action: onRetry) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.clockwise")
                                Text("趁热打铁 · 再刷一组新题")
                            }
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(CockpitTheme.surfaceElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }

                    Button(action: onCloseQuiz) {
                        Text("返回学习界面")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CockpitTheme.textSecondary)
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var emptyQuestionsView: some View {
        VStack(spacing: 12) {
            Text("暂无匹配题目")
                .font(.headline)
                .foregroundStyle(.white)
            Button("返回", action: onCloseQuiz)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
    }

    private func statPill(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CockpitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(CockpitTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
