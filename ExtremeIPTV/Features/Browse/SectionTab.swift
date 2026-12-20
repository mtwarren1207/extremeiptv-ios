import SwiftUI

enum BrowseRoute: Hashable {
    case list(ListSource)
}

/// One of the Live TV / Movies / Series tabs: first the category picker (until you've chosen some),
/// then your categories, then the channels or posters in a category.
struct SectionTab: View {
    let kind: MediaKind
    @Binding var showSettings: Bool

    @Environment(AppModel.self) private var model
    @State private var notice: Item?

    var body: some View {
        NavigationStack {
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
                    }
                }
                .toolbar { SettingsToolbarButton(showSettings: $showSettings) }
                .onAppear { library.start() }
            }
        }
        .alert("Coming in the next build",
               isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK") { notice = nil }
        } message: {
            Text("Series episodes arrive with the descriptions in the next build.")
        }
    }

    /// Tapping a channel plays it (the list it came from is used for next / previous channel).
    /// Tapping a movie plays it (asking to resume if you were partway through).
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
            model.player.open(playItem(item))
        case .series:
            notice = item
        }
    }
}
