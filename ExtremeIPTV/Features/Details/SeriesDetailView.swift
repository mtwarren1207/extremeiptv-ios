import SwiftUI

/// A series' description page: details, "Continue S1 E4", season chips and the episode list
struct SeriesDetailView: View {
    let library: SectionLibrary
    let item: Item

    @Environment(AppModel.self) private var model
    @State private var details: SeriesDetails?
    @State private var loading = true
    @State private var error: String?
    @State private var season: String?

    private var player: PlayerController { model.player }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: library.title(item),
                             poster: details?.info.cover ?? item.artURL,
                             backdrop: details?.info.backdrop,
                             meta: details?.info.meta ?? "")

                if let target = continueTarget {
                    let resume = player.resumeSeconds(.series, target.id)
                    Button { play(target) } label: {
                        Label(resume >= 15 || anyWatched ? "Continue \(target.code)" : "Play \(target.code)",
                              systemImage: "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.xFill)
                }

                DetailLoadState(loading: loading && details == nil, error: details == nil ? error : nil, retry: load)

                if let info = details?.info {
                    if !info.plot.isEmpty { ExpandableText(text: info.plot) }
                    CreditLine(label: "Cast", value: info.cast)
                    CreditLine(label: "Director", value: info.director)
                }

                if let details {
                    if details.episodes.isEmpty {
                        Text("The server didn't list any episodes for this series.")
                            .foregroundStyle(.secondary)
                    } else {
                        seasonChips(details.seasons)
                        ForEach(details.episodes.filter { $0.season == season }) { ep in
                            Button { play(ep) } label: { EpisodeRow(episode: ep, kind: .series) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if player.resumeSeconds(.series, ep.id) >= 15 {
                                        Button { player.startOver(playItem(ep), queue: queue) } label: {
                                            Label("Start over", systemImage: "arrow.counterclockwise")
                                        }
                                    }
                                }
                        }
                    }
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
        .task { if details == nil { load() } }
    }

    // MARK: Pieces

    private func seasonChips(_ seasons: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(seasons, id: \.self) { s in
                    Button { season = s } label: {
                        Text("Season \(s)")
                            .font(.subheadline.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(season == s ? Color.xFill : Color.xRaised, in: Capsule())
                            .foregroundStyle(season == s ? .white : Color.xDimText)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Which episode "Continue" plays

    private var anyWatched: Bool {
        details?.episodes.contains { player.isWatched(.series, $0.id) } ?? false
    }

    /// The episode you're partway through; else the one after the last watched; else the first
    private var continueTarget: Episode? {
        guard let eps = details?.episodes, !eps.isEmpty else { return nil }
        if let partway = eps.last(where: { player.resumeSeconds(.series, $0.id) >= 15 }) { return partway }
        if let last = eps.lastIndex(where: { player.isWatched(.series, $0.id) }) {
            return last + 1 < eps.count ? eps[last + 1] : eps[last]
        }
        return eps.first
    }

    // MARK: Playing

    private var queue: [PlayItem] { (details?.episodes ?? []).map(playItem) }

    private func playItem(_ ep: Episode) -> PlayItem {
        let name = ep.title.isEmpty ? "Episode \(ep.number)" : ep.title
        return PlayItem(kind: .series, id: ep.id, title: "\(ep.code) · \(name)",
                        subtitle: library.title(item),
                        art: ep.image ?? details?.info.cover ?? item.artURL,
                        ext: ep.ext, parentID: item.id,
                        plot: ep.plot.nilIfEmpty)
    }

    private func play(_ ep: Episode) {
        player.resume(playItem(ep), queue: queue)
    }

    private func load() {
        guard let account = model.active else { return }
        loading = true
        error = nil
        Task {
            do {
                let d = try await Details.series(account, id: item.id)
                details = d
                if season == nil || !d.seasons.contains(season!) {
                    season = continueTarget?.season ?? d.seasons.first(where: { (Int($0) ?? 0) >= 1 }) ?? d.seasons.first
                }
            } catch {
                self.error = friendlyMessage(error)
            }
            loading = false
        }
    }
}

/// One episode: picture with a progress line, "E3 · Title", length and plot
struct EpisodeRow: View {
    let episode: Episode
    let kind: MediaKind

    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        let watched = player.isWatched(kind, episode.id)
        let resume = player.resumeSeconds(kind, episode.id)
        HStack(alignment: .top, spacing: 12) {
            Color.xRaised
                .frame(width: 120, height: 68)
                .overlay { CachedImage(url: episode.image, maxPixel: 300, placeholderIcon: "play.rectangle") }
                .overlay(alignment: .bottom) {
                    if resume > 0, episode.durationSeconds > 0 {
                        GeometryReader { g in
                            Rectangle()
                                .fill(Color.xAccent)
                                .frame(width: g.size.width * min(1, resume / episode.durationSeconds), height: 3)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if watched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.white, Color.xWatched)
                            .padding(4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                Text("E\(episode.number) · \(episode.title.isEmpty ? "Episode \(episode.number)" : episode.title)")
                    .font(.subheadline.bold())
                    .lineLimit(2)
                    .foregroundStyle(watched ? Color.xDimText : .primary)
                if !episode.duration.isEmpty || resume >= 15 {
                    Text([episode.duration, resume >= 15 ? "\(formatTime(resume)) watched" : ""]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(Color.xDim)
                }
                if !episode.plot.isEmpty {
                    Text(episode.plot)
                        .font(.caption)
                        .foregroundStyle(Color.xDimText)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
