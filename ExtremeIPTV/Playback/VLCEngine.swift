import MobileVLCKit
import UIKit

/// Holds VLC's picture and can zoom it to fill the screen
final class FillContainerView: UIView {
    let surface = UIView()

    var fill = false { didSet { setNeedsLayout() } }
    var videoSize: CGSize = .zero { didSet { if oldValue != videoSize { setNeedsLayout() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        surface.backgroundColor = .black
        addSubview(surface)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        surface.transform = .identity
        surface.frame = bounds
        guard fill, videoSize.width > 0, videoSize.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let fit = min(bounds.width / videoSize.width, bounds.height / videoSize.height)
        let cover = max(bounds.width / videoSize.width, bounds.height / videoSize.height)
        let s = cover / fit
        surface.transform = CGAffineTransform(scaleX: s, y: s)
    }
}

/// The VLC engine (VLCKit): plays .ts live streams, .mkv, .avi and other formats Apple's player can't.
/// No Picture in Picture; AirPlay sends the sound only.
final class VLCEngine: NSObject, PlaybackEngine, VLCMediaPlayerDelegate {
    private let player = VLCMediaPlayer()
    private let container = FillContainerView(frame: .zero)
    var view: UIView { container }

    var onReady: (() -> Void)?
    var onFailed: ((EngineFailure) -> Void)?
    var onEnded: (() -> Void)?

    private var started = false
    private var pendingSeek: Double = 0
    private var stopping = false
    private var lastKnownTime: Double = 0

    override init() {
        super.init()
        player.drawable = container.surface
        player.delegate = self
    }

    func start(url: URL, at seconds: Double) {
        started = false
        stopping = false
        pendingSeek = seconds
        lastKnownTime = 0
        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": 1500,   // ms of video kept ahead
            "http-reconnect": true
        ])
        player.media = media
        player.play()
    }

    // VLC calls these from its own thread; hop to the main thread
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in self?.stateChanged() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in self?.timeChanged() }
    }

    private func stateChanged() {
        guard !stopping else { return }
        switch player.state {
        case .error:
            onFailed?(EngineFailure(message: "VLC could not open the stream."))
        case .ended:
            let len = duration
            if len > 0 && lastKnownTime > len - 30 {
                onEnded?()
            } else {
                onFailed?(EngineFailure(message: "The stream stopped sending data."))
            }
        default:
            break
        }
    }

    private func timeChanged() {
        lastKnownTime = currentTime
        let size = player.videoSize
        if size != container.videoSize { container.videoSize = size }
        if !started {
            started = true
            if pendingSeek > 0 {
                seek(to: pendingSeek)
                pendingSeek = 0
            }
            onReady?()
        }
    }

    func play() {
        stopping = false
        player.play()
    }

    func pause() {
        if player.canPause { player.pause() } else { stopping = true; player.stop() }
    }

    func stop() {
        stopping = true
        player.stop()
    }

    func seek(to seconds: Double) {
        player.time = VLCTime(int: Int32(clamping: Int(max(0, seconds) * 1000)))
    }

    var currentTime: Double {
        guard let t = player.time else { return 0 }
        return max(0, Double(t.intValue) / 1000)
    }

    var duration: Double {
        guard let l = player.media?.length else { return 0 }
        return max(0, Double(l.intValue) / 1000)
    }

    var isPlaying: Bool { player.isPlaying }
    var isBuffering: Bool { !started }

    func tracks() async -> (audio: [TrackOption], subtitles: [TrackOption]) {
        func list(_ names: [Any]?, _ ids: [Any]?, _ current: Int32) -> [TrackOption] {
            let n = (names as? [String]) ?? []
            let i = (ids as? [NSNumber]) ?? []
            return zip(i, n).map { TrackOption(id: $0.stringValue, name: $1, selected: $0.int32Value == current) }
        }
        let audio = list(player.audioTrackNames, player.audioTrackIndexes, player.currentAudioTrackIndex)
        let subs = list(player.videoSubTitlesNames, player.videoSubTitlesIndexes, player.currentVideoSubTitleIndex)
        return (audio, subs)
    }

    func selectAudio(_ id: String) {
        if let v = Int32(id) { player.currentAudioTrackIndex = v }
    }

    func selectSubtitle(_ id: String) {
        if let v = Int32(id) { player.currentVideoSubTitleIndex = v }
    }

    func setFill(_ fill: Bool) { container.fill = fill }

    var canPictureInPicture: Bool { false }
    func startPictureInPicture() {}
}
