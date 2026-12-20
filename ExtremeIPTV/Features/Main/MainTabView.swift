import SwiftUI

enum AppTab: Hashable {
    case live, movies, series, sports
}

/// The tab bar: Live TV, Movies, Series, Sports. Settings is the gear at the top right of each tab.
struct MainTabView: View {
    @State private var tab: AppTab = .live
    @State private var showSettings = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Live TV", systemImage: "tv", value: AppTab.live) {
                PlaceholderTab(title: "Live TV", icon: "tv", showSettings: $showSettings)
            }
            Tab("Movies", systemImage: "film", value: AppTab.movies) {
                PlaceholderTab(title: "Movies", icon: "film", showSettings: $showSettings)
            }
            Tab("Series", systemImage: "play.rectangle.on.rectangle", value: AppTab.series) {
                PlaceholderTab(title: "Series", icon: "play.rectangle.on.rectangle", showSettings: $showSettings)
            }
            Tab("Sports", systemImage: "sportscourt", value: AppTab.sports) {
                PlaceholderTab(title: "Sports", icon: "sportscourt", showSettings: $showSettings)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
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

/// Stand-in for the tabs that are built in the next steps
private struct PlaceholderTab: View {
    let title: String
    let icon: String
    @Binding var showSettings: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: icon)
            } description: {
                Text("Signed in as \(model.active?.name ?? "")\nThe lists arrive in the next step.")
            }
            .background(Color.xBackground.ignoresSafeArea())
            .navigationTitle(title)
            .toolbar { SettingsToolbarButton(showSettings: $showSettings) }
        }
    }
}
