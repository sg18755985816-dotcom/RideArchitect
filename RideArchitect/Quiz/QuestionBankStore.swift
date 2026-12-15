import Foundation
import Combine

@MainActor
final class QuestionBankStore: ObservableObject, QuizQuestionProvider {

    @Published private(set) var allQuestions: [ExamQuestion] = []
    @Published var progress: QuizUserProgress = QuizUserProgress()

    private var progressURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("quiz_progress_v1.json")
    }

    init() {
        loadBundledQuestions()
        loadProgress()
    }

    // MARK: - Loading & Persistence

    private func loadBundledQuestions() {
        guard let url = Bundle.main.url(forResource: "architect_questions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([ExamQuestion].self, from: data) else {
            allQuestions = []
            return
        }
        allQuestions = decoded
    }

    private func loadProgress() {
        guard FileManager.default.fileExists(atPath: progressURL.path),
              let data = try? Data(contentsOf: progressURL),
              let decoded = try? JSONDecoder().decode(QuizUserProgress.self, from: data) else {
            return
        }
        progress = decoded
    }

    private func saveProgress() {
        if let data = try? JSONEncoder().encode(progress) {
            try? data.write(to: progressURL, options: .atomic)
        }
    }

    // MARK: - Smart Question Selection (Prioritize Wrong & Unseen Questions)

    func questions(for category: ArchitectCategory, count: Int) -> [ExamQuestion] {
        let pool = allQuestions.filter { $0.category == category }
        return prioritizeAndPick(from: pool, count: count)
    }

    func randomMixedQuestions(count: Int) -> [ExamQuestion] {
        return prioritizeAndPick(from: allQuestions, count: count)
    }

    func wrongBookQuestions(limit: Int = 10) -> [ExamQuestion] {
        let wrongIds = progress.wrongQuestionIds
        let pool = allQuestions.filter { wrongIds.contains($0.id) }.shuffled()
        return Array(pool.prefix(limit))
    }

    private func prioritizeAndPick(from pool: [ExamQuestion], count: Int) -> [ExamQuestion] {
        guard !pool.isEmpty else { return [] }
        let safeCount = max(1, min(count, pool.count))

        // Priority 1: Marked wrong, Priority 2: Never attempted, Priority 3: Attempted before
        let wrong = pool.filter { progress.statsByQuestionId[$0.id]?.isMarkedWrong == true }.shuffled()
        let unseen = pool.filter { (progress.statsByQuestionId[$0.id]?.attempts ?? 0) == 0 }.shuffled()
        let seenCorrect = pool.filter {
            let stat = progress.statsByQuestionId[$0.id]
            return (stat?.attempts ?? 0) > 0 && stat?.isMarkedWrong != true
        }.shuffled()

        let ordered = wrong + unseen + seenCorrect
        return Array(ordered.prefix(safeCount))
    }

    // MARK: - Recording Answers & Analytics

    func recordAnswer(questionId: String, isCorrect: Bool) {
        var stat = progress.statsByQuestionId[questionId] ?? QuestionStat()
        stat.attempts += 1
        if isCorrect {
            stat.correctCount += 1
            stat.isMarkedWrong = false
        } else {
            stat.isMarkedWrong = true
        }
        stat.lastAnsweredAt = Date()
        progress.statsByQuestionId[questionId] = stat
        saveProgress()
    }

    func recordSessionCompleted() {
        progress.totalSessionsCompleted += 1
        saveProgress()
    }

    func resetAllProgress() {
        progress = QuizUserProgress()
        saveProgress()
    }

    func questionCount(for category: ArchitectCategory) -> Int {
        allQuestions.filter { $0.category == category }.count
    }

    func masteredCount(for category: ArchitectCategory) -> Int {
        allQuestions.filter { q in
            guard q.category == category,
                  let stat = progress.statsByQuestionId[q.id] else { return false }
            return stat.correctCount > 0 && !stat.isMarkedWrong
        }.count
    }

    func wrongCount(for category: ArchitectCategory) -> Int {
        allQuestions.filter { q in
            q.category == category && progress.statsByQuestionId[q.id]?.isMarkedWrong == true
        }.count
    }
}
