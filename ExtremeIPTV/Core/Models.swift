import Foundation

/// The three content sections of the app (Sports is separate and uses Live TV channels)
enum MediaKind: String, CaseIterable, Codable, Identifiable {
    case live, movies, series

    var id: String { rawValue }

    var label: String {
        switch self {
        case .live: return "Live TV"
        case .movies: return "Movies"
        case .series: return "Series"
        }
    }

    var icon: String {
        switch self {
        case .live: return "tv"
        case .movies: return "film"
        case .series: return "play.rectangle.on.rectangle"
        }
    }

    var categoriesAction: String {
        switch self {
        case .live: return "get_live_categories"
        case .movies: return "get_vod_categories"
        case .series: return "get_series_categories"
        }
    }

    var itemsAction: String {
        switch self {
        case .live: return "get_live_streams"
        case .movies: return "get_vod_streams"
        case .series: return "get_series"
        }
    }

    /// Movies and Series keep a "Recently watched" list; Live TV does not (same as Android)
    var hasRecent: Bool { self != .live }
    /// Movies and Series are shown as poster grids
    var usesPosters: Bool { self != .live }
}

/// One provider category ("US | News", "Action Movies", ...)
struct Category: Codable, Identifiable, Hashable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case id = "category_id"
        case name = "category_name"
    }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.loose(.id) ?? ""
        name = c.loose(.name) ?? "Unnamed"
    }
}

/// One entry in a list: a live channel, a movie, or a series
struct Item: Codable, Identifiable, Hashable {
    let id: String              // stream_id, or series_id for a series
    let name: String
    var categoryID: String
    let ext: String?            // container_extension (movies): mp4, mkv, ...
    let art: String?            // channel logo / poster address

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case seriesID = "series_id"
        case name
        case categoryID = "category_id"
        case ext = "container_extension"
        case streamIcon = "stream_icon"
        case cover
    }

    init(id: String, name: String, categoryID: String, ext: String?, art: String?) {
        self.id = id
        self.name = name
        self.categoryID = categoryID
        self.ext = ext
        self.art = art
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.loose(.streamID) ?? c.loose(.seriesID) ?? ""
        name = (c.loose(.name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        categoryID = c.loose(.categoryID) ?? ""
        ext = c.loose(.ext)
        // First usable picture address
        art = [c.loose(.streamIcon), c.loose(.cover)]
            .compactMap { $0 }
            .first { $0.lowercased().hasPrefix("http") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .streamID)
        try c.encode(name, forKey: .name)
        try c.encode(categoryID, forKey: .categoryID)
        try c.encodeIfPresent(ext, forKey: .ext)
        try c.encodeIfPresent(art, forKey: .streamIcon)
    }

    var artURL: URL? { art.flatMap(URL.init(string:)) }
}

/// Reads a JSON list, skipping entries that don't decode, and treating anything that isn't a list
/// (some servers send {} or null for an empty category) as an empty list.
struct LossyList<T: Decodable>: Decodable {
    let items: [T]

    init(from decoder: Decoder) throws {
        guard var c = try? decoder.unkeyedContainer() else {
            items = []
            return
        }
        var out: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) {
                out.append(v)
            } else {
                _ = try? c.decode(SkipValue.self)   // step past the bad entry
            }
        }
        items = out
    }
}

private struct SkipValue: Decodable {
    init(from decoder: Decoder) throws {}
}

/// A category counts as "US" when its name has US, USA, U.S. or United States as a separate word
/// ("US | News", "|US| Sports", "USA - Movies", "News (US)"), same rule as the Android app.
func isUSCategory(_ name: String) -> Bool {
    name.range(of: #"(^|[^A-Za-z0-9])(US|USA|U\.S\.A?\.?|UNITED STATES)([^A-Za-z0-9]|$)"#,
               options: [.regularExpression, .caseInsensitive]) != nil
}
