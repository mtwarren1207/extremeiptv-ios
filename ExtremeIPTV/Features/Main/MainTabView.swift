import SwiftUI

enum AppTab: Hashable {
    case live, movies, series, sports
}

/// The tab bar: Live TV, Movies, Series, Sports. Settings is the gear at the top right of each tab.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: AppTab = .live
    @State private var showSettings = false

    var body: some View {
        let player = model.player
        TabView(selection: $tab) {
            Tab("Live TV", systemImage: "tv", value: AppTab.live) {
                SectionTab(kind: .live, showSettings: $showSettings)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
            }
            Tab("Movies", systemImage: "film", value: AppTab.movies) {
                SectionTab(kind: .movies, showSettings: $showSettings)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
            }
            Tab("Series", systemImage: "play.rectangle.on.rectangle", value: AppTab.series) {
                SectionTab(kind: .series, showSettings: $showSettings)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
            }
            Tab("Sports", systemImage: "sportscourt", value: AppTab.sports) {
                PlaceholderTab(title: "Sports", icon: "sportscourt", showSettings: $showSettings)
                    .safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayerBar() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: player.presentation)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .fullScreenCover(isPresented: Binding(get: { player.presentation == .full },
                                              set: { if !$0 && player.presentation == .full { player.minimize() } })) {
            FullPlayerView()
                .environment(model)
                .environment(ErrorLog.shared)
        }
        // "Resume or start over?"
        .confirmationDialog(player.resumeAsk?.item.title ?? "",
                            isPresented: Binding(get: { player.resumeAsk != nil },
                                                 set: { if !$0 { player.resumeAsk = nil } }),
                            titleVisibility: .visible,
                            presenting: player.resumeAsk) { ask in
            Button("Resume from \(formatTime(ask.seconds))") { player.answerResume(ask, resume: true) }
            Button("Start over") { player.answerResume(ask, resume: false) }
            Button("Cancel", role: .cancel) { player.resumeAsk = nil }
        } message: { ask in
            Text("You stopped at \(formatTime(ask.seconds)).")
        }
        // A channel watched 3 times: "Add to Favorites?"
        .alert("Add to Favorites?",
               isPresented: Binding(get: { player.favAsk != nil && player.presentation != .full },
                                    set: { _ in }),
               presenting: player.favAsk) { _ in
            Button("Add to Favorites") { player.answerFavAsk(true) }
            Button("No, don't ask again", role: .cancel) { player.answerFavAsk(false) }
        } message: { ask in
            Text("You've watched \(ask.title) a few times. Add it to your Live TV favorites?")
        }
    }
}

/// The gear button shown at the top right of every tab
struct SettingsToolbarButton: ToolbarContent {
    @Binding var showSettings: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
    }
}

/// Stand-in for the Sports tab until it is built
private struct PlaceholderTab: View {
    let title: String
    let icon: String
    @Binding var showSettings: Bool

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: icon)
            } description: {
                Text("Scores and games arrive in a later step.")
            }
            .background(Color.xBackground.ignoresSafeArea())
            .navigationTitle(title)
            .toolbar { SettingsToolbarButton(showSettings: $showSettings) }
        }
    }
}
