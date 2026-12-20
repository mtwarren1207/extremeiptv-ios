import Foundation
import SwiftUI

// Scores come from ESPN's public scoreboard feed (no account or key needed).

struct SportLeague: Hashable {
    let key: String
    let label: String
    let path: String
    let query: String

    var isCollege: Bool { query.contains("groups=") }

    static let all: [SportLeague] = [
        SportLeague(key: "cfb", label: "CFB", path: "football/college-football", query: "groups=80&limit=300"),
        SportLeague(key: "nfl", label: "NFL", path: "football/nfl", query: ""),
        SportLeague(key: "nba", label: "NBA", path: "basketball/nba", query: ""),
        SportLeague(key: "ncaab", label: "NCAAB", path: "basketball/mens-college-basketball", query: "groups=50&limit=300"),
        SportLeague(key: "mlb", label: "MLB", path: "baseball/mlb", query: ""),
        SportLeague(key: "nhl", label: "NHL", path: "hockey/nhl", query: ""),
    ]
}

/// An ESPN show: tapping it offers the channels that carry it
struct SportShow: Identifiable {
    var id: String { name }
    let name: String
    let blurb: String
    let nets: [String]
    let find: [String]

    static let all: [SportShow] = [
        SportShow(name: "SportsCenter", blurb: "Highlights and news, all day", nets: ["ESPN"], find: ["SPORTSCENTER", "SPORTS CENTER"]),
        SportShow(name: "First Take", blurb: "Daily sports debate", nets: ["ESPN2", "ESPN"], find: ["FIRST TAKE"]),
        SportShow(name: "Get Up", blurb: "Morning news and debate", nets: ["ESPN"], find: ["GET UP"]),
        SportShow(name: "The Pat McAfee Show", blurb: "Live talk and sports", nets: ["ESPN"], find: ["PAT MCAFEE", "MCAFEE"]),
        SportShow(name: "Pardon the Interruption", blurb: "Two-man sports debate", nets: ["ESPN"], find: ["PARDON THE INTERRUPTION", "PTI"]),
        SportShow(name: "Around the Horn", blurb: "Panel debate", nets: ["ESPN"], find: ["AROUND THE HORN"]),
        SportShow(name: "College GameDay", blurb: "Saturday college football preview", nets: ["ESPN"], find: ["GAMEDAY", "GAME DAY"]),
        SportShow(name: "SEC Nation", blurb: "SEC Network's road show", nets: ["SEC NETWORK"], find: ["SEC NATION"]),
        SportShow(name: "NFL Live", blurb: "Daily NFL talk", nets: ["ESPN2", "ESPN"], find: ["NFL LIVE"]),
        SportShow(name: "NBA Today", blurb: "Daily NBA talk", nets: ["ESPN"], find: ["NBA TODAY"]),
        SportShow(name: "Sunday NFL Countdown", blurb: "NFL pregame", nets: ["ESPN"], find: ["NFL COUNTDOWN"]),
        SportShow(name: "ESPNEWS", blurb: "Sports news around the clock", nets: ["ESPNEWS"], find: ["ESPNEWS"]),
        SportShow(name: "ESPN Channels", blurb: "ESPN, ESPN2, ESPNU, SEC and ACC Networks",
                  nets: ["ESPN", "ESPN2", "ESPNU", "SEC NETWORK", "ACC NETWORK"], find: []),
    ]

    func titleMatches(_ title: String) -> Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let t = title.uppercased()
        return find.contains { Pattern("(^|[^A-Z0-9])" + NSRegularExpression.escapedPattern(for: $0) + "([^A-Z0-9]|$)").matches(t) }
    }
}

/// A show that's on one of your channels right now (found from the channel guide)
struct LiveHit {
    let channel: Item
    let title: String
    let end: Date
}

struct Conference: Hashable, Identifiable {
    let id: String
    let name: String
}

struct SportTeam: Hashable {
    let name: String
    let abbr: String
    let logo: URL?
    let color: UInt32?
    let score: String
    let record: String
    let rank: Int
    let winner: Bool
}

struct SportGame: Identifiable, Hashable {
    let gameID: String
    let leagueKey: String
    let state: String          // "pre", "in" or "post"
    let statusText: String
    let start: Date
    let away: SportTeam
    let home: SportTeam
    let networks: [String]
    let situation: String
    let odds: String
    let possession: String     // "away", "home" or "" (football only)

    var id: String { leagueKey + ":" + gameID }
    var title: String { "\(away.name) at \(home.name)" }
}

/// A small wrapper so regular expressions read simply
struct Pattern {
    let rx: NSRegularExpression?
    init(_ p: String) { rx = try? NSRegularExpression(pattern: p) }
    func matches(_ s: String) -> Bool {
        rx?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
}

// MARK: - Talking to ESPN

enum SportsAPI {
    private static let base = "https://site.api.espn.com/apis/site/v2/sports/"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 10
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private static func json(_ url: String) async throws -> [String: Any] {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var req = URLRequest(url: u)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// The conferences of a college league, biggest first (college football also gets FCS)
    static func conferences(_ l: SportLeague) async throws -> [Conference] {
        let root = try await json(base + l.path + "/scoreboard/conferences")
        var out: [Conference] = []
        for case let o as [String: Any] in root["conferences"] as? [Any] ?? [] {
            let id = DetailsParser.text(o, "groupId", "id")
            let name = DetailsParser.text(o, "shortName", "name")
            if !id.isEmpty, !name.isEmpty, !out.contains(where: { $0.id == id }) {
                out.append(Conference(id: id, name: name))
            }
        }
        let priority = ["SEC", "Big Ten", "Big 12", "ACC", "Pac-12", "Big East", "American", "AAC", "Sun Belt",
                        "Mountain West", "MAC", "Mid-American", "Conference USA", "C-USA", "Atlantic 10", "A-10",
                        "WCC", "West Coast", "Independent"].map { $0.lowercased() }
        func rank(_ c: Conference) -> Int { priority.firstIndex(of: c.name.lowercased()) ?? 100 }
        let list = Array(out.filter { $0.id != "81" }.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element).prefix(16))
        if l.key == "cfb" {
            return Array(list.prefix(8)) + [Conference(id: "81", name: "FCS")] + Array(list.dropFirst(8))
        }
        return list
    }

    /// "All" in college football = FBS and FCS games together
    static func games(_ l: SportLeague, dayOffset: Int, group: String? = nil) async throws -> [SportGame] {
        let main = try await fetchOne(l, dayOffset: dayOffset, group: group)
        guard l.key == "cfb", group == nil else { return main }
        let fcs = (try? await fetchOne(l, dayOffset: dayOffset, group: "81")) ?? []
        let ids = Set(main.map(\.gameID))
        return main + fcs.filter { !ids.contains($0.gameID) }
    }

    private static func fetchOne(_ l: SportLeague, dayOffset: Int, group: String?) async throws -> [SportGame] {
        var params: [String] = []
        var query = l.query
        if let group, let r = query.range(of: #"groups=\d+"#, options: .regularExpression) {
            query.replaceSubrange(r, with: "groups=\(group)")
        }
        if !query.isEmpty { params.append(query) }
        if dayOffset != 0, let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: Date()) {
            params.append("dates=" + dayFormatter.string(from: day))
        }
        let url = base + l.path + "/scoreboard" + (params.isEmpty ? "" : "?" + params.joined(separator: "&"))
        let root = try await json(url)
        return (root["events"] as? [Any] ?? []).compactMap { ($0 as? [String: Any]).flatMap { parseGame($0, l.key) } }
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    private static let isoFormatters: [DateFormatter] = ["yyyy-MM-dd'T'HH:mm'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = $0
        return f
    }

    private static func parseDate(_ s: String) -> Date? {
        for f in isoFormatters { if let d = f.date(from: s) { return d } }
        return nil
    }

    private static func formatStart(_ d: Date?) -> String {
        guard let d else { return "TBD" }
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "h:mm a" : "EEE h:mm a"
        return f.string(from: d)
    }

    private static func parseTeam(_ c: [String: Any]) -> SportTeam {
        let t = c["team"] as? [String: Any]
        let name = DetailsParser.text(t, "shortDisplayName", "displayName", "name")
        let record = ((c["records"] as? [Any])?.first as? [String: Any]).map { DetailsParser.text($0, "summary") } ?? ""
        let rank = ((c["curatedRank"] as? [String: Any])?["current"] as? NSNumber)?.intValue ?? 99
        let hex = DetailsParser.text(t, "color").replacingOccurrences(of: "#", with: "")
        var score = ""
        if let s = c["score"] as? String { score = s } else if let n = c["score"] as? NSNumber { score = n.stringValue }
        return SportTeam(name: name.isEmpty ? "TBD" : name,
                         abbr: DetailsParser.text(t, "abbreviation").nilIfEmpty ?? name,
                         logo: DetailsParser.text(t, "logo").nilIfEmpty.flatMap(URL.init(string:)),
                         color: UInt32(hex, radix: 16),
                         score: score,
                         record: record,
                         rank: (1...25).contains(rank) ? rank : 0,
                         winner: (c["winner"] as? Bool) ?? false)
    }

    private static func parseGame(_ e: [String: Any], _ leagueKey: String) -> SportGame? {
        guard let comp = (e["competitions"] as? [Any])?.first as? [String: Any],
              let comps = comp["competitors"] as? [Any] else { return nil }
        var away: SportTeam?, home: SportTeam?
        var awayID = "", homeID = ""
        for case let c as [String: Any] in comps {
            let t = parseTeam(c)
            let tid = DetailsParser.text(c["team"] as? [String: Any], "id")
            if (c["homeAway"] as? String) == "home" { home = t; homeID = tid } else { away = t; awayID = tid }
        }
        guard let away, let home else { return nil }

        let st = (e["status"] as? [String: Any]) ?? (comp["status"] as? [String: Any])
        let type = st?["type"] as? [String: Any]
        let state = DetailsParser.text(type, "state").nilIfEmpty ?? "pre"
        let short = DetailsParser.text(type, "shortDetail")
        let typeName = DetailsParser.text(type, "name")
        let start = parseDate((e["date"] as? String) ?? "")
        let statusText: String
        if state == "pre" && ["POSTPONED", "CANCELED", "SUSPENDED"].contains(where: typeName.contains) {
            statusText = short
        } else if state == "pre" {
            statusText = formatStart(start)
        } else {
            statusText = short.nilIfEmpty ?? DetailsParser.text(type, "detail")
        }

        var nets: [String] = []
        for case let b as [String: Any] in comp["broadcasts"] as? [Any] ?? [] {
            for case let n as String in b["names"] as? [Any] ?? [] where !n.isEmpty && !nets.contains(n) {
                nets.append(n)
            }
        }
        if nets.isEmpty {
            for case let g as [String: Any] in comp["geoBroadcasts"] as? [Any] ?? [] {
                let n = DetailsParser.text(g["media"] as? [String: Any], "shortName")
                if !n.isEmpty && !nets.contains(n) { nets.append(n) }
            }
        }

        let sit = comp["situation"] as? [String: Any]
        let situation = DetailsParser.text(sit, "downDistanceText", "shortDownDistanceText")
        let poss = DetailsParser.text(sit, "possession")
        var possession = ""
        if state == "in" && !poss.isEmpty {
            if poss == homeID { possession = "home" } else if poss == awayID { possession = "away" }
        }
        var odds = ""
        if let o = (comp["odds"] as? [Any])?.first as? [String: Any] {
            let d = DetailsParser.text(o, "details")
            let ou = DetailsParser.text(o, "overUnder")
            odds = [d, ou.isEmpty || ou == "0.0" ? "" : "O/U \(ou)"].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        }

        return SportGame(gameID: DetailsParser.text(e, "id"), leagueKey: leagueKey, state: state,
                         statusText: statusText, start: start ?? .distantFuture, away: away, home: home,
                         networks: nets, situation: situation, odds: odds, possession: possession)
    }
}

// MARK: - Finding the channel that carries a network

/// What channel matching needs to know about your Live TV
struct ChannelPool {
    let channels: [Item]
    let titles: [String: String]         // your name for a channel (uppercased), when renamed
    let categoryNames: [String: String]  // category id -> name (uppercased)
    let favorites: [String]
    let recents: [String]
    let dead: Set<String>

    func names(_ ch: Item) -> [String] {
        let a = ch.name.uppercased()
        if let b = titles[ch.id], b != a { return [a, b] }
        return [a]
    }
}

enum ChannelMatcher {
    private static let streamOnly: Set<String> = ["PEACOCK", "PRIME VIDEO", "AMAZON PRIME VIDEO", "APPLE TV", "NETFLIX",
                                                 "YOUTUBE", "PARAMOUNT+", "MAX", "FUBO"]

    private static let aliases: [String: String] = [
        "SEC NETWORK": "SEC NETWORK|SECN|SEC NET",
        "ACC NETWORK": "ACC NETWORK|ACCN|ACC NET",
        "BIG TEN NETWORK": "BIG TEN NETWORK|BTN",
        "BTN": "BIG TEN NETWORK|BTN",
        "FS1": "FS1|FOX SPORTS 1",
        "FS2": "FS2|FOX SPORTS 2",
        "CBSSN": "CBSSN|CBS SPORTS NETWORK",
        "NFL NETWORK": "NFL NETWORK|NFLN",
        "NBA TV": "NBA TV|NBATV",
        "MLB NETWORK": "MLB NETWORK|MLBN",
        "NHL NETWORK": "NHL NETWORK|NHLN",
        "TRUTV": "TRUTV",
        "ESPN2": "ESPN2|ESPN 2|ESPN-2",
        "ESPNU": "ESPNU|ESPN U|ESPN-U",
        "ESPNEWS": "ESPNEWS|ESPN NEWS",
    ]

    private static let collegeNets = "(^|[^A-Z0-9])(SEC NETWORK|SEC NET|SECN|ACC NETWORK|ACC NET|ACCN|BIG TEN NETWORK|BTN|LONGHORN NETWORK)([^A-Z0-9]|$)"

    /// Channels that share a word with a network but are something else
    private static let exclude: [String: Pattern] = [
        "ESPN": Pattern(#"ESPN[ -]?(2|U([^A-Z0-9]|$)|NEWS|DEPORTES|CLASSIC|\+)|"# + collegeNets),
        "ESPN2": Pattern(collegeNets),
        "ESPNU": Pattern(collegeNets),
        "ESPNEWS": Pattern(collegeNets),
        "FOX": Pattern("FOX (NEWS|BUSINESS|SOUL|WEATHER|MOVIES|SPORTS|DEPORTES)|FOXTEL|FOX ?ONE"),
        "CBS": Pattern("CBS (SPORTS|NEWS)"),
        "NBC": Pattern("NBC (SPORTS|NEWS)"),
        "ABC": Pattern("ABC (NEWS|FAMILY)"),
    ]

    /// ESPN-family networks are matched by exact name, so ESPN never picks up "ESPN - SEC", "ESPN PPV", "ESPN 3"…
    private static let strict: [String: [[String]]] = [
        "ESPN": [["ESPN"], ["ESPN", "1"]],
        "ESPN2": [["ESPN2"], ["ESPN", "2"]],
        "ESPNU": [["ESPNU"], ["ESPN", "U"]],
        "ESPNEWS": [["ESPNEWS"], ["ESPN", "NEWS"]],
    ]
    private static let noise: Set<String> = ["US", "USA", "UK", "CA", "CAN", "NA", "HD", "FHD", "UHD", "SD", "4K", "RAW",
                                            "FPS", "60FPS", "50FPS", "HEVC", "H265", "H264", "VIP", "PRIME", "LIVE", "TV", "CHANNEL"]
    private static let glued = ["FHD", "UHD", "HD", "SD", "4K"]

    /// "USA" is also a country prefix on many channel names, so USA Network is matched by the whole cleaned-up name
    private static let usaNames: Set<String> = ["USA NETWORK", "USA NET", "USA"]
    private static let usaForms: [[String]] = [
        ["USA"], ["USA", "USA"], ["USA", "NETWORK"], ["USA", "USA", "NETWORK"], ["USA", "NET"],
        ["USA", "NETWORK", "EAST"], ["USA", "NETWORK", "WEST"], ["USA", "EAST"], ["USA", "WEST"],
    ]
    private static let localNets: Set<String> = ["FOX", "ABC", "CBS", "NBC", "CW"]
    private static let foxOne = Pattern("FOX ?ONE")
    private static let nflCategory = Pattern("SPORTS\\s*[-\u{2013}\u{2014}:|]\\s*NFL")

    static func isStreamOnly(_ net: String) -> Bool {
        let n = net.trimmingCharacters(in: .whitespaces).uppercased()
        return streamOnly.contains(n) || n.hasSuffix("+")
    }

    private static func networkPattern(_ net: String) -> Pattern? {
        let n = net.trimmingCharacters(in: .whitespaces).uppercased()
        if n.isEmpty || isStreamOnly(n) { return nil }
        let alt = aliases[n] ?? NSRegularExpression.escapedPattern(for: n)
        // also accepts a quality tag glued on, such as FOXHD or FOX4K
        return Pattern("(^|[^A-Z0-9])(\(alt))(HD|FHD|UHD|SD|4K)?([^A-Z0-9]|$)")
    }

    private static func tokens(_ title: String, keepUSA: Bool = false) -> [String] {
        let t = title.uppercased().replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)"#, with: " ", options: .regularExpression)
        var out: [String] = []
        for raw in t.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }) {
            var w = String(raw)
            var cut = true
            while cut {
                cut = false
                for g in glued where w.count > g.count && w.hasSuffix(g) {
                    w.removeLast(g.count)
                    cut = true
                    break
                }
            }
            if !noise.contains(w) || (keepUSA && w == "USA") { out.append(w) }
        }
        return out
    }

    /// Your channels that carry a network, best first (favorites, then recently watched…), at most 8
    static func channels(for net: String, in pool: ChannelPool) -> [Item] {
        let key = net.trimmingCharacters(in: .whitespaces).uppercased()
        let found = find(key, net, pool)
        // channels that keep failing go last
        return found.enumerated().sorted {
            (pool.dead.contains($0.element.id) ? 1 : 0, $0.offset) < (pool.dead.contains($1.element.id) ? 1 : 0, $1.offset)
        }.map(\.element)
    }

    private static func find(_ key: String, _ net: String, _ pool: ChannelPool) -> [Item] {
        if usaNames.contains(key) {
            let favs = Set(pool.favorites)
            return Array(pool.channels
                .filter { ch in pool.names(ch).contains { usaForms.contains(tokens($0, keepUSA: true)) } }
                .sorted { ((favs.contains($0.id) ? 0 : 1), $0.name.count) < ((favs.contains($1.id) ? 0 : 1), $1.name.count) }
                .prefix(8))
        }
        if let forms = strict[key] {
            return Array(pool.channels
                .filter { ch in pool.names(ch).contains { forms.contains(tokens($0)) } }
                .sorted { $0.name.count < $1.name.count }
                .prefix(8))
        }
        guard let rx = networkPattern(net) else { return [] }
        let ex = exclude[key]
        let local = localNets.contains(key)
        func inNetCategory(_ ch: Item) -> Bool {
            local && rx.matches(pool.categoryNames[ch.categoryID] ?? "")
        }
        let favs = Set(pool.favorites)
        let hits = pool.channels.filter { ch in
            let names = pool.names(ch)
            if key == "FOX" && foxOne.matches(pool.categoryNames[ch.categoryID] ?? "") { return false }   // never the Fox One feeds
            guard names.contains(where: rx.matches) || inNetCategory(ch) else { return false }
            return ex.map { e in !names.contains(where: e.matches) } ?? true
        }
        func rank(_ ch: Item) -> (Int, Int, Int, Int) {
            (favs.contains(ch.id) ? 0 : 1,
             pool.recents.firstIndex(of: ch.id) ?? Int.max,
             inNetCategory(ch) ? 0 : 1,
             ch.name.count)
        }
        return Array(hits.sorted { rank($0) < rank($1) }.prefix(8))
    }

    /// NFL games only on a streaming service (such as Netflix) are looked for in your "SPORTS - NFL"
    /// category, by the teams' names in the channel title
    static func nflStreamChannels(_ g: SportGame, in pool: ChannelPool) -> [Item] {
        let candidates = pool.channels.filter { nflCategory.matches(pool.categoryNames[$0.categoryID] ?? "") }
        guard !candidates.isEmpty else { return [] }
        func teamPattern(_ t: SportTeam) -> Pattern {
            let full = t.name.trimmingCharacters(in: .whitespaces).uppercased()
            let nick = full.split(separator: " ").last.map(String.init) ?? full
            var parts: [String] = []
            if nick.count >= 3 { parts.append(NSRegularExpression.escapedPattern(for: nick)) }
            if full.count >= 3 { parts.append(NSRegularExpression.escapedPattern(for: full)) }
            if t.abbr.count >= 2 { parts.append(NSRegularExpression.escapedPattern(for: t.abbr.uppercased())) }
            return Pattern("(^|[^A-Z0-9])(" + parts.joined(separator: "|") + ")([^A-Z0-9]|$)")
        }
        let a = teamPattern(g.away), h = teamPattern(g.home)
        let scored = candidates.map { ch -> (Item, Int) in
            let names = pool.names(ch)
            return (ch, (names.contains(where: a.matches) ? 1 : 0) + (names.contains(where: h.matches) ? 1 : 0))
        }
        let hits = scored.filter { $0.1 > 0 }
            .sorted { (-$0.1, $0.0.name.count) < (-$1.1, $1.0.name.count) }
            .map(\.0)
        if !hits.isEmpty { return Array(hits.prefix(6)) }
        // No team name in the title: channels named for the streaming service
        let nets = g.networks.filter(isStreamOnly).map { $0.uppercased() }
        return Array(candidates.filter { ch in nets.contains { ch.name.uppercased().contains($0) } }.prefix(4))
    }
}
