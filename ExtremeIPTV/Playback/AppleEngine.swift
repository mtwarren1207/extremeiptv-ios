import AVFoundation
import AVKit
import UIKit

/// A view whose layer is the video picture
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Apple's engine (AVPlayer): HLS (.m3u8) and MP4. Supports Picture in Picture and AirPlay video.
final class AppleEngine: NSObject, PlaybackEngine, AVPictureInPictureControllerDelegate {
    let player = AVPlayer()
    private let surface = PlayerLayerView()
    var view: UIView { surface }

    var onReady: (() -> Void)?
    var onFailed: ((EngineFailure) -> Void)?
    var onEnded: (() -> Void)?
    /// The Picture in Picture window's "back to the app" button was tapped
    var onRestoreFromPiP: (() -> Void)?

    private var pip: AVPictureInPictureController?
    private var pipActive = false
    private var statusObservation: NSKeyValueObservation?
    private var itemObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var started = false
    private var pendingSeek: Double = 0
    private var audioGroup: AVMediaSelectionGroup?
    private var subtitleGroup: AVMediaSelectionGroup?

    override init() {
        super.init()
        surface.backgroundColor = .black
        surface.playerLayer.player = player
        surface.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true

        if AVPictureInPictureController.isPictureInPictureSupported() {
            let c: AVPictureInPictureController? = AVPictureInPictureController(playerLayer: surface.playerLayer)
            c?.canStartPictureInPictureAutomaticallyFromInline = true   // going to the Home Screen starts PiP
            c?.delegate = self
            pip = c
        }

        // In the background, video is unhooked from the screen so the sound keeps playing
        // (unless Picture in Picture is showing it)
        let nc = NotificationCenter.default
        appObservers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.pipActive else { return }
                self.surface.playerLayer.player = nil
            }
        })
        appObservers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.surface.playerLayer.player = self.player
            }
        })
    }

    deinit {
        for o in appObservers + itemObservers { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: Playing

    func start(url: URL, at seconds: Double) {
        clearItemObservers()
        started = false
        pendingSeek = seconds
        audioGroup = nil
        subtitleGroup = nil

        let item = AVPlayerItem(url: url)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in self?.statusChanged(item) }
        }
        let nc = NotificationCenter.default
        itemObservers.append(nc.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                            object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEnded?() }
        })
        itemObservers.append(nc.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification,
                                            object: item, queue: .main) { [weak self] n in
            let err = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            MainActor.assumeIsolated { self?.failed(err, item: item) }
        })
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func clearItemObservers() {
        statusObservation = nil
        for o in itemObservers { NotificationCenter.default.removeObserver(o) }
        itemObservers = []
    }

    private func statusChanged(_ item: AVPlayerItem) {
        guard item === player.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            guard !started else { return }
            started = true
            if pendingSeek > 0 {
                player.seek(to: CMTime(seconds: pendingSeek, preferredTimescale: 600))
                pendingSeek = 0
            }
            onReady?()
        case .failed:
            failed(item.error, item: item)
        default:
            break
        }
    }

    private func failed(_ error: Error?, item: AVPlayerItem) {
        guard item === player.currentItem else { return }
        let code = item.errorLog()?.events.last?.errorStatusCode
        let http = code.flatMap { (400...599).contains($0) ? $0 : nil }
        onFailed?(EngineFailure(message: AppleEngine.describe(error), httpStatus: http))
    }

    /// Turns an AVPlayer error into plain English
    static func describe(_ error: Error?) -> String {
        guard let e = error as NSError? else { return "The stream could not be played." }
        if e.domain == NSURLErrorDomain {
            return friendlyMessage(URLError(URLError.Code(rawValue: e.code)))
        }
        if e.domain == AVFoundationErrorDomain && [-11828, -11829, -11833, -11821, -11853].contains(e.code) {
            return "Apple's player can't read this stream's format."
        }
        return e.localizedFailureReason ?? e.localizedDescription
    }

    func play() { player.play() }
    func pause() { player.pause() }

    func stop() {
        player.pause()
        clearItemObservers()
        player.replaceCurrentItem(with: nil)
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
    }

    var currentTime: Double {
        let t = player.currentTime().seconds
        return t.isFinite ? t : 0
    }

    var duration: Double {
        guard let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 else { return 0 }
        return d
    }

    var isPlaying: Bool { player.timeControlStatus == .playing }
    var isBuffering: Bool { !started || player.timeControlStatus == .waitingToPlayAtSpecifiedRate }

    // MARK: Audio and subtitle tracks

    func tracks() async -> (audio: [TrackOption], subtitles: [TrackOption]) {
        guard let item = player.currentItem else { return ([], []) }
        audioGroup = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        subtitleGroup = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        return (options(audioGroup, item, allowOff: false), options(subtitleGroup, item, allowOff: true))
    }

    private func options(_ group: AVMediaSelectionGroup?, _ item: AVPlayerItem, allowOff: Bool) -> [TrackOption] {
        guard let group else { return [] }
        let sel = item.currentMediaSelection.selectedMediaOption(in: group)
        var out = group.options.enumerated().map {
            TrackOption(id: String($0.offset), name: $0.element.displayName, selected: $0.element == sel)
        }
        if allowOff && !out.isEmpty {
            out.insert(TrackOption(id: "off", name: "Off", selected: sel == nil), at: 0)
        }
        return out
    }

    func selectAudio(_ id: String) {
        guard let item = player.currentItem, let g = audioGroup, let i = Int(id), i < g.options.count else { return }
        item.select(g.options[i], in: g)
    }

    func selectSubtitle(_ id: String) {
        guard let item = player.currentItem, let g = subtitleGroup else { return }
        if id == "off" {
            item.select(nil, in: g)
        } else if let i = Int(id), i < g.options.count {
            item.select(g.options[i], in: g)
        }
    }

    func setFill(_ fill: Bool) {
        surface.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }

    // MARK: Picture in Picture

    var canPictureInPicture: Bool { pip?.isPictureInPicturePossible ?? false }

    func startPictureInPicture() { pip?.startPictureInPicture() }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated { self.pipActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated { self.pipActive = false }
    }

    nonisolated func pictureInPictureController(
        _ c: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { self.onRestoreFromPiP?() }
        completionHandler(true)
    }
}
