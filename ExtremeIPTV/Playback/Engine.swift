import UIKit

/// Which video engine plays a stream
enum EngineKind {
    case apple   // AVPlayer: .m3u8 (HLS) and .mp4 / .m4v / .mov. Picture in Picture and AirPlay video.
    case vlc     // VLCKit: everything else (.ts live streams, .mkv, .avi, ...)

    var label: String { self == .apple ? "Apple player" : "VLC" }

    static func forExtension(_ ext: String) -> EngineKind {
        ["m3u8", "mp4", "m4v", "mov"].contains(ext.lowercased()) ? .apple : .vlc
    }
}

struct TrackOption: Identifiable, Hashable {
    let id: String
    let name: String
    let selected: Bool
}

struct EngineFailure {
    let message: String
    var httpStatus: Int?
}

/// What the player screen needs from either engine
@MainActor
protocol PlaybackEngine: AnyObject {
    /// The video picture
    var view: UIView { get }
    var onReady: (() -> Void)? { get set }
    var onFailed: ((EngineFailure) -> Void)? { get set }
    var onEnded: (() -> Void)? { get set }

    func start(url: URL, at seconds: Double)
    func play()
    func pause()
    func stop()
    func seek(to seconds: Double)

    var currentTime: Double { get }
    /// 0 for live TV (or when not known yet)
    var duration: Double { get }
    var isPlaying: Bool { get }
    var isBuffering: Bool { get }

    func tracks() async -> (audio: [TrackOption], subtitles: [TrackOption])
    func selectAudio(_ id: String)
    func selectSubtitle(_ id: String)
    /// Zoom to fill the screen (crops the edges) instead of showing the whole picture
    func setFill(_ fill: Bool)

    var canPictureInPicture: Bool { get }
    func startPictureInPicture()
}
