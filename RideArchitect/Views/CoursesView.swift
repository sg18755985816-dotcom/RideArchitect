import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct CoursesView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var courseStore: CourseLibraryStore

    @Binding var selectedTab: Int
    @Binding var activeQuizSession: QuizRunSession?

    @State private var showFileImporter: Bool = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var importTargetMinutes: Int = 7
    @State private var importCategorySelection: ArchitectCategory? = nil // nil = 自动识别

    var body: some View {
        NavigationStack {
            ZStack {
                CockpitTheme.background.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        importControlCard

                        if let err = courseStore.importError {
                            Text(err)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(CockpitTheme.accentRed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .cockpitCard(cornerRadius: 12, padding: 10)
                        }

                        if courseStore.courses.isEmpty {
                            emptyListHint
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("已导入课程（\(courseStore.courses.count)）")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(CockpitTheme.textSecondary)

                                ForEach(courseStore.courses) { course in
                                    NavigationLink {
                                        CourseDetailView(
                                            courseId: course.id,
                                            selectedTab: $selectedTab,
                                            activeQuizSession: $activeQuizSession
                                        )
                                    } label: {
                                        courseRowCard(course)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("视频课程与自动切片")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                importTargetMinutes = ble.settings.preferredClipMinutes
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
                            targetClipMinutes: importTargetMinutes,
                            categoryOverride: importCategorySelection
                        )
                    }
                }
            }
            .onChange(of: selectedPhotoItem) { newItem in
                guard let newItem else { return }
                Task {
                    defer { selectedPhotoItem = nil }
                    if let movie = try? await newItem.loadTransferable(type: MovieFileTransferable.self) {
                        await courseStore.importVideo(
                            from: movie.url,
                            title: "相册导入课程 \(DateFormatter.shortCourseTime.string(from: Date()))",
                            targetClipMinutes: importTargetMinutes,
                            categoryOverride: importCategorySelection
                        )
                    }
                }
            }
        }
    }

    // MARK: - Import & Auto-Split Configuration Card

    private var importControlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("导入完整视频 · 智能切 5–10 分钟短视频", systemImage: "scissors")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
            }

            // Target Clip Length Picker (5 ~ 10 min)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("单节短视频目标时长")
                        .font(.system(size: 13))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                    Text("\(importTargetMinutes) 分钟 / 节")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(CockpitTheme.accentCyan)
                }

                Picker("切片时长", selection: $importTargetMinutes) {
                    ForEach(5...10, id: \.self) { min in
                        Text("\(min)分").tag(min)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: importTargetMinutes) { newVal in
                    ble.settings.preferredClipMinutes = newVal
                }
            }

            // SoftExam Chapter Binding Picker
            HStack {
                Text("绑定软考知识域")
                    .font(.system(size: 13))
                    .foregroundStyle(CockpitTheme.textSecondary)
                Spacer()
                Menu {
                    Button("智能识别（根据文件名）") {
                        importCategorySelection = nil
                    }
                    Divider()
                    ForEach(ArchitectCategory.allCases) { cat in
                        Button(cat.title) {
                            importCategorySelection = cat
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(importCategorySelection?.title ?? "智能识别（按文件名）")
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(CockpitTheme.accentCyan)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            // Import Action Buttons
            HStack(spacing: 10) {
                Button {
                    showFileImporter = true
                } label: {
                    Label("从文件导入", systemImage: "folder.fill.badge.plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(CockpitTheme.accentCyan)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(courseStore.isImporting)

                PhotosPicker(
                    selection: $selectedPhotoItem,
                    matching: .videos,
                    photoLibrary: .shared()
                ) {
                    Label("从相册导入", systemImage: "photo.on.rectangle.angled")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(CockpitTheme.surfaceElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(CockpitTheme.accentCyan.opacity(0.45), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(courseStore.isImporting)
            }

            Button {
                Task {
                    await courseStore.createDemoCourse()
                }
            } label: {
                HStack(spacing: 6) {
                    if courseStore.isImporting {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "sparkles.tv.fill")
                    }
                    Text(courseStore.isImporting ? "正在处理视频并切片..." : "一键生成软考架构师体验课（24秒分2节）")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CockpitTheme.accentAmber)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(CockpitTheme.accentAmber.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .disabled(courseStore.isImporting)
        }
        .cockpitCard(cornerRadius: 16, padding: 14)
    }

    private func courseRowCard(_ course: VideoCourse) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: course.defaultCategory.iconName)
                    .font(.system(size: 24))
                    .foregroundStyle(course.defaultCategory.accentColor)
                    .frame(width: 42, height: 42)
                    .background(course.defaultCategory.accentColor.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text(course.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        Text(course.defaultCategory.shortTitle)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(course.defaultCategory.accentColor)
                            .clipShape(Capsule())

                        Text("总长 \(course.formattedTotalDuration)")
                            .font(.system(size: 11))
                            .foregroundStyle(CockpitTheme.textSecondary)

                        Text("· \(course.segments.count) 个切片")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CockpitTheme.accentCyan)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CockpitTheme.textSecondary)
            }

            // Progress Bar
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("刷题完成进度")
                        .font(.system(size: 11))
                        .foregroundStyle(CockpitTheme.textSecondary)
                    Spacer()
                    Text("\(course.quizCompletedCount)/\(course.segments.count) 节")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(CockpitTheme.accentGreen)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(CockpitTheme.accentGreen)
                            .frame(width: geo.size.width * course.completionRatio)
                    }
                }
                .frame(height: 5)
            }
        }
        .cockpitCard(cornerRadius: 15, padding: 12)
    }

    private var emptyListHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "film.stack")
                .font(.system(size: 34))
                .foregroundStyle(CockpitTheme.textSecondary)
            Text("还没有导入课程视频")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
            Text("把软考高级架构师录播课通过 AirDrop / 百度网盘存到 iPhone「文件」或「相册」后，点上方按钮导入即可自动均匀切分为 5–10 分钟小视频。")
                .font(.system(size: 12.5))
                .foregroundStyle(CockpitTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
        .cockpitCard(cornerRadius: 16, padding: 16)
    }
}

// MARK: - Course Detail & Per-Segment Chapter / Export Manager

struct CourseDetailView: View {
    @EnvironmentObject var courseStore: CourseLibraryStore
    @Environment(\.dismiss) private var dismiss

    let courseId: UUID
    @Binding var selectedTab: Int
    @Binding var activeQuizSession: QuizRunSession?

    @State private var showDeleteConfirm: Bool = false
    @State private var editingKeywordSegment: VideoSegment? = nil
    @State private var keywordDraft: String = ""

    private var course: VideoCourse? {
        courseStore.courses.first(where: { $0.id == courseId })
    }

    var body: some View {
        ZStack {
            CockpitTheme.background.ignoresSafeArea()

            if let course {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 14) {
                        // Header Summary Card
                        VStack(alignment: .leading, spacing: 10) {
                            Text(course.title)
                                .font(.system(size: 18, weight: .heavy))
                                .foregroundStyle(.white)

                            HStack(spacing: 12) {
                                Label(course.formattedTotalDuration, systemImage: "clock")
                                Label("\(course.segments.count) 个短视频", systemImage: "scissors")
                                Label(course.defaultCategory.shortTitle, systemImage: "tag.fill")
                                    .foregroundStyle(course.defaultCategory.accentColor)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CockpitTheme.textSecondary)

                            // Course-level Category Override & Re-slice
                            if !course.isDemoCourse {
                                HStack(spacing: 10) {
                                    Menu {
                                        ForEach(ArchitectCategory.allCases) { cat in
                                            Button(cat.title) {
                                                courseStore.updateCourseCategory(courseId: course.id, category: cat)
                                            }
                                        }
                                    } label: {
                                        Label("统一修改章节", systemImage: "books.vertical")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(CockpitTheme.surfaceElevated)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }

                                    Menu {
                                        ForEach(5...10, id: \.self) { m in
                                            Button("重新切分为约 \(m) 分钟/节") {
                                                courseStore.resliceCourse(courseId: course.id, newTargetMinutes: m)
                                            }
                                        }
                                    } label: {
                                        Label("重新切片(\(course.targetClipMinutes)分)", systemImage: "scissors")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(CockpitTheme.accentCyan)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .background(CockpitTheme.accentCyan.opacity(0.15))
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cockpitCard(cornerRadius: 16, padding: 14)

                        if let msg = courseStore.exportStatusMessage {
                            Text(msg)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CockpitTheme.accentGreen)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .cockpitCard(cornerRadius: 12, padding: 10)
                        }

                        // Segment List
                        VStack(spacing: 10) {
                            ForEach(Array(course.segments.enumerated()), id: \.element.id) { idx, seg in
                                segmentDetailRow(course: course, index: idx, segment: seg)
                            }
                        }

                        // Delete Course Button
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("删除该课程及本地视频文件", systemImage: "trash")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CockpitTheme.accentRed)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .background(CockpitTheme.accentRed.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(.top, 8)
                    }
                    .padding(14)
                }
            }
        }
        .navigationTitle("切片详情")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确定删除该视频课程？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("确认删除", role: .destructive) {
                courseStore.deleteCourse(courseId: courseId)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
        .alert("设置本节精准出题关键词", isPresented: Binding(
            get: { editingKeywordSegment != nil },
            set: { if !$0 { editingKeywordSegment = nil } }
        )) {
            TextField("例如：ATAM、Redis、事务、UML（留空按整章出题）", text: $keywordDraft)
            Button("保存") {
                if let seg = editingKeywordSegment {
                    courseStore.updateSegmentKeyword(courseId: courseId, segmentId: seg.id, keyword: keywordDraft)
                }
                editingKeywordSegment = nil
            }
            Button("取消", role: .cancel) {
                editingKeywordSegment = nil
            }
        } message: {
            Text("看完本节短视频后，将优先从上岸志题库中精准抽取包含该关键词的架构师题目。")
        }
    }

    private func segmentDetailRow(course: VideoCourse, index: Int, segment: VideoSegment) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(segment.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    HStack(spacing: 8) {
                        Text("时长 \(segment.formattedDuration)")
                            .font(.system(size: 11))
                            .foregroundStyle(CockpitTheme.textSecondary)
                        if segment.quizCompleted {
                            Text("上次刷题 \(segment.lastQuizCorrect)/\(segment.lastQuizTotal)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(CockpitTheme.accentGreen)
                        }
                    }
                }
                Spacer()
                Button {
                    activeQuizSession = nil
                    courseStore.selectCourse(course, segmentIndex: index)
                    selectedTab = 0
                } label: {
                    Label("骑行观看", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(CockpitTheme.accentCyan)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 8) {
                // Per-Segment Chapter Binding Override (13 ShangAnZhi Chapters)
                Menu {
                    ForEach(ArchitectCategory.allCases) { cat in
                        Button(cat.title) {
                            courseStore.updateSegmentCategory(courseId: course.id, segmentId: segment.id, category: cat)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(segment.category.accentColor)
                            .frame(width: 7, height: 7)
                        Text(segment.category.shortTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(CockpitTheme.textSecondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(Capsule())
                }

                // Per-Segment Keyword Override
                Button {
                    keywordDraft = segment.customKeyword ?? ""
                    editingKeywordSegment = segment
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10))
                        Text(segment.customKeyword ?? "关键词")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(segment.customKeyword != nil ? CockpitTheme.accentAmber : CockpitTheme.textSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(CockpitTheme.surfaceElevated)
                    .clipShape(Capsule())
                }

                Spacer()

                // Optional Physical MP4 Export
                Button {
                    Task {
                        await courseStore.exportSegmentToMP4(courseId: course.id, segmentId: segment.id)
                    }
                } label: {
                    Label(segment.exportedClipFilename != nil ? "已导出" : "导出MP4", systemImage: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(segment.exportedClipFilename != nil ? CockpitTheme.accentGreen : CockpitTheme.textSecondary)
                }
            }
        }
        .cockpitCard(cornerRadius: 14, padding: 12)
    }
}

private extension DateFormatter {
    static let shortCourseTime: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMdd-HHmm"
        return df
    }()
}
