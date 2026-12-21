import Foundation
import Observation

/// A "your team scored" banner
struct ScoreAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let line: String
}

/// Everything the Sports tab shows, kept while the app is open
@MainActor
@Observable
final class SportsModel {
    enum Tab: Hashable {
        case myTeams
        case league(SportLeague)
        case shows
    }

    var tab: Tab = .league(SportLeague.all[0])
    var dayOffset = 0
    var conference: String?
    private(set) var games: [SportGame] = []
    private(set) var loadedKey = ""
    private(set) var loading = false
    private(set) var error: String?
    private(set) var updatedAt: Date?
    private(set) var conferences: [String: [Conference]] = [:]
    private(set) var showHits: [String: [LiveHit]] = [:]
    private(set) var showsChecked = false
    private(set) var showsLoading = false

    private(set) var sortByRank = UserDefaults.standard.bool(forKey: "sports_sortByRank")
    private(set) var pins: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "sports_pins") ?? [])

    /// The "your team scored" banner on screen
    var alert: ScoreAlert?

    /// Your Live TV (set by the app)
    @ObservationIgnored var liveLibrary: () -> SectionLibrary? = { nil }
    /// Live channel playing right now (a game on it never gets a score banner)
    @ObservationIgnored var playingChannel: () -> String? = { nil }
    @ObservationIgnored var isDead: (String) -> Bool = { _ in false }

    @ObservationIgnored private var matchCache: [String: [Item]] = [:]
    @ObservationIgnored private var matchSignature = -1
    @ObservationIgnored private var lastScore: [String: Int] = [:]
    @ObservationIgnored private var scoreWatch: Task<Void, Never>?

    var viewKey: String {
        switch tab {
        case .myTeams: "mine|\(dayOffset)"
        case .league(let l): "\(l.key)|\(dayOffset)|\(conference ?? "")"
        case .shows: "shows"
        }
    }

    // MARK: Pins (My Teams)

    private func pinKey(_ g: SportGame, _ t: SportTeam) -> String { "\(g.leagueKey):\(t.abbr)" }
    func isPinned(_ g: SportGame, _ t: SportTeam) -> Bool { pins.contains(pinKey(g, t)) }
    func involvesPinned(_ g: SportGame) -> Bool { isPinned(g, g.away) || isPinned(g, g.home) }

    func togglePin(_ g: SportGame, _ t: SportTeam) {
        let k = pinKey(g, t)
        if pins.contains(k) { pins.remove(k) } else { pins.insert(k) }
        UserDefaults.standard.set(Array(pins), forKey: "sports_pins")
        games = sorted(tab == .myTeams ? games.filter(involvesPinned) : games)
        startScoreWatch()
    }

    func toggleSort() {
        sortByRank.toggle()
        UserDefaults.standard.set(sortByRank, forKey: "sports_sortByRank")
        games = sorted(games)
    }

    private func bestRank(_ g: SportGame) -> Int {
        [g.away.rank, g.home.rank].filter { $0 > 0 }.min() ?? 99
    }

    /// Live first, then upcoming, then finals; optionally ranked teams first; then by time
    private func sorted(_ list: [SportGame]) -> [SportGame] {
        func order(_ s: String) -> Int { s == "in" ? 0 : s == "pre" ? 1 : 2 }
        return list.sorted {
            (order($0.state), sortByRank ? bestRank($0) : 0, $0.start, $0.id)
                < (order($1.state), sortByRank ? bestRank($1) : 0, $1.start, $1.id)
        }
    }

    // MARK: Loading

    /// Loads the games for the current tab and day. Clears the list only when the view really changed.
    func refresh(silent: Bool) async {
        let key = viewKey
        if loadedKey != key {
            games = []
            loadedKey = key
            error = nil
        }
        let leagues: [SportLeague]
        let group: String?
        switch tab {
        case .shows: return
        case .myTeams:
            let keys = Set(pins.map { String($0.split(separator: ":").first ?? "") })
            leagues = SportLeague.all.filter { keys.contains($0.key) }
            group = nil
        case .league(let l):
            leagues = [l]
            group = conference
        }
        if !silent { loading = true }
        defer { if loadedKey == key { loading = false } }
        let offset = dayOffset
        do {
            var all: [SportGame] = []
            try await withThrowingTaskGroup(of: [SportGame].self) { group2 in
                for l in leagues {
                    group2.addTask {
                        do { return try await SportsAPI.games(l, dayOffset: offset, group: group) }
                        catch { if leagues.count == 1 { throw error } else { return [] } }
                    }
                }
                for try await list in group2 { all += list }
            }
            await LiveGames.shared.update(with: all)
            guard loadedKey == key else { return }
            games = sorted(tab == .myTeams ? all.filter(involvesPinned) : all)
            error = nil
            updatedAt = Date()
        } catch {
            guard loadedKey == key, !(error is CancellationError) else { return }
            self.error = "Couldn't load scores (\(friendlyMessage(error))). Trying again soon."
        }
    }

    /// Conference buttons for a college league (loaded once)
    func loadConferences(_ l: SportLeague) async {
        guard l.isCollege, conferences[l.key] == nil else { return }
        if let list = try? await SportsAPI.conferences(l) { conferences[l.key] = list }
    }

    // MARK: Matching games to your channels

    private func pool() -> ChannelPool? {
        guard let lib = liveLibrary() else { return nil }
        let channels = lib.items.filter { !lib.hidden.contains($0.id) }
        var names: [String: String] = [:]
        for c in lib.categories { names[c.id] = c.name.uppercased() }
        var titles: [String: String] = [:]
        for (id, n) in lib.itemNames where !n.isEmpty { titles[id] = n.uppercased() }
        return ChannelPool(channels: channels, titles: titles, categoryNames: names,
                           favorites: lib.favorites, recents: lib.recents,
                           dead: Set(channels.map(\.id).filter(isDead)))
    }

    private func checkSignature() {
        guard let lib = liveLibrary() else { return }
        let sig = lib.items.count &* 31 &+ lib.hidden.count &* 7 &+ lib.favorites.count
        if sig != matchSignature {
            matchCache = [:]
            matchSignature = sig
        }
    }

    /// Your channels that carry a network
    func channels(for net: String) -> [Item] {
        checkSignature()
        if let c = matchCache[net] { return c }
        guard let p = pool() else { return [] }
        let found = ChannelMatcher.channels(for: net, in: p)
        matchCache[net] = found
        return found
    }

    /// NFL games only on a streaming service: matching channels from your "SPORTS - NFL" category
    func streamChannels(_ g: SportGame) -> [Item] {
        guard g.leagueKey == "nfl", g.networks.contains(where: ChannelMatcher.isStreamOnly) else { return [] }
        checkSignature()
        let key = "NFLX:" + g.gameID
        if let c = matchCache[key] { return c }
        guard let p = pool() else { return [] }
        let found = ChannelMatcher.nflStreamChannels(g, in: p)
        matchCache[key] = found
        return found
    }

    func haveNetwork(_ net: String, _ g: SportGame) -> Bool {
        !channels(for: net).isEmpty || (ChannelMatcher.isStreamOnly(net) && !streamChannels(g).isEmpty)
    }

    /// Choices for "Watch": (label, channel), at most 10
    func watchOptions(_ g: SportGame) -> [(String, Item)] {
        var out: [(String, Item)] = []
        for n in g.networks {
            for ch in channels(for: n).prefix(4) where !out.contains(where: { $0.1.id == ch.id }) { out.append((n, ch)) }
        }
        let label = g.networks.first(where: ChannelMatcher.isStreamOnly) ?? "Stream"
        for ch in streamChannels(g) where !out.contains(where: { $0.1.id == ch.id }) { out.append((label, ch)) }
        return Array(out.prefix(10))
    }

    func emptyWatchMessage(_ g: SportGame) -> String {
        let streamOnly = g.networks.filter(ChannelMatcher.isStreamOnly)
        if g.networks.isEmpty { return "No TV channel is listed for this game yet." }
        if streamOnly.count == g.networks.count {
            return "This game is streaming only (\(streamOnly.joined(separator: ", ")))."
        }
        return "None of your live channels match \(g.networks.joined(separator: ", ")). Try searching Live TV for the network name."
    }

    func showOptions(_ sh: SportShow) -> [(String, Item)] {
        var out: [(String, Item)] = []
        for h in showHits[sh.name] ?? [] where !out.contains(where: { $0.1.id == h.channel.id }) {
            out.append(("On now: \(h.title)", h.channel))
        }
        for f in sh.find {
            for ch in channels(for: f).prefix(3) where !out.contains(where: { $0.1.id == ch.id }) { out.append((sh.name, ch)) }
        }
        for n in sh.nets {
            for ch in channels(for: n).prefix(3) where !out.contains(where: { $0.1.id == ch.id }) { out.append((n, ch)) }
        }
        return Array(out.prefix(10))
    }

    // MARK: ESPN shows on now (from your channel guide)

    func checkShows() async {
        guard let lib = liveLibrary() else { return }
        showsLoading = true
        defer { showsLoading = false }
        var perShow: [String: [Item]] = [:]
        var candidates: [Item] = []
        for sh in SportShow.all where !sh.find.isEmpty {
            var chs: [Item] = []
            for f in sh.find { chs += channels(for: f).prefix(3) }
            for n in sh.nets { chs += channels(for: n).prefix(3) }
            var seen = Set<String>()
            chs = chs.filter { seen.insert($0.id).inserted }
            perShow[sh.name] = chs
            for c in chs where !candidates.contains(where: { $0.id == c.id }) { candidates.append(c) }
        }
        let account = lib.account
        var programs: [String: [Program]] = [:]
        var i = 0
        while i < candidates.count {
            let batch = candidates[i..<min(i + 6, candidates.count)]
            await withTaskGroup(of: (String, [Program]).self) { group in
                for ch in batch {
                    group.addTask { (ch.id, (try? await Details.guide(account, streamID: ch.id)) ?? []) }
                }
                for await (id, list) in group { programs[id] = list }
            }
            i += 6
        }
        let now = Date()
        var out: [String: [LiveHit]] = [:]
        for sh in SportShow.all {
            var hits: [LiveHit] = []
            for ch in perShow[sh.name] ?? [] {
                for p in programs[ch.id] ?? [] where p.start <= now && now < p.end && sh.titleMatches(p.title) {
                    hits.append(LiveHit(channel: ch, title: p.title, end: p.end))
                }
            }
            if !hits.isEmpty { out[sh.name] = hits }
        }
        showHits = out
        showsChecked = true
    }

    // MARK: Score alerts (only for pinned teams, only while the app is open)

    /// Checks pinned teams' scores (alerts, automatic Live Activities) and followed games, every 30 s while the app runs
    func startScoreWatch() {
        guard scoreWatch == nil, !pins.isEmpty || !LiveGames.shared.isEmpty else { return }
        scoreWatch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            while !Task.isCancelled {
                await self?.checkScores()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func stopScoreWatch() {
        scoreWatch?.cancel()
        scoreWatch = nil
    }

    private func checkScores() async {
        let live = LiveGames.shared
        let keys = Set(pins.map { String($0.split(separator: ":").first ?? "") }).union(live.followedLeagues)
        guard !keys.isEmpty else { return }
        for l in SportLeague.all where keys.contains(l.key) {
            guard let list = try? await SportsAPI.games(l, dayOffset: 0) else { continue }
            live.autoStart(list, pinned: involvesPinned)
            await live.update(with: list)
            let playing = playingChannel()
            for g in list {
                let watched = playing.map { id in watchOptions(g).contains { $0.1.id == id } } ?? false
                for t in [g.away, g.home] where isPinned(g, t) {
                    let k = "\(g.id):\(t.abbr)"
                    if g.state == "pre" { lastScore[k] = 0; continue }
                    guard g.state == "in", let now = Int(t.score.trimmingCharacters(in: .whitespaces)) else { continue }
                    let before = lastScore[k]
                    lastScore[k] = now
                    if let before, now > before, !watched { showAlert(g, t, now - before) }
                }
            }
        }
    }

    private func showAlert(_ g: SportGame, _ t: SportTeam, _ points: Int) {
        let a = ScoreAlert(title: "\(t.name) scored (+\(points))",
                           line: "\(g.away.abbr) \(g.away.score)  –  \(g.home.abbr) \(g.home.score)    \(g.statusText)")
        alert = a
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(9))
            if self?.alert?.id == a.id { self?.alert = nil }
        }
    }
}
