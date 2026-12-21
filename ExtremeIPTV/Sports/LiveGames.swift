import ActivityKit
import BackgroundTasks
import Foundation
import ImageIO
import Observation
import UIKit

/// Live Activities: the live score of a followed game on the Lock Screen and in the Dynamic Island.
/// Without a push server, scores update while the app runs (open or playing in the background),
/// plus now and then when iOS wakes the app in the background.
@MainActor
@Observable
final class LiveGames {
    static let shared = LiveGames()
    nonisolated static let refreshTaskID = "com.micah.extremeiptv.scores"

    /// "league:gameID" of every game on the Lock Screen
    private(set) var followed: Set<String> = []
    private(set) var lastError: String?

    /// Games started automatically today, so a game you stopped doesn't come back
    @ObservationIgnored private var autoStarted: Set<String>

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: "liveGames_auto") as? [String: Double] ?? [:]
        let dayAgo = Date().timeIntervalSince1970 - 86400
        autoStarted = Set(saved.filter { $0.value > dayAgo }.keys)
        reload()
    }

    func clearError() { lastError = nil }

    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
    var isEmpty: Bool { Activity<GameActivityAttributes>.activities.isEmpty }

    private static func key(_ league: String, _ id: String) -> String { "\(league):\(id)" }

    func reload() {
        followed = Set(Activity<GameActivityAttributes>.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map { Self.key($0.attributes.leagueKey, $0.attributes.gameID) })
    }

    func isFollowing(_ g: SportGame) -> Bool { followed.contains(Self.key(g.leagueKey, g.gameID)) }

    /// League keys of followed games (their scores need checking even if no team is pinned)
    var followedLeagues: Set<String> {
        Set(Activity<GameActivityAttributes>.activities.map(\.attributes.leagueKey))
    }

    // MARK: Start / stop

    @discardableResult
    func follow(_ g: SportGame) -> Bool {
        guard g.state != "post" else { return false }
        guard enabled else {
            lastError = "Live Activities are turned off for this app. Turn them on in iPhone Settings → Extreme IPTV → Live Activities."
            return false
        }
        guard !isFollowing(g) else { return true }
        let label = SportLeague.all.first { $0.key == g.leagueKey }?.label ?? g.leagueKey.uppercased()
        let attrs = GameActivityAttributes(
            leagueKey: g.leagueKey, gameID: g.gameID, leagueLabel: label,
            awayName: g.away.name, awayAbbr: g.away.abbr, awayColor: g.away.color,
            homeName: g.home.name, homeAbbr: g.home.abbr, homeColor: g.home.color,
            network: g.networks.first(where: { !ChannelMatcher.isStreamOnly($0) }) ?? g.networks.first ?? "")
        do {
            _ = try Activity.request(attributes: attrs, content: content(g), pushType: nil)
            lastError = nil
            reload()
            Task { await Self.saveLogos(g) }
            return true
        } catch {
            lastError = "Couldn't start the Live Activity (\(error.localizedDescription))."
            return false
        }
    }

    func stop(_ g: SportGame) {
        let k = Self.key(g.leagueKey, g.gameID)
        for act in Activity<GameActivityAttributes>.activities
        where Self.key(act.attributes.leagueKey, act.attributes.gameID) == k {
            Task { await act.end(nil, dismissalPolicy: .immediate) }
        }
        followed.remove(k)
    }

    func toggle(_ g: SportGame) {
        if isFollowing(g) { stop(g) } else { follow(g) }
    }

    /// Pinned teams' games start by themselves when they go live (once a day per game, app in front only)
    func autoStart(_ games: [SportGame], pinned: (SportGame) -> Bool) {
        guard enabled, UIApplication.shared.applicationState == .active else { return }
        for g in games where g.state == "in" && pinned(g) {
            let k = Self.key(g.leagueKey, g.gameID)
            guard !autoStarted.contains(k), !followed.contains(k) else { continue }
            if follow(g) {
                autoStarted.insert(k)
                var saved = UserDefaults.standard.dictionary(forKey: "liveGames_auto") as? [String: Double] ?? [:]
                saved[k] = Date().timeIntervalSince1970
                UserDefaults.standard.set(saved, forKey: "liveGames_auto")
            }
        }
    }

    // MARK: Updating

    private func content(_ g: SportGame) -> ActivityContent<GameActivityAttributes.ContentState> {
        let state = GameActivityAttributes.ContentState(
            awayScore: g.away.score.isEmpty ? "0" : g.away.score,
            homeScore: g.home.score.isEmpty ? "0" : g.home.score,
            state: g.state, status: g.statusText, situation: g.situation,
            possession: g.possession, updated: Date())
        // shown as "stale" (with the update time) if no fresh score arrives within 3 minutes of a live game
        let stale = g.state == "in" ? Date().addingTimeInterval(180) : nil
        return ActivityContent(state: state, staleDate: stale, relevanceScore: g.state == "in" ? 100 : 50)
    }

    /// Puts fresh scores into the matching Live Activities; a finished game stays 10 minutes
    func update(with games: [SportGame]) async {
        for act in Activity<GameActivityAttributes>.activities {
            guard let g = games.first(where: { $0.leagueKey == act.attributes.leagueKey && $0.gameID == act.attributes.gameID })
            else { continue }
            let c = content(g)
            if g.state == "post" {
                await act.end(c, dismissalPolicy: .after(Date().addingTimeInterval(600)))
            } else if c.state != act.content.state || act.activityState == .stale {
                await act.update(c)
            }
        }
        reload()
    }

    /// Fetches the scores of every followed game's league and updates them (also used in the background)
    func refreshAll() async {
        let acts = Activity<GameActivityAttributes>.activities
        guard !acts.isEmpty else { return }
        var games: [SportGame] = []
        for l in SportLeague.all where Set(acts.map(\.attributes.leagueKey)).contains(l.key) {
            games += (try? await SportsAPI.games(l, dayOffset: 0)) ?? []
            // a late game can still be listed under yesterday
            let ids = Set(acts.filter { $0.attributes.leagueKey == l.key }.map(\.attributes.gameID))
            if !ids.isSubset(of: Set(games.map(\.gameID))) {
                games += (try? await SportsAPI.games(l, dayOffset: -1)) ?? []
            }
        }
        await update(with: games)
    }

    // MARK: Background refresh (when iOS allows it)

    nonisolated static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            let work = Task { @MainActor in
                await LiveGames.shared.refreshAll()
                LiveGames.shared.scheduleBackgroundRefresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    func scheduleBackgroundRefresh() {
        guard !isEmpty else { return }
        let req = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        req.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    // MARK: Logos for the widget

    /// Saves small copies of both logos in the shared folder (skipped if there is no App Group)
    private static func saveLogos(_ g: SportGame) async {
        guard let folder = LogoStore.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for t in [g.away, g.home] {
            guard let url = t.logo, let dest = LogoStore.file(g.leagueKey, t.abbr),
                  !FileManager.default.fileExists(atPath: dest.path),
                  let result = try? await URLSession.shared.data(from: url),
                  let src = CGImageSourceCreateWithData(result.0 as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceThumbnailMaxPixelSize: 120,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                  ] as CFDictionary),
                  let png = UIImage(cgImage: cg).pngData() else { continue }
            try? png.write(to: dest, options: .atomic)
        }
    }
}
