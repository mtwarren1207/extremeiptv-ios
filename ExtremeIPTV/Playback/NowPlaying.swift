import MediaPlayer
import UIKit

/// The title and play/pause controls on the Lock Screen and in Control Center
@MainActor
enum NowPlaying {
    static func attach(_ p: PlayerController) {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak p] _ in
            MainActor.assumeIsolated { p?.resume() }
            return .success
        }
        c.pauseCommand.addTarget { [weak p] _ in
            MainActor.assumeIsolated { p?.pause() }
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak p] _ in
            MainActor.assumeIsolated { p?.togglePlay() }
            return .success
        }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak p] _ in
            MainActor.assumeIsolated { p?.skip(by: 10) }
            return .success
        }
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.addTarget { [weak p] _ in
            MainActor.assumeIsolated { p?.skip(by: -10) }
            return .success
        }
        c.changePlaybackPositionCommand.addTarget { [weak p] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            MainActor.assumeIsolated { p?.seek(to: t) }
            return .success
        }
    }

    static func update(_ p: PlayerController) {
        guard let item = p.item else {
            clear()
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPNowPlayingInfoPropertyPlaybackRate: p.isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyIsLiveStream: item.kind == .live,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
        if let s = item.subtitle { info[MPMediaItemPropertyArtist] = s }
        if p.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = p.duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = p.currentTime
        }
        if let url = item.art,
           let img = ImageLoader.shared.cached(url, maxPixel: 160) ?? ImageLoader.shared.cached(url, maxPixel: 500) {
            info[MPMediaItemPropertyArtwork] = artwork(img)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        let c = MPRemoteCommandCenter.shared()
        let seekable = p.duration > 0
        c.skipForwardCommand.isEnabled = seekable
        c.skipBackwardCommand.isEnabled = seekable
        c.changePlaybackPositionCommand.isEnabled = seekable
    }

    static func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Made outside the main actor: iOS asks for the picture from another thread
    nonisolated private static func artwork(_ img: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: img.size) { _ in img }
    }
}
