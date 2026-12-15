import Foundation
import Combine

@MainActor
final class QuestionBankStore: ObservableObject, QuizQuestionProvider {

    // MARK: - Local Offline Bank & Progress

    @Published private(set) var allQuestions: [ExamQuestion] = []
    @Published var progress: QuizUserProgress = QuizUserProgress()

    // MARK: - Remote ShangAnZhi Live Bank State

    @Published var remoteChaptersResponse: RemoteArchitectChaptersResponse? = nil
    @Published var isLoadingRemote: Bool = false
    @Published var isFetchingQuiz: Bool = false
    @Published var remoteConnectionStatus: String = "未检测"
    @Published var isRemoteConnected: Bool = false
    @Published var needsPasswordUnlock: Bool = false
    @Published var lastRemoteError: String? = nil
    @Published var selectedSourceType: RemoteQuestionSourceType = .all

    private let api = ShangAnZhiAPIClient()

    private var progressURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("quiz_progress_v1.json")
    }

    init() {
        loadBundledQuestions()
        loadProgress()
    }

    // MARK: - Offline Loading & Persistence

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

    // MARK: - Remote ShangAnZhi Server Lifecycle

    func testAndRefreshRemote(baseURL: String, useRemote: Bool) async {
        guard useRemote else {
            isRemoteConnected = false
            needsPasswordUnlock = false
            remoteConnectionStatus = "已切换为离线内置题库"
            return
        }

        isLoadingRemote = true
        lastRemoteError = nil
        defer { isLoadingRemote = false }

        do {
            let start = Date()
            let auth = try? await api.fetchAuthStatus(baseURL: baseURL)
            if auth?.password_enabled == true && auth?.authorized != true {
                needsPasswordUnlock = true
                isRemoteConnected = false
                remoteConnectionStatus = "需要输入上岸志访问口令"
                return
            }

            let chapters = try await api.fetchArchitectChapters(baseURL: baseURL)
            let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
            remoteChaptersResponse = chapters
            isRemoteConnected = true
            needsPasswordUnlock = false
            remoteConnectionStatus = "已连接上岸志（\(latencyMs)ms · 架构师共 \(chapters.summary.total_questions) 题）"
        } catch let err as ShangAnZhiAPIError {
            if case .unauthorized = err {
                needsPasswordUnlock = true
                isRemoteConnected = false
                remoteConnectionStatus = "需要输入访问口令解锁"
                lastRemoteError = err.localizedDescription
            } else {
                isRemoteConnected = false
                remoteConnectionStatus = "未连接（自动使用离线题库）"
                lastRemoteError = err.localizedDescription
            }
        } catch {
            isRemoteConnected = false
            remoteConnectionStatus = "未连接（自动使用离线题库）"
            lastRemoteError = error.localizedDescription
        }
    }

    func unlockRemoteServer(baseURL: String, password: String) async -> Bool {
        isLoadingRemote = true
        lastRemoteError = nil
        defer { isLoadingRemote = false }

        do {
            try await api.login(baseURL: baseURL, password: password)
            needsPasswordUnlock = false
            await testAndRefreshRemote(baseURL: baseURL, useRemote: true)
            return isRemoteConnected
        } catch {
            lastRemoteError = error.localizedDescription
            return false
        }
    }

    // MARK: - Smart Hybrid Quiz Fetching (Remote ShangAnZhi First -> Offline Fallback)

    func fetchQuizQuestions(
        baseURL: String,
        useRemote: Bool,
        category: ArchitectCategory? = nil,
        moduleNameOverride: String? = nil,
        subtopicPrefix: String? = nil,
        sourceType: RemoteQuestionSourceType? = nil,
        onlyWrong: Bool = false,
        keyword: String? = nil,
        count: Int,
        excludeRemoteIds: [Int] = []
    ) async -> (questions: [ExamQuestion], usedRemote: Bool) {
        if useRemote {
            isFetchingQuiz = true
            defer { isFetchingQuiz = false }

            let effectiveModule = moduleNameOverride ?? category?.apiModuleName
            let effectiveSource = sourceType ?? selectedSourceType

            do {
                let remoteQs = try await api.fetchArchitectQuestions(
                    baseURL: baseURL,
                    module: effectiveModule,
                    subtopicPrefix: subtopicPrefix,
                    sourceType: effectiveSource,
                    onlyWrong: onlyWrong,
                    unattemptedFirst: !onlyWrong,
                    keyword: keyword,
                    limit: count,
                    excludeIds: excludeRemoteIds
                )
                if !remoteQs.isEmpty {
                    isRemoteConnected = true
                    needsPasswordUnlock = false
                    lastRemoteError = nil
                    return (remoteQs, true)
                }
                // If custom keyword returned 0 results, retry with chapter module only
                if let kw = keyword, !kw.isEmpty, let mod = effectiveModule {
                    let fallbackChapterQs = try await api.fetchArchitectQuestions(
                        baseURL: baseURL,
                        module: mod,
                        sourceType: effectiveSource,
                        onlyWrong: onlyWrong,
                        unattemptedFirst: true,
                        keyword: nil,
                        limit: count,
                        excludeIds: excludeRemoteIds
                    )
                    if !fallbackChapterQs.isEmpty {
                        return (fallbackChapterQs, true)
                    }
                }
            } catch let err as ShangAnZhiAPIError {
                if case .unauthorized = err {
                    needsPasswordUnlock = true
                }
                lastRemoteError = err.localizedDescription
            } catch {
                lastRemoteError = error.localizedDescription
            }
        }

        // Offline Fallback
        let offline: [ExamQuestion]
        if onlyWrong {
            offline = wrongBookQuestions(limit: count)
        } else if let kw = keyword, !kw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = kw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matched = allQuestions.filter {
                $0.stem.lowercased().contains(trimmed)
                || $0.explanation.lowercased().contains(trimmed)
                || $0.tag.lowercased().contains(trimmed)
            }
            offline = matched.isEmpty
                ? (category.map { questions(for: $0, count: count) } ?? randomMixedQuestions(count: count))
                : prioritizeAndPick(from: matched, count: count)
        } else if let cat = category {
            let catQs = questions(for: cat, count: count)
            offline = catQs.isEmpty ? randomMixedQuestions(count: count) : catQs
        } else {
            offline = randomMixedQuestions(count: count)
        }
        return (offline, false)
    }

    // MARK: - Offline QuizQuestionProvider

    func questions(for category: ArchitectCategory, count: Int) -> [ExamQuestion] {
        let pool = allQuestions.filter { $0.category == category }
        return prioritizeAndPick(from: pool, count: count)
    }

    func randomMixedQuestions(count: Int) -> [ExamQuestion] {
        prioritizeAndPick(from: allQuestions, count: count)
    }

    func wrongBookQuestions(limit: Int = 10) -> [ExamQuestion] {
        let wrongIds = progress.wrongQuestionIds
        let pool = allQuestions.filter { wrongIds.contains($0.id) }.shuffled()
        return Array(pool.prefix(limit))
    }

    private func prioritizeAndPick(from pool: [ExamQuestion], count: Int) -> [ExamQuestion] {
        guard !pool.isEmpty else { return [] }
        let safeCount = max(1, min(count, pool.count))

        let wrong = pool.filter { progress.statsByQuestionId[$0.id]?.isMarkedWrong == true }.shuffled()
        let unseen = pool.filter { (progress.statsByQuestionId[$0.id]?.attempts ?? 0) == 0 }.shuffled()
        let seenCorrect = pool.filter {
            let stat = progress.statsByQuestionId[$0.id]
            return (stat?.attempts ?? 0) > 0 && stat?.isMarkedWrong != true
        }.shuffled()

        let ordered = wrong + unseen + seenCorrect
        return Array(ordered.prefix(safeCount))
    }

    // MARK: - Answer Recording + Real-time Two-Way Sync Back to ShangAnZhi

    func recordAnswer(
        question: ExamQuestion,
        selectedLetter: String,
        isCorrect: Bool,
        timeSpentSec: Int,
        serverURL: String,
        useRemote: Bool
    ) {
        var stat = progress.statsByQuestionId[question.id] ?? QuestionStat()
        stat.attempts += 1
        if isCorrect {
            stat.correctCount += 1
            stat.isMarkedWrong = false
        } else {
            stat.isMarkedWrong = true
        }
        stat.lastAnsweredAt = Date()
        progress.statsByQuestionId[question.id] = stat
        saveProgress()

        // Sync back to ShangAnZhi server if this question came from remote bank
        if useRemote, let remoteId = question.remoteId {
            Task {
                try? await api.submitAnswer(
                    baseURL: serverURL,
                    questionId: remoteId,
                    selectedLetter: selectedLetter,
                    timeSpentSec: timeSpentSec
                )
            }
        }
    }

    func toggleRemoteBookmark(question: ExamQuestion, bookmarked: Bool, serverURL: String) async -> Bool {
        guard let remoteId = question.remoteId else { return false }
        do {
            try await api.setMistakeBookmark(baseURL: serverURL, questionId: remoteId, bookmarked: bookmarked)
            return true
        } catch {
            lastRemoteError = error.localizedDescription
            return false
        }
    }

    func recordSessionCompleted(serverURL: String, useRemote: Bool) {
        progress.totalSessionsCompleted += 1
        saveProgress()
        if useRemote && isRemoteConnected {
            Task {
                await testAndRefreshRemote(baseURL: serverURL, useRemote: true)
            }
        }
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
