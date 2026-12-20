import SwiftUI

enum BrowseRoute: Hashable {
    case list(ListSource)
    case movie(Item)
    case series(Item)
}

/// One of the Live TV / Movies / Series tabs: first the category picker (until you've chosen some),
/// then your categories, then the channels or posters in a category.
struct SectionTab: View {
    let kind: MediaKind
    @Binding var showSettings: Bool

    @Environment(AppModel.self) private var model
    @State private var path: [BrowseRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            if let library = model.library(kind) {
                Group {
                    if library.needsSetup {
                        CategoryPickerView(library: library, firstTime: true)
                    } else {
                        CategoryHomeView(library: library, onOpen: open)
                    }
                }
                .navigationDestination(for: BrowseRoute.self) { route in
                    switch route {
                    case .list(let source):
                        ItemListView(library: library, source: source, onOpen: open)
                    case .movie(let item):
                        MovieDetailView(library: library, item: item)
                    case .series(let item):
                        SeriesDetailView(library: library, item: item)
                    }
                }
                .toolbar { SettingsToolbarButton(showSettings: $showSettings) }
                .onAppear { library.start() }
            }
        }
    }

    /// Tapping a channel plays it (the list it came from is used for next / previous channel).
    /// Tapping a movie or series opens its description page.
    private func open(_ item: Item, _ list: [Item]) {
        guard let library = model.library(kind) else { return }
        func playItem(_ i: Item) -> PlayItem {
            PlayItem(kind: kind, id: i.id, title: library.title(i),
                     subtitle: library.categoryName(id: i.categoryID),
                     art: i.artURL, ext: i.ext)
        }
        switch kind {
        case .live:
            let queue = list.map(playItem)
            model.player.open(playItem(item), queue: queue)
        case .movies:
            path.append(.movie(item))
        case .series:
            path.append(.series(item))
        }
    }
}
