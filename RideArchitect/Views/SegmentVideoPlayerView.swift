import SwiftUI
import AVFoundation
import AVKit

// MARK: - Segment-Bounded Video Player Controller

@MainActor
final class SegmentPlayerController: ObservableObject {
    let player = AVPlayer()

    @Published var isPlaying: Bool = false
    @Published var currentSegmentElapsed: Double = 0
    @Published var segmentDuration: Double = 1
    @Published var playbackRate: Float = 1.0

    private var timeObserverToken: Any?
    private var currentVideoURL: URL?
    private var currentSegment: VideoSegment?
    private var hasTriggeredEndForCurrentSegment: Bool = false
    var onSegmentCompleted: ((VideoSegment) -> Void)?

    init() {
        configureAudioSession()
        installTimeObserver()
    }

    deinit {
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor in
                self?.handleTimeUpdate(seconds: CMTimeGetSeconds(cmTime))
            }
        }
    }

    func load(videoURL: URL, segment: VideoSegment, autoPlay: Bool = false) {
        let sameAsset = (currentVideoURL == videoURL)
        currentVideoURL = videoURL
        currentSegment = segment
        segmentDuration = max(1.0, segment.duration)
        hasTriggeredEndForCurrentSegment = false
        currentSegmentElapsed = 0

        if !sameAsset {
            let item = AVPlayerItem(url: videoURL)
            player.replaceCurrentItem(with: item)
        }

        let target = CMTime(seconds: segment.startTime, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if autoPlay {
                    self.play()
                } else {
                    self.pause()
                }
            }
        }
    }

    func play() {
        guard let segment = currentSegment else { return }
        if hasTriggeredEndForCurrentSegment {
            hasTriggeredEndForCurrentSegment = false
            seekSegment(toElapsed: 0)
        }
        // If already past end, restart segment
        let now = CMTimeGetSeconds(player.currentTime())
        if now >= segment.endTime - 0.3 {
            seekSegment(toElapsed: 0)
        }
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    /// Fully unload the current item (e.g. its course was deleted), so
    /// playback and the segment-completion callback cannot fire anymore.
    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        currentSegment = nil
        currentVideoURL = nil
        currentSegmentElapsed = 0
        hasTriggeredEndForCurrentSegment = false
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func cyclePlaybackRate() {
        let rates: [Float] = [1.0, 1.25, 1.5, 2.0]
        if let idx = rates.firstIndex(of: playbackRate) {
            playbackRate = rates[(idx + 1) % rates.count]
        } else {
            playbackRate = 1.0
        }
        if isPlaying {
            player.rate = playbackRate
        }
    }

    func skip(by deltaSeconds: Double) {
        let target = max(0, min(segmentDuration - 0.5, currentSegmentElapsed + deltaSeconds))
        seekSegment(toElapsed: target)
    }

    func seekSegment(toElapsed elapsed: Double) {
        guard let segment = currentSegment else { return }
        let clamped = max(0, min(segment.duration, elapsed))
        currentSegmentElapsed = clamped
        hasTriggeredEndForCurrentSegment = false
        let absolute = CMTime(seconds: segment.startTime + clamped, preferredTimescale: 600)
        player.seek(to: absolute, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func handleTimeUpdate(seconds: Double) {
        guard let segment = currentSegment, seconds.isFinite else { return }
        let elapsed = max(0, min(segment.duration, seconds - segment.startTime))
        currentSegmentElapsed = elapsed
        isPlaying = (player.timeControlStatus == .playing)

        if !hasTriggeredEndForCurrentSegment && seconds >= segment.endTime - 0.2 {
            hasTriggeredEndForCurrentSegment = true
            pause()
            currentSegmentElapsed = segment.duration
            onSegmentCompleted?(segment)
        }
    }
}

// MARK: - Native AVPlayerLayer Surface

struct RawVideoSurfaceView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

final class PlayerContainerUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - Complete Handlebar-Friendly Segment Video Player Card

struct SegmentVideoPlayerCard: View {
    @ObservedObject var controller: SegmentPlayerController
    let segment: VideoSegment
    let totalSegments: Int
    let isCompactLandscape: Bool
    /// Landscape split layout: let the video surface expand to fill the
    /// available height (letterboxed by resizeAspect) instead of sizing
    /// itself purely from the 16:9 width.
    var fillsAvailableHeight: Bool = false
    var onStartQuizNow: () -> Void

    @State private var isScrubbing: Bool = false
    @State private var scrubValue: Double = 0

    var body: some View {
        VStack(spacing: 8) {
            // Video Viewport
            ZStack(alignment: .topLeading) {
                Group {
                    if fillsAvailableHeight {
                        RawVideoSurfaceView(player: controller.player)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        RawVideoSurfaceView(player: controller.player)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                    }
                }
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onTapGesture {
                    controller.togglePlayPause()
                }

                // Top Segment & Knowledge Domain Overlay Pill
                HStack(spacing: 6) {
                    Text("第 \(segment.index)/\(totalSegments) 节")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(segment.category.accentColor)
                        .clipShape(Capsule())

                    Text(segment.category.shortTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.65))
                        .clipShape(Capsule())

                    Spacer()

                    Button {
                        controller.cyclePlaybackRate()
                    } label: {
                        Text(String(format: "%.2gx", controller.playbackRate))
                            .font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Capsule())
                    }
                }
                .padding(8)

                // Center Play Icon when Paused
                if !controller.isPlaying {
                    Button {
                        controller.togglePlayPause()
                    } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 54))
                            .foregroundStyle(.white.opacity(0.92))
                            .shadow(radius: 8)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: fillsAvailableHeight ? .infinity : nil)

            // Segment-Local Scrubber Bar
            HStack(spacing: 8) {
                Text(VideoSegment.formatTime(isScrubbing ? scrubValue : controller.currentSegmentElapsed))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(CockpitTheme.textSecondary)
                    .frame(width: 42, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubValue : controller.currentSegmentElapsed },
                        set: { scrubValue = $0 }
                    ),
                    in: 0...max(1, controller.segmentDuration),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            controller.seekSegment(toElapsed: scrubValue)
                        }
                    }
                )
                .tint(segment.category.accentColor)

                Text(VideoSegment.formatTime(controller.segmentDuration))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(CockpitTheme.textSecondary)
                    .frame(width: 42, alignment: .trailing)
            }

            // Sweat-Proof Large Controls Row
            HStack(spacing: 10) {
                Button {
                    controller.skip(by: -15)
                } label: {
                    Image(systemName: "gobackward.15")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 42)
                        .background(CockpitTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                Button {
                    controller.togglePlayPause()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        Text(controller.isPlaying ? "暂停" : "播放本节")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(CockpitTheme.accentCyan)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                Button {
                    controller.skip(by: 15)
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 42)
                        .background(CockpitTheme.surfaceElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                Button {
                    controller.pause()
                    onStartQuizNow()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.bubble.fill")
                        Text(isCompactLandscape ? "刷题" : "开始刷题")
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background(CockpitTheme.accentGreen.opacity(0.24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(CockpitTheme.accentGreen, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: fillsAvailableHeight ? .infinity : nil)
        .cockpitCard(cornerRadius: 16, padding: 10)
    }
}
