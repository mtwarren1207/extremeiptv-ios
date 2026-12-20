import Foundation

/// Settings saved for one login and one section, in UserDefaults
/// (the same things the Android app keeps in SharedPreferences).
struct SectionPrefs {
    let accountID: String
    let kind: MediaKind

    private var d: UserDefaults { .standard }
    private func key(_ s: String) -> String { "\(accountID)_\(kind.rawValue)_\(s)" }

    /// Categories you picked
    var selected: Set<String> {
        get { Set(d.stringArray(forKey: key("cats")) ?? []) }
        nonmutating set { d.set(Array(newValue), forKey: key("cats")) }
    }
    /// Favorite ids, in your order
    var favorites: [String] {
        get { d.stringArray(forKey: key("favorites")) ?? [] }
        nonmutating set { d.set(newValue, forKey: key("favorites")) }
    }
    /// Recently watched ids, newest first
    var recents: [String] {
        get { d.stringArray(forKey: key("recent")) ?? [] }
        nonmutating set { d.set(newValue, forKey: key("recent")) }
    }
    /// Your own category order (ids, first = top)
    var order: [String] {
        get { d.stringArray(forKey: key("order")) ?? [] }
        nonmutating set { d.set(newValue, forKey: key("order")) }
    }
    /// Your own category names (id -> name)
    var categoryNames: [String: String] {
        get { d.dictionary(forKey: key("names")) as? [String: String] ?? [:] }
        nonmutating set { d.set(newValue, forKey: key("names")) }
    }
    /// Your own names for channels / movies / series (id -> name)
    var itemNames: [String: String] {
        get { d.dictionary(forKey: key("chnames")) as? [String: String] ?? [:] }
        nonmutating set { d.set(newValue, forKey: key("chnames")) }
    }
    /// When the list was last downloaded (for the once-a-day refresh)
    var lastRefresh: Date? {
        get { d.object(forKey: key("refreshed")) as? Date }
        nonmutating set { d.set(newValue, forKey: key("refreshed")) }
    }
    /// Hidden live channels
    var hidden: Set<String> {
        get { Set(d.stringArray(forKey: "\(accountID)_hidden") ?? []) }
        nonmutating set { d.set(Array(newValue), forKey: "\(accountID)_hidden") }
    }

    /// Forgets everything saved for a login (used when signing out)
    static func removeAll(accountID: String) {
        let d = UserDefaults.standard
        for k in d.dictionaryRepresentation().keys where k.hasPrefix("\(accountID)_") {
            d.removeObject(forKey: k)
        }
    }
}

/// The downloaded lists, saved on the phone so the app opens instantly (like ChannelCache on Android)
struct CachedList: Codable {
    var categories: [Category]
    var items: [Item]
}

enum ListCache {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("lists", isDirectory: true)
    }

    private static func file(_ accountID: String, _ kind: MediaKind) -> URL {
        folder.appendingPathComponent("\(accountID)_\(kind.rawValue).json")
    }

    /// Runs off the main thread (the lists can be big)
    static func load(_ accountID: String, _ kind: MediaKind) async -> CachedList? {
        guard let data = try? Data(contentsOf: file(accountID, kind)) else { return nil }
        return try? JSONDecoder().decode(CachedList.self, from: data)
    }

    static func save(_ list: CachedList, _ accountID: String, _ kind: MediaKind) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: file(accountID, kind), options: .atomic)
    }

    static func removeAll(accountID: String) {
        for k in MediaKind.allCases { try? FileManager.default.removeItem(at: file(accountID, k)) }
    }
}
