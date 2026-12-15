import Foundation

// MARK: - ShangAnZhi API Error

enum ShangAnZhiAPIError: LocalizedError {
    case invalidURL
    case unauthorized
    case serverError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "服务器地址格式无效，请检查设置"
        case .unauthorized: return "服务器已开启访问口令，请先输入口令解锁"
        case .serverError(let msg): return msg
        case .networkError(let msg): return "连接上岸志服务器失败：\(msg)"
        }
    }
}

// MARK: - Remote DTOs Matching shanganzhi-web /api/*

struct RemoteHealthResponse: Decodable {
    let status: String?
    let questions: Int?
}

struct RemoteAuthStatusResponse: Decodable {
    let password_enabled: Bool?
    let authorized: Bool?
}

struct RemoteArchitectSummary: Decodable, Equatable {
    let today_done: Int
    let total_attempted: Int
    let total_questions: Int
    let overall_accuracy: Int?
    let due_mistakes: Int
    let active_mistakes: Int
    let real_count: Int
    let mock_count: Int

    enum CodingKeys: String, CodingKey {
        case today_done, total_attempted, total_questions, overall_accuracy
        case due_mistakes, active_mistakes, real_count, mock_count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        today_done = try c.decodeIfPresent(Int.self, forKey: .today_done) ?? 0
        total_attempted = try c.decodeIfPresent(Int.self, forKey: .total_attempted) ?? 0
        total_questions = try c.decodeIfPresent(Int.self, forKey: .total_questions) ?? 0
        if let intAcc = try? c.decodeIfPresent(Int.self, forKey: .overall_accuracy) {
            overall_accuracy = intAcc
        } else if let dblAcc = try? c.decodeIfPresent(Double.self, forKey: .overall_accuracy) {
            overall_accuracy = Int(dblAcc.rounded())
        } else {
            overall_accuracy = nil
        }
        due_mistakes = try c.decodeIfPresent(Int.self, forKey: .due_mistakes) ?? 0
        active_mistakes = try c.decodeIfPresent(Int.self, forKey: .active_mistakes) ?? 0
        real_count = try c.decodeIfPresent(Int.self, forKey: .real_count) ?? 0
        mock_count = try c.decodeIfPresent(Int.self, forKey: .mock_count) ?? 0
    }
}

struct RemoteArchitectSubtopic: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let total: Int
    let attempted: Int
    let accuracy: Int?
    let wrong_active: Int

    enum CodingKeys: String, CodingKey {
        case id, name, total, attempted, accuracy, wrong_active
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let strId = try? c.decode(String.self, forKey: .id) {
            id = strId
        } else if let intId = try? c.decode(Int.self, forKey: .id) {
            id = String(intId)
        } else {
            id = UUID().uuidString
        }
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        attempted = try c.decodeIfPresent(Int.self, forKey: .attempted) ?? 0
        if let intAcc = try? c.decodeIfPresent(Int.self, forKey: .accuracy) {
            accuracy = intAcc
        } else if let dblAcc = try? c.decodeIfPresent(Double.self, forKey: .accuracy) {
            accuracy = Int(dblAcc.rounded())
        } else {
            accuracy = nil
        }
        wrong_active = try c.decodeIfPresent(Int.self, forKey: .wrong_active) ?? 0
    }
}

struct RemoteArchitectChapter: Decodable, Identifiable, Equatable {
    let id: String
    let code: String
    let order: Int
    let name: String
    let full_name: String
    let subtitle: String
    let total: Int
    let real_count: Int
    let mock_count: Int
    let attempted: Int
    let accuracy: Int?
    let wrong_active: Int
    let recommended_sec: Int
    let subtopics: [RemoteArchitectSubtopic]

    func count(for sourceType: RemoteQuestionSourceType) -> Int {
        switch sourceType {
        case .all: return total
        case .real: return real_count
        case .mock: return mock_count
        }
    }

    var mappedCategory: ArchitectCategory {
        ArchitectCategory.fromModuleName(full_name)
    }

    enum CodingKeys: String, CodingKey {
        case id, code, order, name, full_name, subtitle
        case total, real_count, mock_count, attempted, accuracy
        case wrong_active, recommended_sec, subtopics
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let strId = try? c.decode(String.self, forKey: .id) {
            id = strId
        } else if let intId = try? c.decode(Int.self, forKey: .id) {
            id = String(intId)
        } else {
            id = UUID().uuidString
        }
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? String(format: "%02d", order)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        full_name = try c.decodeIfPresent(String.self, forKey: .full_name) ?? name
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        real_count = try c.decodeIfPresent(Int.self, forKey: .real_count) ?? 0
        mock_count = try c.decodeIfPresent(Int.self, forKey: .mock_count) ?? 0
        attempted = try c.decodeIfPresent(Int.self, forKey: .attempted) ?? 0
        if let intAcc = try? c.decodeIfPresent(Int.self, forKey: .accuracy) {
            accuracy = intAcc
        } else if let dblAcc = try? c.decodeIfPresent(Double.self, forKey: .accuracy) {
            accuracy = Int(dblAcc.rounded())
        } else {
            accuracy = nil
        }
        wrong_active = try c.decodeIfPresent(Int.self, forKey: .wrong_active) ?? 0
        recommended_sec = try c.decodeIfPresent(Int.self, forKey: .recommended_sec) ?? 60
        subtopics = try c.decodeIfPresent([RemoteArchitectSubtopic].self, forKey: .subtopics) ?? []
    }
}

struct RemoteYearFacet: Decodable, Equatable {
    let year: Int
    let count: Int
}

struct RemoteArchitectChaptersResponse: Decodable, Equatable {
    let summary: RemoteArchitectSummary
    let chapters: [RemoteArchitectChapter]
    let years: [RemoteYearFacet]?
}

struct RemoteQuestionsResponse: Decodable {
    let questions: [RemoteQuestionDTO]
}

struct RemoteQuestionDTO: Decodable {
    let id: Int
    let module: String?
    let subtopic: String?
    let material: String?
    let stem: String
    let options: [String]
    let answer: String
    let analysis: String?
    let shortcut: String?
    let pitfalls: String?
    let paper: String?
    let source: String?
    let year: Int?
    let recommended_sec: Int?
    let in_mistakes: Bool?
}

// MARK: - Rich HTML / Image / Structured Explanation Parser

enum RichContentParser {

    static func resolveImageURL(_ rawPath: String, baseURL: String) -> String {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        if trimmed.hasPrefix("/") {
            return cleanBase + trimmed
        }
        return cleanBase + "/" + trimmed
    }

    static func extractImageURLs(from raw: String, baseURL: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>"#, options: [.caseInsensitive]) else {
            return []
        }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard m.numberOfRanges >= 2 else { return nil }
            let src = ns.substring(with: m.range(at: 1))
            let resolved = resolveImageURL(src, baseURL: baseURL)
            return resolved.isEmpty ? nil : resolved
        }
    }

    /// Strips basic HTML tags (<p>, <br>, <strong>, <img>, etc.) into crisp plain text suitable for dark cockpit rendering.
    static func plainText(from raw: String) -> String {
        var s = raw
        // Convert line break tags to newlines
        s = s.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)</p\s*>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)</div\s*>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)</li\s*>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?i)<li\b[^>]*>"#, with: "• ", options: .regularExpression)
        // Strip remaining tags
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        // Decode common HTML entities
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'")
        ]
        for (k, v) in entities {
            s = s.replacingOccurrences(of: k, with: v)
        }
        // Strip markdown bold markers for clean display
        s = s.replacingOccurrences(of: "**", with: "")
        // Collapse excessive blank lines
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseShortcut(_ shortcut: String?) -> (fastest: String?, model: String?) {
        guard let raw = shortcut?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (nil, nil)
        }
        let parts = raw.components(separatedBy: "【审题模型】")
        let fastest = plainText(from: parts[0].replacingOccurrences(of: "⚡", with: ""))
        let model = parts.count > 1 ? plainText(from: parts.dropFirst().joined(separator: " ")) : nil
        return (fastest.isEmpty ? nil : fastest, (model?.isEmpty == false) ? model : nil)
    }

    static func parsePitfalls(_ pitfalls: String?) -> [String] {
        guard let raw = pitfalls?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return []
        }
        return raw.components(separatedBy: .newlines)
            .map { line in
                plainText(from: line).replacingOccurrences(of: #"^[-*•·]\s*"#, with: "", options: .regularExpression)
            }
            .filter { !$0.isEmpty }
    }

    static func toExamQuestion(_ dto: RemoteQuestionDTO, baseURL: String) -> ExamQuestion {
        let letters = ["A", "B", "C", "D", "E", "F"]
        let ansUpper = dto.answer.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let correctIdx = letters.firstIndex(of: ansUpper) ?? 0

        let category = ArchitectCategory.fromModuleName(dto.module ?? "")
        let stemImgs = extractImageURLs(from: dto.stem, baseURL: baseURL)
        let stemText = plainText(from: dto.stem)

        let materialText: String? = {
            guard let m = dto.material, !m.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let clean = plainText(from: m)
            return clean.isEmpty ? nil : clean
        }()

        let optImgs: [String?] = dto.options.map { opt in
            extractImageURLs(from: opt, baseURL: baseURL).first
        }
        let cleanOptions: [String] = dto.options.enumerated().map { idx, opt in
            let text = plainText(from: opt)
            if text.isEmpty && optImgs[idx] != nil {
                return "见选项图片 \(letters[min(idx, letters.count - 1)])"
            }
            return text
        }

        let shortcutParsed = parseShortcut(dto.shortcut)
        let pitfallsList = parsePitfalls(dto.pitfalls)
        let cleanAnalysis = plainText(from: dto.analysis ?? "")

        let sourceTag: String = {
            if let paper = dto.paper, !paper.isEmpty { return paper }
            if let src = dto.source, !src.isEmpty { return src }
            if let yr = dto.year { return "\(yr)年真题" }
            return "上岸志架构师题库"
        }()

        return ExamQuestion(
            id: "saz_\(dto.id)",
            remoteId: dto.id,
            category: category,
            moduleName: dto.module,
            subtopic: dto.subtopic,
            material: materialText,
            stem: stemText.isEmpty ? "（请查看题目配图作答）" : stemText,
            stemImages: stemImgs,
            options: cleanOptions,
            optionImages: optImgs,
            correctIndex: max(0, min(max(0, cleanOptions.count - 1), correctIdx)),
            explanation: cleanAnalysis.isEmpty ? "暂无官方解析" : cleanAnalysis,
            fastestShortcut: shortcutParsed.fastest,
            analysisModel: shortcutParsed.model,
            pitfalls: pitfallsList,
            difficulty: 2,
            tag: dto.subtopic ?? sourceTag,
            year: dto.year,
            sourceLabel: sourceTag,
            recommendedSec: dto.recommended_sec,
            inMistakes: dto.in_mistakes ?? false
        )
    }
}

// MARK: - Native URLSession API Client (No CORS Restrictions, Persistent Cookie Auth)

final class ShangAnZhiAPIClient {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        self.session = URLSession(configuration: config)
    }

    private func normalizedBase(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    private func request<T: Decodable>(
        baseURL: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        method: String = "GET",
        jsonBody: [String: Any]? = nil
    ) async throws -> T {
        let base = normalizedBase(baseURL)
        guard !base.isEmpty, var comps = URLComponents(string: base + path) else {
            throw ShangAnZhiAPIError.invalidURL
        }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        guard let url = comps.url else {
            throw ShangAnZhiAPIError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        if let jsonBody {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw ShangAnZhiAPIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ShangAnZhiAPIError.networkError("无效的服务器响应")
        }
        if http.statusCode == 401 {
            throw ShangAnZhiAPIError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = dict["error"] as? String {
                throw ShangAnZhiAPIError.serverError(err)
            }
            throw ShangAnZhiAPIError.serverError("服务器返回错误 (HTTP \(http.statusCode))")
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ShangAnZhiAPIError.serverError("解析响应数据失败：\(error.localizedDescription)")
        }
    }

    private func requestVoid(
        baseURL: String,
        path: String,
        method: String,
        jsonBody: [String: Any]? = nil
    ) async throws {
        let base = normalizedBase(baseURL)
        guard !base.isEmpty, let url = URL(string: base + path) else {
            throw ShangAnZhiAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let jsonBody {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw ShangAnZhiAPIError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw ShangAnZhiAPIError.networkError("无效的服务器响应")
        }
        if http.statusCode == 401 {
            throw ShangAnZhiAPIError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = dict["error"] as? String {
                throw ShangAnZhiAPIError.serverError(err)
            }
            throw ShangAnZhiAPIError.serverError("请求失败 (HTTP \(http.statusCode))")
        }
    }

    // MARK: - Public Endpoints

    func checkHealth(baseURL: String) async throws -> RemoteHealthResponse {
        try await request(baseURL: baseURL, path: "/api/health")
    }

    func fetchAuthStatus(baseURL: String) async throws -> RemoteAuthStatusResponse {
        try await request(baseURL: baseURL, path: "/api/auth/status")
    }

    func login(baseURL: String, password: String) async throws {
        try await requestVoid(baseURL: baseURL, path: "/api/auth/login", method: "POST", jsonBody: ["password": password])
    }

    func fetchArchitectChapters(baseURL: String) async throws -> RemoteArchitectChaptersResponse {
        try await request(baseURL: baseURL, path: "/api/architect/chapters")
    }

    func fetchArchitectQuestions(
        baseURL: String,
        module: String? = nil,
        subtopicPrefix: String? = nil,
        sourceType: RemoteQuestionSourceType = .all,
        onlyWrong: Bool = false,
        unattemptedFirst: Bool = true,
        keyword: String? = nil,
        limit: Int = 5,
        excludeIds: [Int] = []
    ) async throws -> [ExamQuestion] {
        var items: [URLQueryItem] = [
            URLQueryItem(name: "exam_track", value: "ruankao_architect"),
            URLQueryItem(name: "limit", value: String(max(1, min(50, limit)))),
            URLQueryItem(name: "random", value: "1"),
            URLQueryItem(name: "order", value: "random")
        ]
        if sourceType != .all {
            items.append(URLQueryItem(name: "source_type", value: sourceType.rawValue))
        }
        if let module, !module.isEmpty, module != "全部" {
            items.append(URLQueryItem(name: "module", value: module))
        }
        if let subtopicPrefix, !subtopicPrefix.isEmpty {
            items.append(URLQueryItem(name: "subtopic_prefix", value: subtopicPrefix))
        }
        if onlyWrong {
            items.append(URLQueryItem(name: "only_wrong", value: "1"))
        } else if unattemptedFirst {
            items.append(URLQueryItem(name: "unattempted", value: "1"))
        }
        if let keyword, !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            items.append(URLQueryItem(name: "keyword", value: keyword.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        if !excludeIds.isEmpty {
            let joined = excludeIds.prefix(150).map(String.init).joined(separator: ",")
            items.append(URLQueryItem(name: "exclude_ids", value: joined))
        }

        let res: RemoteQuestionsResponse = try await request(
            baseURL: baseURL,
            path: "/api/questions",
            queryItems: items
        )
        let cleanBase = normalizedBase(baseURL)
        return res.questions.map { RichContentParser.toExamQuestion($0, baseURL: cleanBase) }
    }

    func submitAnswer(
        baseURL: String,
        questionId: Int,
        selectedLetter: String,
        timeSpentSec: Int
    ) async throws {
        try await requestVoid(
            baseURL: baseURL,
            path: "/api/practice/submit",
            method: "POST",
            jsonBody: [
                "question_id": questionId,
                "selected": selectedLetter,
                "time_spent_sec": max(1, timeSpentSec),
                "mode": "practice"
            ]
        )
    }

    func setMistakeBookmark(baseURL: String, questionId: Int, bookmarked: Bool) async throws {
        if bookmarked {
            try await requestVoid(
                baseURL: baseURL,
                path: "/api/mistakes/\(questionId)",
                method: "POST",
                jsonBody: ["note": "骑考架构师骑行收藏"]
            )
        } else {
            try await requestVoid(
                baseURL: baseURL,
                path: "/api/mistakes/\(questionId)",
                method: "DELETE"
            )
        }
    }
}
