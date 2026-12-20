import SwiftUI

/// The channels / movies / series in one category, Favorites or Recently watched
struct ItemListView: View {
    let library: SectionLibrary
    let source: ListSource
    let onOpen: (Item, [Item]) -> Void

    @State private var reordering = false

    private var title: String {
        switch source {
        case .favorites: return "Favorites"
        case .recents: return "Recently watched"
        case .category(let c): return library.displayName(c)
        }
    }

    var body: some View {
        let items = library.items(for: source)
        Group {
            if items.isEmpty {
                emptyView
            } else {
                ItemCollectionView(library: library, items: items, source: source,
                                   reordering: reordering, onOpen: onOpen)
            }
        }
        .navigationTitle(title)
        .toolbar {
            if source == .favorites && items.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(reordering ? "Done" : "Reorder") {
                        withAnimation { reordering.toggle() }
                    }
                    .bold(reordering)
                }
            }
        }
    }

    @ViewBuilder
    private var emptyView: some View {
        if library.refreshing {
            ProgressView("Loading…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.xBackground.ignoresSafeArea())
        } else {
            switch source {
            case .favorites:
                ContentUnavailableView("No favorites yet", systemImage: "star",
                                       description: Text(library.kind == .live
                                                         ? "Swipe right on a channel to add it here."
                                                         : "Touch and hold a poster, then choose Add to favorites."))
                    .background(Color.xBackground.ignoresSafeArea())
            case .recents:
                ContentUnavailableView("Nothing watched yet", systemImage: "clock",
                                       description: Text("What you watch shows up here."))
                    .background(Color.xBackground.ignoresSafeArea())
            case .category:
                ContentUnavailableView("Nothing in this category", systemImage: library.kind.icon,
                                       description: Text("Pull down on the category list to update it."))
                    .background(Color.xBackground.ignoresSafeArea())
            }
        }
    }
}

/// Search across a whole section (names and your own names)
struct SearchResultsView: View {
    let library: SectionLibrary
    let query: String
    let onOpen: (Item, [Item]) -> Void

    @State private var results: [Item] = []
    @State private var searching = true

    var body: some View {
        Group {
            if results.isEmpty {
                if searching {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.xBackground.ignoresSafeArea())
                } else {
                    ContentUnavailableView.search(text: query)
                        .background(Color.xBackground.ignoresSafeArea())
                }
            } else {
                ItemCollectionView(library: library, items: results, source: nil,
                                   showCategory: true, onOpen: onOpen)
            }
        }
        .task(id: "\(query)|\(library.items.count)|\(library.itemNames.count)") {
            searching = true
            // Wait until typing pauses so every key press doesn't search the whole list
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
            let q = query, items = library.items, names = library.itemNames, hidden = library.hidden
            let found = await Task.detached(priority: .userInitiated) {
                SectionLibrary.search(q, in: items, names: names, hidden: hidden)
            }.value
            if Task.isCancelled { return }
            results = Array(found.prefix(500))
            searching = false
        }
    }
}

/// Shows items as a compact list (Live TV) or a poster grid (Movies, Series), with the
/// favorite / rename / hide actions on swipe and touch-and-hold.
struct ItemCollectionView: View {
    @Environment(AppModel.self) private var model
    let library: SectionLibrary
    let items: [Item]
    var source: ListSource?
    var showCategory = false
    var reordering = false
    let onOpen: (Item, [Item]) -> Void

    @State private var renaming: Item?
    @State private var renameText = ""
    @State private var guideFor: Item?

    var body: some View {
        Group {
            if library.kind.usesPosters && !reordering {
                grid
            } else {
                list
            }
        }
        .sheet(item: $guideFor) { item in
            GuideSheet(account: library.account, item: item, title: library.title(item))
        }
        .alert("Rename",
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let r = renaming { library.rename(r, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Original name: \(renaming?.name ?? "")\nLeave it empty to go back to the original name.")
        }
    }

    // MARK: Layouts

    private var list: some View {
        List {
            ForEach(items) { item in
                Button { onOpen(item, items) } label: { row(item) }
                    .foregroundStyle(.primary)
                    .swipeActions(edge: .leading) {
                        Button { library.toggleFavorite(item) } label: {
                            Label(library.isFavorite(item) ? "Unfavorite" : "Favorite",
                                  systemImage: library.isFavorite(item) ? "star.slash" : "star.fill")
                        }
                        .tint(Color(hex: 0xC89B1E))
                    }
                    .swipeActions(edge: .trailing) {
                        if source == .recents {
                            Button(role: .destructive) { library.removeRecent(item) } label: {
                                Label("Remove", systemImage: "clock.badge.xmark")
                            }
                        } else if library.kind == .live {
                            Button(role: .destructive) { library.hide(item) } label: {
                                Label("Hide", systemImage: "eye.slash")
                            }
                        }
                    }
                    .contextMenu { menu(item) }
            }
            .onMove(perform: source == .favorites && reordering ? moveFavorites : nil)
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(reordering ? .active : .inactive))
        .xScreenBackground()
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105, maximum: 170), spacing: 12)], spacing: 18) {
                ForEach(items) { item in
                    Button { onOpen(item, items) } label: {
                        PosterCell(item: item, title: library.title(item), isFavorite: library.isFavorite(item),
                                   watched: library.kind == .movies && model.player.isWatched(.movies, item.id))
                    }
                    .buttonStyle(.plain)
                    .contextMenu { menu(item) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color.xBackground.ignoresSafeArea())
    }

    @ViewBuilder
    private func row(_ item: Item) -> some View {
        if library.kind == .live {
            LiveRow(item: item,
                    title: library.title(item),
                    subtitle: showCategory ? library.categoryName(id: item.categoryID) : nil,
                    isFavorite: library.isFavorite(item),
                    noSignal: model.player.isDead(item.id))
        } else {
            PosterRow(item: item, title: library.title(item),
                      subtitle: showCategory ? library.categoryName(id: item.categoryID) : nil,
                      isFavorite: library.isFavorite(item))
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func menu(_ item: Item) -> some View {
        Button { library.toggleFavorite(item) } label: {
            if library.isFavorite(item) {
                Label("Remove from favorites", systemImage: "star.slash")
            } else {
                Label("Add to favorites", systemImage: "star")
            }
        }
        Button {
            renameText = library.title(item)
            renaming = item
        } label: {
            Label("Rename", systemImage: "pencil")
        }
        if library.hasCustomName(item) {
            Button { library.rename(item, to: "") } label: {
                Label("Use original name", systemImage: "arrow.uturn.backward")
            }
        }
        if source == .recents {
            Button(role: .destructive) { library.removeRecent(item) } label: {
                Label("Remove from recently watched", systemImage: "clock.badge.xmark")
            }
        }
        if library.kind == .live {
            Button { guideFor = item } label: {
                Label("Program guide", systemImage: "list.bullet.rectangle")
            }
            Button(role: .destructive) { library.hide(item) } label: {
                Label("Hide this channel", systemImage: "eye.slash")
            }
        }
    }

    private func moveFavorites(_ from: IndexSet, _ to: Int) {
        library.moveFavorites(from: from, to: to)
    }
}

// MARK: - Cells

/// A live channel: logo, name, favorite star
struct LiveRow: View {
    let item: Item
    let title: String
    var subtitle: String?
    var isFavorite = false
    var noSignal = false

    var body: some View {
        HStack(spacing: 12) {
            CachedImage(url: item.artURL, maxPixel: 160, contentMode: .fit, placeholderIcon: "tv")
                .frame(width: 56, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(2)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if noSignal {
                Text("NO SIGNAL")
                    .font(.caption2.bold())
                    .foregroundStyle(Color.xWarning)
            }
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(Color.xGold)
                    .accessibilityLabel("Favorite")
            }
        }
        .contentShape(Rectangle())
    }
}

/// A movie or series in list form (search results, reordering favorites)
struct PosterRow: View {
    let item: Item
    let title: String
    var subtitle: String?
    var isFavorite = false

    var body: some View {
        HStack(spacing: 12) {
            CachedImage(url: item.artURL, maxPixel: 180, placeholderIcon: "film")
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(2)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if isFavorite {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.xGold)
                    .accessibilityLabel("Favorite")
            }
        }
        .contentShape(Rectangle())
    }
}

/// A poster tile in the Movies / Series grid
struct PosterCell: View {
    let item: Item
    let title: String
    var isFavorite = false
    var watched = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.xRaised
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    CachedImage(url: item.artURL, maxPixel: 500, placeholderIcon: "film")
                }
                .overlay(alignment: .bottomLeading) {
                    if item.artURL == nil {
                        Text(title)
                            .font(.caption.bold())
                            .padding(6)
                            .lineLimit(4)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.xGold)
                            .padding(5)
                            .background(.black.opacity(0.55), in: Circle())
                            .padding(5)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.white, Color.xWatched)
                            .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(title)
                .font(.caption)
                .lineLimit(2)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
