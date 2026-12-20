import Foundation
import Observation

/// Where a list of items comes from
enum ListSource: Hashable {
    case favorites
    case recents
    case category(Category)
}

/// Everything for one section (Live TV, Movies or Series) of the login in use:
/// your categories, the downloaded items, favorites, recently watched, your own names, hidden channels.
@MainActor
@Observable
final class SectionLibrary {
    let kind: MediaKind
    let account: Account
    @ObservationIgnored private let prefs: SectionPrefs

    /// Every category the provider has (for the category picker)
    private(set) var allCategories: [Category] = []
    private(set) var allCategoriesError: String?
    /// The categories you picked
    private(set) var selected: Set<String>
    /// Your categories, in your order
    private(set) var categories: [Category] = []
    private(set) var items: [Item] = []
    private(set) var byCategory: [String: [Item]] = [:]
    private(set) var byID: [String: Item] = [:]

    private(set) var favorites: [String]
    private(set) var recents: [String]
    private(set) var categoryNames: [String: String]
    private(set) var itemNames: [String: String]
    private(set) var hidden: Set<String>

    private(set) var refreshing = false
    private(set) var loadError: String?
    private(set) var lastRefresh: Date?
    @ObservationIgnored private var started = false

    init(kind: MediaKind, account: Account) {
        self.kind = kind
        self.account = account
        prefs = SectionPrefs(accountID: account.id, kind: kind)
        selected = prefs.selected
        favorites = prefs.favorites
        recents = prefs.recents
        categoryNames = prefs.categoryNames
        itemNames = prefs.itemNames
        hidden = kind == .live ? prefs.hidden : []
        lastRefresh = prefs.lastRefresh
    }

    /// True until you have picked at least one category
    var needsSetup: Bool { selected.isEmpty }

    // MARK: Loading

    /// Shows the saved lists at once, then downloads fresh ones if they are missing or more than a day old
    func start() {
        guard !started else { return }
        started = true
        // Not tied to any screen, so switching tabs never cancels a download half-way
        Task { await self.startNow() }
    }

    private func startNow() async {
        if items.isEmpty, let cached = await ListCache.load(account.id, kind) {
            setItems(cached.items)
            categories = ordered(cached.categories.filter { selected.contains($0.id) })
        }
        let stale = lastRefresh.map { Date().timeIntervalSince($0) > 24 * 3600 } ?? true
        if !selected.isEmpty && (items.isEmpty || stale) { await refresh() }
    }

    /// Downloads ONLY the categories you picked (several at a time), then saves them for next time.
    /// Runs on its own, so leaving the screen (or pull-to-refresh ending) never cancels it.
    func refresh() async {
        await Task { await self.download() }.value
    }

    private func download() async {
        guard !refreshing, !selected.isEmpty else { return }
        refreshing = true
        defer { refreshing = false }
        let client = XtreamClient(account)

        do {
            allCategories = try await client.categories(kind)
            allCategoriesError = nil
        } catch {
            loadError = "Could not update the list. \(friendlyMessage(error))"
            ErrorLog.shared.record("\(kind.label) list: \(friendlyMessage(error))")
            return
        }

        let home = allCategories.filter { selected.contains($0.id) }
        guard !home.isEmpty else {
            loadError = "None of your chosen categories exist on the server any more. Choose your categories again."
            return
        }

        let kind = self.kind
        let results: [[Item]?] = await withTaskGroup(of: (Int, [Item]?).self) { group in
            var out = [[Item]?](repeating: nil, count: home.count)
            let ids = home.map(\.id)
            var next = 0
            // At most 6 downloads at the same time
            while next < min(6, ids.count) {
                let i = next, id = ids[i]
                group.addTask { (i, try? await client.items(kind, category: id)) }
                next += 1
            }
            while let done = await group.next() {
                out[done.0] = done.1
                if next < ids.count {
                    let j = next, id = ids[j]
                    group.addTask { (j, try? await client.items(kind, category: id)) }
                    next += 1
                }
            }
            return out
        }

        // A category that failed keeps what was there before
        var merged: [Item] = []
        for (i, cat) in home.enumerated() {
            merged += results[i] ?? byCategory[cat.id] ?? []
        }
        let failed = results.reduce(0) { $0 + ($1 == nil ? 1 : 0) }
        setItems(merged)
        categories = ordered(home)
        await ListCache.save(CachedList(categories: home, items: merged), account.id, kind)

        if failed == home.count {
            loadError = "Could not download the lists. Pull down to try again."
            ErrorLog.shared.record("\(kind.label) list: every category failed to download.")
        } else {
            loadError = failed > 0 ? "\(failed) of \(home.count) categories could not be updated." : nil
            lastRefresh = Date()
            prefs.lastRefresh = lastRefresh
        }
    }

    /// The provider's full category list, for the picker
    func loadAllCategories() async {
        guard allCategories.isEmpty else { return }
        do {
            allCategories = try await XtreamClient(account).categories(kind)
            allCategoriesError = nil
        } catch {
            allCategoriesError = "Could not load categories. \(friendlyMessage(error))"
        }
    }

    /// Saves the picker's choice and downloads the new lists
    func saveSelection(_ ids: Set<String>) {
        selected = ids
        prefs.selected = ids
        categories = ordered(allCategories.filter { ids.contains($0.id) })
        setItems(items.filter { ids.contains($0.categoryID) })
        loadError = nil
        started = true
        Task { await refresh() }
    }

    private func setItems(_ list: [Item]) {
        items = list
        byCategory = Dictionary(grouping: list, by: \.categoryID)
        var ids: [String: Item] = [:]
        for i in list where ids[i.id] == nil { ids[i.id] = i }
        byID = ids
    }

    // MARK: Lists

    func items(for source: ListSource) -> [Item] {
        let list: [Item]
        switch source {
        case .favorites: list = favorites.compactMap { byID[$0] }
        case .recents: list = recents.compactMap { byID[$0] }
        case .category(let c): list = byCategory[c.id] ?? []
        }
        return hidden.isEmpty ? list : list.filter { !hidden.contains($0.id) }
    }

    func count(for source: ListSource) -> Int { items(for: source).count }

    /// Searches the whole section by name (and by your own names)
    nonisolated static func search(_ query: String, in items: [Item], names: [String: String], hidden: Set<String>) -> [Item] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var seen = Set<String>()
        return items.filter { item in
            guard !hidden.contains(item.id), !seen.contains(item.id) else { return false }
            let hit = item.name.localizedCaseInsensitiveContains(q)
                || (names[item.id]?.localizedCaseInsensitiveContains(q) ?? false)
            if hit { seen.insert(item.id) }
            return hit
        }
    }

    // MARK: Category order and names

    /// Puts categories in your own order (anything new goes to the end)
    private func ordered(_ list: [Category]) -> [Category] {
        let idx = Dictionary(prefs.order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return list.enumerated()
            .sorted { (idx[$0.element.id] ?? Int.max, $0.offset) < (idx[$1.element.id] ?? Int.max, $1.offset) }
            .map(\.element)
    }

    func moveCategories(from: IndexSet, to: Int) {
        categories.move(fromOffsets: from, toOffset: to)
        prefs.order = categories.map(\.id)
    }

    func displayName(_ c: Category) -> String {
        categoryNames[c.id].flatMap { $0.isEmpty ? nil : $0 } ?? c.name
    }

    func hasCustomName(_ c: Category) -> Bool { categoryNames[c.id] != nil }

    /// Blank = back to the original name
    func rename(_ c: Category, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        categoryNames[c.id] = n.isEmpty ? nil : n
        prefs.categoryNames = categoryNames
    }

    func categoryName(id: String) -> String? {
        (categories.first { $0.id == id } ?? allCategories.first { $0.id == id }).map(displayName)
    }

    // MARK: Item names

    func title(_ i: Item) -> String {
        itemNames[i.id].flatMap { $0.isEmpty ? nil : $0 } ?? (i.name.isEmpty ? "Untitled" : i.name)
    }

    func hasCustomName(_ i: Item) -> Bool { itemNames[i.id] != nil }

    /// Blank = back to the original name
    func rename(_ i: Item, to name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        itemNames[i.id] = n.isEmpty ? nil : n
        prefs.itemNames = itemNames
    }

    // MARK: Favorites

    func isFavorite(_ i: Item) -> Bool { favorites.contains(i.id) }
    func isFavorite(id: String) -> Bool { favorites.contains(id) }

    func addFavorite(id: String) {
        guard !favorites.contains(id) else { return }
        favorites.append(id)
        prefs.favorites = favorites
    }

    func toggleFavorite(_ i: Item) {
        if let k = favorites.firstIndex(of: i.id) { favorites.remove(at: k) } else { favorites.append(i.id) }
        prefs.favorites = favorites
    }

    /// Reorders the favorites that are on screen (favorites not in the current lists keep their place)
    func moveFavorites(from: IndexSet, to: Int) {
        var shown = items(for: .favorites).map(\.id)
        let positions = favorites.indices.filter { shown.contains(favorites[$0]) }
        shown.move(fromOffsets: from, toOffset: to)
        for (p, id) in zip(positions, shown) { favorites[p] = id }
        prefs.favorites = favorites
    }

    // MARK: Recently watched (Movies and Series)

    /// Newest first, no repeats, keeps the last 30
    func addRecent(_ id: String) {
        guard kind.hasRecent, !id.isEmpty else { return }
        recents = Array(([id] + recents.filter { $0 != id }).prefix(30))
        prefs.recents = recents
    }

    func removeRecent(_ i: Item) {
        recents.removeAll { $0 == i.id }
        prefs.recents = recents
    }

    // MARK: Hidden channels (Live TV)

    func isHidden(_ i: Item) -> Bool { hidden.contains(i.id) }

    func hide(_ i: Item) {
        hidden.insert(i.id)
        prefs.hidden = hidden
    }

    func unhide(_ i: Item) {
        hidden.remove(i.id)
        prefs.hidden = hidden
    }

    func unhideAll() {
        hidden = []
        prefs.hidden = hidden
    }

    /// Hidden channels that are in the current lists (for Settings)
    var hiddenItems: [Item] { hidden.compactMap { byID[$0] }.sorted { title($0) < title($1) } }
}
