import CryptoKit
import Foundation

/// What the server says about a movie or series (get_vod_info / get_series_info)
struct ItemInfo: Equatable {
    var plot = ""
    var year = ""
    var genre = ""
    var rating = ""
    var duration = ""
    var cast = ""
    var director = ""
    var cover: URL?
    var backdrop: URL?
    /// Movies: the file type, when the list didn't say
    var ext: String?

    /// "2019  ·  Drama, Crime  ·  ★ 7.4  ·  1h 52m"
    var meta: String {
        [year, genre, rating.isEmpty ? "" : "★ \(rating)", duration]
            .filter { !$0.isEmpty }
            .joined(separator: "  ·  ")
    }
}

/// One episode of a series
struct Episode: Identifiable, Hashable {
    let id: String
    let number: Int
    let season: String
    let title: String
    let ext: String?
    let plot: String
    let duration: String
    let durationSeconds: Double
    let image: URL?

    /// "S1 E3"
    var code: String { "S\(season) E\(number)" }
}

struct SeriesDetails {
    var info: ItemInfo
    var episodes: [Episode]

    /// Season numbers in order (numbers first, then anything else)
    var seasons: [String] {
        Array(Set(episodes.map(\.season)))
            .sorted { a, b in
                switch (Int(a), Int(b)) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a < b
                }
            }
    }
}

/// One TV program from the guide
struct Program: Identifiable, Equatable {
    var id: Date { start }
    let title: String
    let description: String
    let start: Date
    let end: Date

    func progress(at now: Date) -> Double {
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(1, max(0, now.timeIntervalSince(start) / total)) : 0
    }
}

// MARK: - Loading

enum Details {
    static func movie(_ account: Account, id: String) async throws -> ItemInfo {
        let data = try await DetailsCache.shared.data(account: account,
                                                      params: [("action", "get_vod_info"), ("vod_id", id)],
                                                      key: "vod_\(id)", maxAge: 7 * 86400, onDisk: true)
        return DetailsParser.movie(data)
    }

    static func series(_ account: Account, id: String) async throws -> SeriesDetails {
        let data = try await DetailsCache.shared.data(account: account,
                                                      params: [("action", "get_series_info"), ("series_id", id)],
                                                      key: "series_\(id)", maxAge: 6 * 3600, onDisk: true)
        return DetailsParser.series(data)
    }

    /// The guide for a live channel (kept 5 minutes, like the Android app)
    static func guide(_ account: Account, streamID: String) async throws -> [Program] {
        let data = try await DetailsCache.shared.data(account: account,
                                                      params: [("action", "get_short_epg"), ("stream_id", streamID), ("limit", "12")],
                                                      key: "epg_\(streamID)", maxAge: 300, onDisk: false)
        return DetailsParser.programs(data)
    }
}

/// Keeps server answers in memory and (for descriptions) on the phone.
/// If the server can't be reached, an older saved copy is used.
actor DetailsCache {
    static let shared = DetailsCache()

    private var memory: [String: (date: Date, data: Data)] = [:]
    private let folder: URL

    init() {
        folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("details", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ key: String) -> URL {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash)
    }

    func data(account: Account, params: [(String, String)], key: String,
              maxAge: TimeInterval, onDisk: Bool) async throws -> Data {
        let k = "\(account.id)_\(key)"
        if let m = memory[k], Date().timeIntervalSince(m.date) < maxAge { return m.data }

        let path = file(k)
        if onDisk,
           let date = (try? path.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
           Date().timeIntervalSince(date) < maxAge,
           let d = try? Data(contentsOf: path) {
            memory[k] = (date, d)
            return d
        }

        do {
            let d = try await XtreamClient(account).data(params)
            memory[k] = (Date(), d)
            if onDisk { try? d.write(to: path, options: .atomic) }
            return d
        } catch {
            if let stale = memory[k]?.data ?? (onDisk ? try? Data(contentsOf: path) : nil) { return stale }
            throw error
        }
    }

    func clear() {
        memory = [:]
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
}

// MARK: - Reading the answers (the shapes vary between servers, so this is forgiving)

enum DetailsParser {
    private static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// First non-empty text among the keys ("0" and "null" count as empty), whatever the type
    static func text(_ d: [String: Any]?, _ keys: String...) -> String {
        guard let d else { return "" }
        for k in keys {
            var s = ""
            if let v = d[k] as? String { s = v }
            else if let v = d[k] as? NSNumber { s = v.stringValue }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty && s != "null" && s != "0" { return s }
        }
        return ""
    }

    private static func url(_ d: [String: Any]?, _ keys: String...) -> URL? {
        guard let d else { return nil }
        for k in keys {
            var s: String?
            if let v = d[k] as? String { s = v }
            else if let arr = d[k] as? [Any] { s = arr.compactMap { $0 as? String }.first }
            if let s = s?.trimmingCharacters(in: .whitespaces), s.lowercased().hasPrefix("http"), let u = URL(string: s) {
                return u
            }
        }
        return nil
    }

    static func info(_ d: [String: Any]?) -> ItemInfo {
        var i = ItemInfo()
        i.plot = text(d, "plot", "description", "overview")
        let date = text(d, "releasedate", "releaseDate", "release_date", "year", "air_date")
        if date.count >= 4, date.prefix(4).allSatisfy(\.isNumber) { i.year = String(date.prefix(4)) }
        i.genre = String(text(d, "genre").prefix(60))
        let r = text(d, "rating", "rating_5based")
        if let v = Double(r) { i.rating = String(format: v == v.rounded() ? "%.0f" : "%.1f", v) } else { i.rating = r }
        i.duration = niceDuration(text(d, "duration"), minutes: text(d, "episode_run_time"))
        i.cast = text(d, "cast", "actors")
        i.director = text(d, "director")
        i.cover = url(d, "cover_big", "movie_image", "cover")
        i.backdrop = url(d, "backdrop_path")
        return i
    }

    /// "01:52:10" -> "1h 52m"; "45" minutes -> "45m"
    static func niceDuration(_ s: String, minutes: String = "") -> String {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        var mins = 0
        if parts.count == 3 { mins = parts[0] * 60 + parts[1] }
        else if parts.count == 2 { mins = parts[0] }
        else if let m = Int(minutes) { mins = m }
        else { return s }
        if mins <= 0 { return "" }
        return mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
    }

    static func movie(_ data: Data) -> ItemInfo {
        let root = object(data)
        var i = info(root["info"] as? [String: Any])
        if let movie = root["movie_data"] as? [String: Any] {
            i.ext = text(movie, "container_extension").nilIfEmpty
        }
        return i
    }

    static func series(_ data: Data) -> SeriesDetails {
        let root = object(data)
        let info = info(root["info"] as? [String: Any])
        var raw: [(season: String, entry: [String: Any])] = []
        if let bySeason = root["episodes"] as? [String: Any] {
            for (key, value) in bySeason {
                for e in (value as? [Any]) ?? [] {
                    if let d = e as? [String: Any] { raw.append((key, d)) }
                }
            }
        } else if let lists = root["episodes"] as? [Any] {   // some servers send a list of lists
            for list in lists {
                for e in (list as? [Any]) ?? [] {
                    if let d = e as? [String: Any] { raw.append(("", d)) }
                }
            }
        }
        var episodes: [Episode] = []
        for (key, e) in raw {
            let id = text(e, "id")
            guard !id.isEmpty else { continue }
            let ei = e["info"] as? [String: Any]
            var season = text(e, "season")
            if season.isEmpty { season = key.isEmpty ? "1" : key }
            let secs = Double(text(ei, "duration_secs")) ?? 0
            episodes.append(Episode(
                id: id,
                number: Int(text(e, "episode_num")) ?? 0,
                season: season,
                title: text(e, "title"),
                ext: text(e, "container_extension").nilIfEmpty,
                plot: text(ei, "plot", "description", "overview"),
                duration: niceDuration(text(ei, "duration")),
                durationSeconds: secs,
                image: url(ei, "movie_image", "cover_big", "still_path")
            ))
        }
        episodes.sort {
            let a = Int($0.season) ?? 0, b = Int($1.season) ?? 0
            return a != b ? a < b : $0.number < $1.number
        }
        return SeriesDetails(info: info, episodes: episodes)
    }

    /// Xtream sends program titles and descriptions as Base64 text
    static func decode(_ s: String) -> String {
        guard !s.isEmpty else { return "" }
        if let d = Data(base64Encoded: s, options: .ignoreUnknownCharacters),
           let t = String(data: d, encoding: .utf8), !t.contains("\u{FFFD}") {
            return t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func programs(_ data: Data) -> [Program] {
        let listings = object(data)["epg_listings"] as? [Any] ?? []
        var out: [Program] = []
        for case let o as [String: Any] in listings {
            guard let start = Double(text(o, "start_timestamp")),
                  let stop = Double(text(o, "stop_timestamp")), stop > start else { continue }
            out.append(Program(title: decode(text(o, "title")),
                               description: decode(text(o, "description")),
                               start: Date(timeIntervalSince1970: start),
                               end: Date(timeIntervalSince1970: stop)))
        }
        return out.sorted { $0.start < $1.start }
    }
}
