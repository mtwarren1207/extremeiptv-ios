import SwiftUI

/// A movie's description page: picture, details, Play / Resume, plot, cast
struct MovieDetailView: View {
    let library: SectionLibrary
    let item: Item

    @Environment(AppModel.self) private var model
    @State private var info: ItemInfo?
    @State private var loading = true
    @State private var error: String?

    private var player: PlayerController { model.player }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: library.title(item),
                             poster: info?.cover ?? item.artURL,
                             backdrop: info?.backdrop,
                             meta: info?.meta ?? "",
                             watched: player.isWatched(.movies, item.id))

                PlayButtons(playTitle: "Play",
                            resumeSeconds: player.resumeSeconds(.movies, item.id),
                            play: { player.resume(playItem) },
                            startOver: { player.startOver(playItem) })

                DetailLoadState(loading: loading && info == nil, error: info == nil ? error : nil, retry: load)

                if let info {
                    if !info.plot.isEmpty { ExpandableText(text: info.plot) }
                    CreditLine(label: "Cast", value: info.cast)
                    CreditLine(label: "Director", value: info.director)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .xScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { library.toggleFavorite(item) } label: {
                    Image(systemName: library.isFavorite(item) ? "star.fill" : "star")
                        .foregroundStyle(library.isFavorite(item) ? Color.xGold : Color.xAccent)
                }
                .accessibilityLabel(library.isFavorite(item) ? "Remove from favorites" : "Add to favorites")
            }
        }
        .task { if info == nil { load() } }
    }

    private var playItem: PlayItem {
        PlayItem(kind: .movies, id: item.id, title: library.title(item),
                 subtitle: library.categoryName(id: item.categoryID),
                 art: info?.cover ?? item.artURL,
                 ext: item.ext?.nilIfEmpty ?? info?.ext,
                 plot: info?.plot.nilIfEmpty)
    }

    private func load() {
        guard let account = model.active else { return }
        loading = true
        error = nil
        Task {
            do { info = try await Details.movie(account, id: item.id) }
            catch { self.error = friendlyMessage(error) }
            loading = false
        }
    }
}
