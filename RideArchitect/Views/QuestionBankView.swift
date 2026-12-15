import SwiftUI

struct QuestionBankView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var questionBank: QuestionBankStore

    @Binding var selectedTab: Int
    @Binding var activeQuizSession: QuizRunSession?

    @State private var showResetConfirm: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                CockpitTheme.background.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        readinessStatsCard
                        quickRidingPracticeRow

                        VStack(alignment: .leading, spacing: 10) {
                            Text("软考高级·系统架构设计师 9 大知识域")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(CockpitTheme.textSecondary)

                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(ArchitectCategory.allCases) { category in
                                    categoryCard(category)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("软考架构师题库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("重置进度") {
                        showResetConfirm = true
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                }
            }
            .confirmationDialog("确定清空所有刷题记录与错题本？", isPresented: $showResetConfirm, titleVisibility: .visible) {
                Button("清空重置", role: .destructive) {
                    questionBank.resetAllProgress()
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    // MARK: - Overall Exam Readiness Stats

    private var readinessStatsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("备考进度总览")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white)
                    Text("内置 \(questionBank.allQuestions.count) 道高频真题考点 · 支持边骑边刷防汗大按钮")
                        .font(.system(size: 11.5))
                        .foregroundStyle(CockpitTheme.textSecondary)
                }
                Spacer()
            }

            HStack(spacing: 10) {
                statTile(title: "累计作答", value: "\(questionBank.progress.totalAnswered)", color: CockpitTheme.accentCyan)
                statTile(title: "综合正确率", value: "\(questionBank.progress.accuracyPercent)%", color: CockpitTheme.accentGreen)
                statTile(title: "待攻克错题", value: "\(questionBank.progress.wrongQuestionIds.count)", color: CockpitTheme.accentRed)
            }
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private func statTile(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CockpitTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(CockpitTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Quick Launch Standalone Riding Quiz

    private var quickRidingPracticeRow: some View {
        HStack(spacing: 10) {
            Button {
                let qs = questionBank.randomMixedQuestions(count: max(5, ble.settings.questionsPerSegment))
                launchQuiz(title: "全科综合刷题骑行", subtitle: "全科随机抽题 · 错题优先", questions: qs)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "shuffle.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.black)
                    Text("全科随机骑行刷")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.black)
                    Text("智能抽 \(max(5, ble.settings.questionsPerSegment)) 题")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.75))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(CockpitTheme.accentCyan)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            Button {
                let wrongQs = questionBank.wrongBookQuestions(limit: 10)
                guard !wrongQs.isEmpty else { return }
                launchQuiz(title: "架构错题攻坚战", subtitle: "专项消灭错题本 · 答对自动移出", questions: wrongQs)
            } label: {
                let wrongCount = questionBank.progress.wrongQuestionIds.count
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "flame.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(wrongCount > 0 ? .white : CockpitTheme.textSecondary)
                    Text("错题本攻坚")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(wrongCount > 0 ? .white : CockpitTheme.textSecondary)
                    Text(wrongCount > 0 ? "共 \(wrongCount) 道错题" : "目前零错题！")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(wrongCount > 0 ? .white.opacity(0.85) : CockpitTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(wrongCount > 0 ? CockpitTheme.accentRed : CockpitTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .disabled(questionBank.progress.wrongQuestionIds.isEmpty)
        }
    }

    // MARK: - Domain Card

    private func categoryCard(_ category: ArchitectCategory) -> some View {
        let total = questionBank.questionCount(for: category)
        let mastered = questionBank.masteredCount(for: category)
        let wrong = questionBank.wrongCount(for: category)
        let ratio = total > 0 ? Double(mastered) / Double(total) : 0

        return Button {
            let qs = questionBank.questions(for: category, count: min(total, max(4, ble.settings.questionsPerSegment)))
            launchQuiz(title: category.title, subtitle: "专项强化 · \(category.title)", questions: qs)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: category.iconName)
                        .font(.system(size: 20))
                        .foregroundStyle(category.accentColor)
                    Spacer()
                    if wrong > 0 {
                        Text("\(wrong)错")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CockpitTheme.accentRed)
                            .clipShape(Capsule())
                    }
                }

                Text(category.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 2)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("已掌握 \(mastered)/\(total)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(CockpitTheme.textSecondary)
                        Spacer()
                        Text("\(Int((ratio * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(category.accentColor)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.10))
                            Capsule()
                                .fill(category.accentColor)
                                .frame(width: geo.size.width * ratio)
                        }
                    }
                    .frame(height: 4)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
            .cockpitCard(cornerRadius: 14, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func launchQuiz(title: String, subtitle: String, questions: [ExamQuestion]) {
        guard !questions.isEmpty else { return }
        activeQuizSession = QuizRunSession(
            title: title,
            subtitle: subtitle,
            questions: questions,
            sourceCourseId: nil,
            sourceSegmentId: nil,
            hasNextVideoSegment: false
        )
        selectedTab = 0
    }
}
