import ActivityKit
import Foundation

/// Tapping a Live Activity opens extremeiptv://game?league=nfl&id=401… — this finds the game and plays it
extension AppModel {
    func openLink(_ url: URL) {
        guard url.scheme == "extremeiptv", url.host == "game",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let league = items.first(where: { $0.name == "league" })?.value,
              let id = items.first(where: { $0.name == "id" })?.value,
              active != nil else { return }
        Task { await playGame(league: league, id: id) }
    }

    /// Plays the best matching channel (favorites first, failing channels last).
    /// If nothing matches, the game's channel list opens with the reason.
    func playGame(league: String, id: String) async {
        guard let lib = library(.live) else { return }
        lib.start()
        // right after the app starts, the saved channel list takes a moment to load
        for _ in 0..<40 where lib.items.isEmpty {
            try? await Task.sleep(for: .milliseconds(150))
        }

        var game: SportGame?
        if let l = SportLeague.all.first(where: { $0.key == league }) {
            for day in [0, -1] where game == nil {
                game = (try? await SportsAPI.games(l, dayOffset: day))?.first { $0.gameID == id }
            }
        }

        var options: [(String, Item)] = []
        var title = ""
        if let game {
            await LiveGames.shared.update(with: [game])
            options = sports.watchOptions(game)
            title = game.title
        } else if let act = Activity<GameActivityAttributes>.activities.first(where: {
            $0.attributes.leagueKey == league && $0.attributes.gameID == id
        }) {
            // no internet for the scores: use the network saved with the Live Activity
            let a = act.attributes
            title = "\(a.awayName) at \(a.homeName)"
            options = sports.channels(for: a.network).map { (a.network, $0) }
        }

        // already watching one of its channels: just show the player
        if let current = player.item, current.kind == .live, options.contains(where: { $0.1.id == current.id }) {
            player.presentation = .full
            return
        }
        guard let first = options.first else {
            if let game { noChannelGame = game } else { linkMessage = "Couldn't find this game. Check your internet connection and try again." }
            return
        }
        func playItem(_ c: Item) -> PlayItem {
            PlayItem(kind: .live, id: c.id, title: lib.title(c), subtitle: title, art: c.artURL)
        }
        player.open(playItem(first.1), queue: options.map { playItem($0.1) })
    }
}
