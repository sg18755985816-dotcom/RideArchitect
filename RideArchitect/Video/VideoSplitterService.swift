import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo
import UIKit

enum VideoSplitterError: LocalizedError {
    case unreadableAsset
    case invalidDuration
    case copyFailed(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableAsset: return "无法读取视频文件，请确认格式为 MP4 / MOV / M4V"
        case .invalidDuration: return "视频时长无效或文件已损坏"
        case .copyFailed(let msg): return "导入视频失败：\(msg)"
        case .exportFailed(let msg): return "导出独立切片失败：\(msg)"
        }
    }
}

enum VideoSplitterService {

    // MARK: - Storage Directories

    static var videosDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Videos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var exportsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("ExportedClips", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func videoURL(for filename: String) -> URL {
        videosDirectory.appendingPathComponent(filename)
    }

    static func exportedClipURL(for filename: String) -> URL {
        exportsDirectory.appendingPathComponent(filename)
    }

    // MARK: - Balanced 5~10 Minute Smart Auto-Slicing Algorithm

    /// 将任意时长完整视频自动均匀切分为 5~10 分钟的小短视频，避免出现过短的“尾巴片段”。
    static func buildBalancedSegments(
        totalDuration: Double,
        targetMinutes: Int,
        defaultCategory: ArchitectCategory,
        courseTitle: String
    ) -> [VideoSegment] {
        guard totalDuration > 1.0 else { return [] }

        let clampedTargetMin = max(5, min(10, targetMinutes))
        let targetSec = Double(clampedTargetMin) * 60.0
        let minSec = 5.0 * 60.0
        let maxSec = 10.0 * 60.0

        let segmentCount: Int
        if totalDuration <= maxSec {
            // 10 分钟以内：若超过目标时长较多且平分后每段 >= 5 分钟，则拆为 2 段；否则保持 1 段
            if totalDuration >= minSec * 2.0 && totalDuration > targetSec + 60.0 {
                segmentCount = 2
            } else {
                segmentCount = 1
            }
        } else {
            var count = max(2, Int((totalDuration / targetSec).rounded()))
            while totalDuration / Double(count) > maxSec {
                count += 1
            }
            while count > 2 && (totalDuration / Double(count)) < minSec && (totalDuration / Double(count - 1)) <= maxSec {
                count -= 1
            }
            segmentCount = count
        }

        let step = totalDuration / Double(segmentCount)
        var segments: [VideoSegment] = []
        segments.reserveCapacity(segmentCount)

        for i in 0..<segmentCount {
            let start = Double(i) * step
            let end = (i == segmentCount - 1) ? totalDuration : Double(i + 1) * step
            let idx = i + 1
            let rangeText = "\(VideoSegment.formatTime(start)) - \(VideoSegment.formatTime(end))"
            let segment = VideoSegment(
                id: UUID(),
                index: idx,
                title: "第 \(idx) 节 · \(rangeText)",
                startTime: start,
                endTime: end,
                category: defaultCategory
            )
            segments.append(segment)
        }
        return segments
    }

    // MARK: - Import Local Video & Auto-Slice

    static func importAndSliceVideo(
        from sourceURL: URL,
        customTitle: String?,
        targetClipMinutes: Int,
        categoryOverride: ArchitectCategory?
    ) async throws -> VideoCourse {
        let needsAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if needsAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = sourceURL.pathExtension.isEmpty ? "mp4" : sourceURL.pathExtension.lowercased()
        let courseId = UUID()
        let filename = "\(courseId.uuidString).\(ext)"
        let destinationURL = videoURL(for: filename)

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            throw VideoSplitterError.copyFailed(error.localizedDescription)
        }

        let asset = AVURLAsset(url: destinationURL)
        let cmDuration: CMTime
        do {
            cmDuration = try await asset.load(.duration)
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw VideoSplitterError.unreadableAsset
        }

        let totalSeconds = CMTimeGetSeconds(cmDuration)
        guard totalSeconds.isFinite && totalSeconds > 1.0 else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw VideoSplitterError.invalidDuration
        }

        let rawName = sourceURL.deletingPathExtension().lastPathComponent
        let cleanTitle = (customTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customTitle!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (rawName.isEmpty ? "未命名软考课程" : rawName)

        let matchedCategory = categoryOverride ?? ArchitectCategory.infer(from: cleanTitle)
        let segments = buildBalancedSegments(
            totalDuration: totalSeconds,
            targetMinutes: targetClipMinutes,
            defaultCategory: matchedCategory,
            courseTitle: cleanTitle
        )

        return VideoCourse(
            id: courseId,
            title: cleanTitle,
            localFilename: filename,
            totalDuration: totalSeconds,
            targetClipMinutes: max(5, min(10, targetClipMinutes)),
            defaultCategory: matchedCategory,
            segments: segments,
            importedAt: Date(),
            lastPlayedSegmentIndex: 0,
            isDemoCourse: false
        )
    }

    // MARK: - Optional Physical Lossless MP4 Segment Export

    static func exportPhysicalClip(
        course: VideoCourse,
        segment: VideoSegment
    ) async throws -> String {
        let sourceURL = videoURL(for: course.localFilename)
        let asset = AVURLAsset(url: sourceURL)

        let preset = AVAssetExportPresetPassthrough
        guard let exporter = AVAssetExportSession(asset: asset, presetName: preset)
                ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw VideoSplitterError.exportFailed("无法初始化视频导出会话")
        }

        let outFilename = "\(course.id.uuidString)_part\(segment.index).mp4"
        let outURL = exportedClipURL(for: outFilename)
        if FileManager.default.fileExists(atPath: outURL.path) {
            try? FileManager.default.removeItem(at: outURL)
        }

        exporter.outputURL = outURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true

        let start = CMTime(seconds: segment.startTime, preferredTimescale: 600)
        let duration = CMTime(seconds: max(0.5, segment.duration), preferredTimescale: 600)
        exporter.timeRange = CMTimeRange(start: start, duration: duration)

        await exporter.export()

        switch exporter.status {
        case .completed:
            return outFilename
        case .failed:
            throw VideoSplitterError.exportFailed(exporter.error?.localizedDescription ?? "导出失败")
        case .cancelled:
            throw VideoSplitterError.exportFailed("导出已取消")
        default:
            throw VideoSplitterError.exportFailed("导出状态异常")
        }
    }

    // MARK: - Built-in 1-Tap Playable Demo Course Generator (24s -> 2 Quick Clips)

    /// 生成一段真实可播放的 24 秒软考架构师演示课程 MP4（自动切分为 2 个 12 秒短片段），方便用户立刻体验“看完切片自动出题 + 智骑加阻联动”。
    static func createDemoCourse() async throws -> VideoCourse {
        let courseId = UUID()
        let filename = "demo_\(courseId.uuidString).mp4"
        let outputURL = videoURL(for: filename)

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        let width = 960
        let height = 540
        let fps: Int32 = 2
        let totalSeconds = 24
        let totalFrames = totalSeconds * Int(fps)

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: attrs
        )

        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for frameIdx in 0..<totalFrames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            let currentSec = frameIdx / Int(fps)
            let isFirstPart = currentSec < 12
            if let buffer = makeDemoSlideBuffer(
                width: width,
                height: height,
                sectionIndex: isFirstPart ? 1 : 2,
                secondInSection: isFirstPart ? currentSec : (currentSec - 12),
                sectionDuration: 12
            ) {
                let time = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
                adaptor.append(buffer, withPresentationTime: time)
            }
        }

        input.markAsFinished()
        await writer.finishWriting()

        guard writer.status == .completed else {
            throw VideoSplitterError.exportFailed(writer.error?.localizedDescription ?? "演示视频生成失败")
        }

        let seg1 = VideoSegment(
            id: UUID(),
            index: 1,
            title: "第 1 节 · 软件架构风格与 ATAM 评估 (演示12秒)",
            startTime: 0,
            endTime: 12,
            category: .ch06ArchitectureEval,
            customKeyword: "ATAM"
        )
        let seg2 = VideoSegment(
            id: UUID(),
            index: 2,
            title: "第 2 节 · 系统架构核心与分布式高并发 (演示12秒)",
            startTime: 12,
            endTime: 24,
            category: .ch05ArchitectureCore
        )

        return VideoCourse(
            id: courseId,
            title: "【体验课】软考高级系统架构师核心精讲",
            localFilename: filename,
            totalDuration: Double(totalSeconds),
            targetClipMinutes: 7,
            defaultCategory: .ch05ArchitectureCore,
            segments: [seg1, seg2],
            importedAt: Date(),
            lastPlayedSegmentIndex: 0,
            isDemoCourse: true
        )
    }

    private static func makeDemoSlideBuffer(
        width: Int,
        height: Int,
        sectionIndex: Int,
        secondInSection: Int,
        sectionDuration: Int
    ) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32ARGB,
            nil,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }

        // Flip coordinate system for UIKit text drawing
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1.0, y: -1.0)

        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        // Background
        let bgColor = sectionIndex == 1
            ? UIColor(red: 0.06, green: 0.11, blue: 0.20, alpha: 1.0)
            : UIColor(red: 0.10, green: 0.09, blue: 0.22, alpha: 1.0)
        bgColor.setFill()
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Accent bar
        let accent = sectionIndex == 1
            ? UIColor(red: 0.18, green: 0.72, blue: 0.98, alpha: 1.0)
            : UIColor(red: 0.98, green: 0.56, blue: 0.22, alpha: 1.0)
        accent.setFill()
        context.fill(CGRect(x: 48, y: 48, width: 10, height: 110))

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: accent
        ]
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 38, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 25, weight: .medium),
            .foregroundColor: UIColor(white: 0.88, alpha: 1.0)
        ]
        let footerAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: UIColor(white: 0.65, alpha: 1.0)
        ]

        let badgeText = sectionIndex == 1
            ? "软考高级 · 系统架构设计师 · 切片 1/2"
            : "软考高级 · 系统架构设计师 · 切片 2/2"
        badgeText.draw(at: CGPoint(x: 76, y: 50), withAttributes: badgeAttrs)

        let titleText = sectionIndex == 1
            ? "软件架构风格与 ATAM 架构评估"
            : "分布式事务与高并发缓存架构"
        titleText.draw(at: CGPoint(x: 76, y: 95), withAttributes: titleAttrs)

        let bullets: [String] = sectionIndex == 1
            ? [
                "• 管道-过滤器风格：高内聚低耦合，适用于批处理/编译器",
                "• 黑板风格：知识源 + 黑板 + 控制，适合语音识别与复杂推理",
                "• ATAM 评估核心：效用树、质量属性场景、敏感点与权衡点",
                "• 权衡点 (Tradeoff Point)：同时影响多个质量属性的架构决策"
            ]
            : [
                "• CAP 定理：分布式网络分区 (P) 下只能在 C 与 A 之间权衡",
                "• 柔性事务：TCC (Try-Confirm-Cancel) 与 Saga 补偿模式",
                "• 缓存三剑客：穿透(布隆过滤器) / 击穿(互斥锁) / 雪崩(随机TTL)",
                "• 限流算法：令牌桶支持突发流量，漏桶保证平滑恒定流出"
            ]

        for (idx, line) in bullets.enumerated() {
            line.draw(at: CGPoint(x: 76, y: 205 + idx * 54), withAttributes: bodyAttrs)
        }

        let remaining = max(0, sectionDuration - secondInSection)
        let footer = "本节演示还剩 \(remaining) 秒 → 结束后自动弹出软考真题练习"
        footer.draw(at: CGPoint(x: 76, y: 458), withAttributes: footerAttrs)

        // Progress bar at bottom
        UIColor(white: 1.0, alpha: 0.16).setFill()
        context.fill(CGRect(x: 76, y: 498, width: width - 152, height: 10))
        accent.setFill()
        let ratio = CGFloat(secondInSection + 1) / CGFloat(sectionDuration)
        context.fill(CGRect(x: 76, y: 498, width: CGFloat(width - 152) * ratio, height: 10))

        return buffer
    }
}
