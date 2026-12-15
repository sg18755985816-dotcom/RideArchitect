import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Video Segment (Auto-Sliced 5~10 min Short Clip)

struct VideoSegment: Identifiable, Codable, Equatable {
    let id: UUID
    let index: Int // 1-based display index
    var title: String
    let startTime: Double // seconds
    let endTime: Double   // seconds
    var category: ArchitectCategory
    var customKeyword: String? = nil
    var isWatched: Bool = false
    var quizCompleted: Bool = false
    var lastQuizCorrect: Int = 0
    var lastQuizTotal: Int = 0
    var exportedClipFilename: String? = nil

    var duration: Double {
        max(0, endTime - startTime)
    }

    var formattedRange: String {
        "\(Self.formatTime(startTime)) - \(Self.formatTime(endTime))"
    }

    var formattedDuration: String {
        Self.formatTime(duration)
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Imported Video Course

struct VideoCourse: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    let localFilename: String // stored inside Documents/Videos/
    let totalDuration: Double
    let targetClipMinutes: Int
    var defaultCategory: ArchitectCategory
    var segments: [VideoSegment]
    let importedAt: Date
    var lastPlayedSegmentIndex: Int = 0
    var isDemoCourse: Bool = false

    var watchedSegmentCount: Int {
        segments.filter { $0.isWatched }.count
    }

    var quizCompletedCount: Int {
        segments.filter { $0.quizCompleted }.count
    }

    var completionRatio: Double {
        guard !segments.isEmpty else { return 0 }
        return Double(quizCompletedCount) / Double(segments.count)
    }

    var formattedTotalDuration: String {
        VideoSegment.formatTime(totalDuration)
    }
}

// MARK: - PhotosPicker Transferable Movie Wrapper

struct MovieFileTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let tempDir = FileManager.default.temporaryDirectory
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let dest = tempDir.appendingPathComponent("imported_\(UUID().uuidString).\(ext)")
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}
