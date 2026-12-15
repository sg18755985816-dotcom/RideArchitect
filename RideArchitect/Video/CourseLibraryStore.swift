import Foundation
import Combine

@MainActor
final class CourseLibraryStore: ObservableObject {

    @Published var courses: [VideoCourse] = []
    @Published var activeCourseId: UUID? = nil
    @Published var activeSegmentIndex: Int = 0
    @Published var isImporting: Bool = false
    @Published var importError: String? = nil
    @Published var exportStatusMessage: String? = nil

    var activeCourse: VideoCourse? {
        guard let id = activeCourseId else { return courses.first }
        return courses.first(where: { $0.id == id }) ?? courses.first
    }

    var activeSegment: VideoSegment? {
        guard let course = activeCourse, !course.segments.isEmpty else { return nil }
        let safeIndex = max(0, min(course.segments.count - 1, activeSegmentIndex))
        return course.segments[safeIndex]
    }

    private var storageURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("courses_v1.json")
    }

    init() {
        loadCourses()
        if let first = courses.first {
            activeCourseId = first.id
            activeSegmentIndex = min(first.lastPlayedSegmentIndex, max(0, first.segments.count - 1))
        }
    }

    // MARK: - Persistence

    private func loadCourses() {
        guard FileManager.default.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([VideoCourse].self, from: data) else {
            return
        }
        // Filter out courses whose local file was externally removed
        courses = decoded.filter {
            FileManager.default.fileExists(atPath: VideoSplitterService.videoURL(for: $0.localFilename).path)
        }
    }

    private func saveCourses() {
        if let data = try? JSONEncoder().encode(courses) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    // MARK: - Import & Demo

    func importVideo(
        from url: URL,
        title: String? = nil,
        targetClipMinutes: Int,
        categoryOverride: ArchitectCategory? = nil
    ) async {
        isImporting = true
        importError = nil
        defer { isImporting = false }

        do {
            let course = try await VideoSplitterService.importAndSliceVideo(
                from: url,
                customTitle: title,
                targetClipMinutes: targetClipMinutes,
                categoryOverride: categoryOverride
            )
            courses.insert(course, at: 0)
            activeCourseId = course.id
            activeSegmentIndex = 0
            saveCourses()
        } catch {
            importError = error.localizedDescription
        }
    }

    func createDemoCourse() async {
        isImporting = true
        importError = nil
        defer { isImporting = false }

        do {
            let demo = try await VideoSplitterService.createDemoCourse()
            courses.insert(demo, at: 0)
            activeCourseId = demo.id
            activeSegmentIndex = 0
            saveCourses()
        } catch {
            importError = error.localizedDescription
        }
    }

    // MARK: - Course & Segment Operations

    func selectCourse(_ course: VideoCourse, segmentIndex: Int? = nil) {
        activeCourseId = course.id
        let targetIdx = segmentIndex ?? course.lastPlayedSegmentIndex
        activeSegmentIndex = max(0, min(course.segments.count - 1, targetIdx))
    }

    func selectSegment(index: Int) {
        guard let course = activeCourse,
              let courseIdx = courses.firstIndex(where: { $0.id == course.id }),
              index >= 0, index < course.segments.count else { return }
        activeSegmentIndex = index
        courses[courseIdx].lastPlayedSegmentIndex = index
        saveCourses()
    }

    func resliceCourse(courseId: UUID, newTargetMinutes: Int) {
        guard let idx = courses.firstIndex(where: { $0.id == courseId }) else { return }
        let existing = courses[idx]
        guard !existing.isDemoCourse else { return }

        let newSegments = VideoSplitterService.buildBalancedSegments(
            totalDuration: existing.totalDuration,
            targetMinutes: newTargetMinutes,
            defaultCategory: existing.defaultCategory,
            courseTitle: existing.title
        )
        courses[idx] = VideoCourse(
            id: existing.id,
            title: existing.title,
            localFilename: existing.localFilename,
            totalDuration: existing.totalDuration,
            targetClipMinutes: max(5, min(10, newTargetMinutes)),
            defaultCategory: existing.defaultCategory,
            segments: newSegments,
            importedAt: existing.importedAt,
            lastPlayedSegmentIndex: 0,
            isDemoCourse: false
        )
        if activeCourseId == courseId {
            activeSegmentIndex = 0
        }
        saveCourses()
    }

    func updateCourseCategory(courseId: UUID, category: ArchitectCategory) {
        guard let idx = courses.firstIndex(where: { $0.id == courseId }) else { return }
        courses[idx].defaultCategory = category
        for sIdx in courses[idx].segments.indices {
            courses[idx].segments[sIdx].category = category
        }
        saveCourses()
    }

    func updateSegmentCategory(courseId: UUID, segmentId: UUID, category: ArchitectCategory) {
        guard let cIdx = courses.firstIndex(where: { $0.id == courseId }),
              let sIdx = courses[cIdx].segments.firstIndex(where: { $0.id == segmentId }) else { return }
        courses[cIdx].segments[sIdx].category = category
        saveCourses()
    }

    func updateSegmentKeyword(courseId: UUID, segmentId: UUID, keyword: String) {
        guard let cIdx = courses.firstIndex(where: { $0.id == courseId }),
              let sIdx = courses[cIdx].segments.firstIndex(where: { $0.id == segmentId }) else { return }
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        courses[cIdx].segments[sIdx].customKeyword = trimmed.isEmpty ? nil : trimmed
        saveCourses()
    }

    func markSegmentWatched(courseId: UUID, segmentId: UUID) {
        guard let cIdx = courses.firstIndex(where: { $0.id == courseId }),
              let sIdx = courses[cIdx].segments.firstIndex(where: { $0.id == segmentId }) else { return }
        courses[cIdx].segments[sIdx].isWatched = true
        saveCourses()
    }

    func recordSegmentQuizResult(courseId: UUID, segmentId: UUID, correct: Int, total: Int) {
        guard let cIdx = courses.firstIndex(where: { $0.id == courseId }),
              let sIdx = courses[cIdx].segments.firstIndex(where: { $0.id == segmentId }) else { return }
        courses[cIdx].segments[sIdx].isWatched = true
        courses[cIdx].segments[sIdx].quizCompleted = true
        courses[cIdx].segments[sIdx].lastQuizCorrect = correct
        courses[cIdx].segments[sIdx].lastQuizTotal = total
        saveCourses()
    }

    func exportSegmentToMP4(courseId: UUID, segmentId: UUID) async {
        guard let cIdx = courses.firstIndex(where: { $0.id == courseId }),
              let sIdx = courses[cIdx].segments.firstIndex(where: { $0.id == segmentId }) else { return }
        let course = courses[cIdx]
        let segment = course.segments[sIdx]
        exportStatusMessage = "正在无损导出「\(segment.title)」..."

        do {
            let filename = try await VideoSplitterService.exportPhysicalClip(course: course, segment: segment)
            // Export is slow: the course may have been deleted or re-sliced meanwhile,
            // so re-resolve indices by ID instead of trusting the pre-await ones.
            guard let freshCIdx = courses.firstIndex(where: { $0.id == courseId }),
                  let freshSIdx = courses[freshCIdx].segments.firstIndex(where: { $0.id == segmentId }) else {
                exportStatusMessage = "课程已删除或重新切片，导出文件未关联到课程：ExportedClips/\(filename)"
                return
            }
            courses[freshCIdx].segments[freshSIdx].exportedClipFilename = filename
            saveCourses()
            exportStatusMessage = "导出成功！已保存至 App 文件目录：ExportedClips/\(filename)"
        } catch {
            exportStatusMessage = error.localizedDescription
        }
    }

    func deleteCourse(courseId: UUID) {
        guard let idx = courses.firstIndex(where: { $0.id == courseId }) else { return }
        let course = courses.remove(at: idx)
        let videoURL = VideoSplitterService.videoURL(for: course.localFilename)
        try? FileManager.default.removeItem(at: videoURL)
        for seg in course.segments {
            if let exported = seg.exportedClipFilename {
                try? FileManager.default.removeItem(at: VideoSplitterService.exportedClipURL(for: exported))
            }
        }
        if activeCourseId == courseId {
            activeCourseId = courses.first?.id
            activeSegmentIndex = 0
        }
        saveCourses()
    }
}
