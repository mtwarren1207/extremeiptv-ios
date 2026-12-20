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
            Text(kind == .live
                 ? "Playing channels is the next step."
                 : "Descriptions and playback are the next steps.")
        }
    }

    private func open(_ item: Item) {
        notice = item
    }
}
