import SwiftUI

/// The Sports tab: ESPN scores by league and day, My Teams, ESPN shows.
/// Tapping a game lists your channels that carry it.
struct SportsTab: View {
    @Binding var showSettings: Bool

    @Environment(AppModel.self) private var model
    @State private var watchGame: SportGame?
    @State private var watchShow: SportShow?

    private var sports: SportsModel { model.sports }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    content
                }
                .padding(.bottom, 16)
            }
            .refreshable {
                if sports.tab == .shows { await sports.checkShows() } else { await sports.refresh(silent: true) }
            }
            .xScreenBackground()
            .navigationTitle("Sports")
            .toolbar {
                if sports.tab != .shows {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { sports.toggleSort() } label: {
                            Label(sports.sortByRank ? "Sort: Rank" : "Sort: Time",
                                  systemImage: sports.sortByRank ? "list.number" : "clock")
                                .labelStyle(.titleAndIcon)
                                .font(.subheadline)
                        }
                    }
                }
                SettingsToolbarButton(showSettings: $showSettings)
            }
            .task(id: sports.viewKey) { await keepFresh() }
            .onAppear { model.library(.live)?.start() }
            .sheet(item: $watchGame) { g in
                WatchSheet(title: g.title,
                           subtitle: g.statusText + (g.networks.isEmpty ? "" : "  ·  " + g.networks.joined(separator: ", ")),
                           options: sports.watchOptions(g),
                           emptyMessage: sports.emptyWatchMessage(g),
                           game: g)
            }
            .alert("Live Activity", isPresented: Binding(get: { LiveGames.shared.lastError != nil },
                                                         set: { if !$0 { LiveGames.shared.clearError() } })) {
                Button("OK") { LiveGames.shared.clearError() }
            } message: {
                Text(LiveGames.shared.lastError ?? "")
            }
            .sheet(item: $watchShow) { sh in
                WatchSheet(title: sh.name, subtitle: sh.blurb, options: sports.showOptions(sh),
                           emptyMessage: "None of your live channels match \(sh.nets.joined(separator: ", ")). Try searching Live TV.")
            }
        }
    }

    /// Loads now, then keeps the scores fresh (every 30 s while a game is live, else every 2 minutes)
    private func keepFresh() async {
        if sports.tab == .shows {
            while !Task.isCancelled {
                await sports.checkShows()
                try? await Task.sleep(for: .seconds(120))
            }
            return
        }
        if case .league(let l) = sports.tab { await sports.loadConferences(l) }
        var first = true
        while !Task.isCancelled {
            await sports.refresh(silent: !first)
            first = false
            let live = sports.games.contains { $0.state == "in" }
            try? await Task.sleep(for: .seconds(live ? 30 : 120))
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(text: "★ My Teams", selected: sports.tab == .myTeams) { select(.myTeams) }
                    ForEach(SportLeague.all, id: \.key) { l in
                        Chip(text: l.label, selected: sports.tab == .league(l)) { select(.league(l)) }
                    }
                    Chip(text: "ESPN Shows", selected: sports.tab == .shows) { select(.shows) }
                }
                .padding(.horizontal, 16)
            }

            if case .league(let l) = sports.tab, let confs = sports.conferences[l.key], !confs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Chip(text: "All", selected: sports.conference == nil, small: true) { sports.conference = nil }
                        ForEach(confs) { c in
                            Chip(text: c.name, selected: sports.conference == c.id, small: true) { sports.conference = c.id }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            if sports.tab != .shows {
                HStack(spacing: 4) {
                    Button { sports.dayOffset -= 1 } label: {
                        Image(systemName: "chevron.left").frame(width: 40, height: 36)
                    }
                    .accessibilityLabel("Previous day")
                    Text(dayLabel(sports.dayOffset))
                        .font(.headline)
                        .frame(minWidth: 130)
                    Button { sports.dayOffset += 1 } label: {
                        Image(systemName: "chevron.right").frame(width: 40, height: 36)
                    }
                    .accessibilityLabel("Next day")
                    Spacer()
                    if sports.dayOffset != 0 {
                        Button("Today") { sports.dayOffset = 0 }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                .padding(.horizontal, 12)
            }

            Text(statusLine)
                .font(.caption)
                .foregroundStyle(Color.xDim)
                .padding(.horizontal, 16)
        }
    }

    private func select(_ t: SportsModel.Tab) {
        guard sports.tab != t else { return }
        sports.conference = nil
        sports.tab = t
    }

    private var statusLine: String {
        if sports.tab == .shows {
            if sports.showsLoading && !sports.showsChecked { return "Checking your channel guide for what's on…" }
            if !sports.showHits.isEmpty { return "\(sports.showHits.count) on now  ·  from your channel guide" }
            return "Nothing detected on right now. Tap any show to open its channel anyway."
        }
        if sports.loading && sports.games.isEmpty { return "Loading scores…" }
        if let e = sports.error, sports.games.isEmpty { return e }
        let liveCount = sports.games.filter { $0.state == "in" }.count
        var s = "\(sports.games.count) games"
        if liveCount > 0 { s += "  ·  \(liveCount) live" }
        if let u = sports.updatedAt { s += "  ·  updated \(u.formatted(date: .omitted, time: .shortened))" }
        return s
    }

    // MARK: Games and shows

    @ViewBuilder
    private var content: some View {
        if sports.tab == .shows {
            showsList
        } else if sports.games.isEmpty {
            if sports.loading {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
            } else if sports.error == nil {
                Text(sports.tab == .myTeams
                     ? "No games for your pinned teams on this day.\nPress and hold any game to pin a team."
                     : "No games on this day.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.xDim)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                    .padding(.horizontal, 24)
            } else {
                Button("Try again") { Task { await sports.refresh(silent: false) } }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(["in", "pre", "post"], id: \.self) { state in
                    let title = state == "in" ? "LIVE NOW" : state == "pre" ? "UPCOMING" : "FINAL"
                    let list = sports.games.filter {
                        state == "post" ? ($0.state != "in" && $0.state != "pre") : $0.state == state
                    }
                    if !list.isEmpty {
                        Section {
                            ForEach(list) { g in
                                Button { watchGame = g } label: {
                                    GameCard(game: g, sports: sports)
                                }
                                .buttonStyle(.plain)
                                .contextMenu { pinMenu(g) }
                            }
                        } header: {
                            GroupHeader(title: title, live: state == "in")
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func pinMenu(_ g: SportGame) -> some View {
        Button { watchGame = g } label: { Label("Watch", systemImage: "play.tv") }
        if g.state != "post" {
            Button { LiveGames.shared.toggle(g); sports.startScoreWatch() } label: {
                if LiveGames.shared.isFollowing(g) {
                    Label("Stop following on Lock Screen", systemImage: "rectangle.badge.xmark")
                } else {
                    Label("Follow on Lock Screen", systemImage: "platter.filled.bottom.iphone")
                }
            }
        }
        ForEach([g.away, g.home], id: \.abbr) { t in
            Button { sports.togglePin(g, t) } label: {
                if sports.isPinned(g, t) {
                    Label("Unpin \(t.name)", systemImage: "star.slash")
                } else {
                    Label("Pin \(t.name) to My Teams", systemImage: "star")
                }
            }
        }
    }

    private var showsList: some View {
        let onNow = SportShow.all.filter { !(sports.showHits[$0.name] ?? []).isEmpty }
        let others = SportShow.all.filter { (sports.showHits[$0.name] ?? []).isEmpty }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], alignment: .leading, spacing: 10) {
            if !onNow.isEmpty {
                Section {
                    ForEach(onNow) { sh in showButton(sh) }
                } header: { GroupHeader(title: "ON NOW", live: true) }
            }
            Section {
                ForEach(others) { sh in showButton(sh) }
            } header: { GroupHeader(title: onNow.isEmpty ? "ALL SHOWS" : "NOT ON RIGHT NOW", live: false) }
        }
        .padding(.horizontal, 16)
    }

    private func showButton(_ sh: SportShow) -> some View {
        Button { watchShow = sh } label: {
            ShowCard(show: sh, hit: sports.showHits[sh.name]?.first,
                     haveNet: { !sports.channels(for: $0).isEmpty })
        }
        .buttonStyle(.plain)
    }

    private func dayLabel(_ offset: Int) -> String {
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            let d = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
            return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }
}

// MARK: - Pieces

private struct Chip: View {
    let text: String
    let selected: Bool
    var small = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(small ? .caption.weight(selected ? .bold : .medium) : .subheadline.weight(selected ? .bold : .medium))
                .padding(.horizontal, small ? 12 : 16)
                .padding(.vertical, small ? 6 : 8)
                .background(selected ? Color.xFill : Color.xSurface, in: Capsule())
                .overlay(Capsule().stroke(Color.xLine, lineWidth: selected ? 0 : 1))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct GroupHeader: View {
    let title: String
    let live: Bool

    var body: some View {
        HStack(spacing: 8) {
            if live { Circle().fill(Color.xLive).frame(width: 8, height: 8) }
            Text(title)
                .font(.footnote.bold())
                .tracking(2)
                .foregroundStyle(live ? Color.xLive : Color.xDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

/// One game: status and networks, both teams with scores, then the down & distance or the odds
struct GameCard: View {
    let game: SportGame
    let sports: SportsModel

    var body: some View {
        let g = game
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if g.state == "in" { Circle().fill(Color.xLive).frame(width: 7, height: 7) }
                Text(g.statusText)
                    .font(.caption.weight(g.state == "in" ? .bold : .medium))
                    .foregroundStyle(g.state == "in" ? Color.xLive : Color.xDim)
                    .lineLimit(1)
                if sports.involvesPinned(g) {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(Color.xGold)
                }
                if LiveGames.shared.isFollowing(g) {
                    Image(systemName: "platter.filled.bottom.iphone")
                        .font(.caption2)
                        .foregroundStyle(Color.xAccent)
                        .accessibilityLabel("On Lock Screen")
                }
                Spacer(minLength: 4)
                ForEach(g.networks.prefix(2), id: \.self) { n in
                    let have = sports.haveNetwork(n, g)
                    Text(n)
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(have ? Color.xFill : Color.xLine, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(have ? .white : Color.xDim)
                }
            }
            TeamRow(team: g.away, state: g.state, pinned: sports.isPinned(g, g.away), hasBall: g.possession == "away")
            TeamRow(team: g.home, state: g.state, pinned: sports.isPinned(g, g.home), hasBall: g.possession == "home")
            let extra = g.state == "in" ? g.situation : g.state == "pre" ? g.odds : ""
            if !extra.isEmpty {
                Text(extra)
                    .font(.caption.weight(g.state == "in" ? .semibold : .regular))
                    .foregroundStyle(g.state == "in" ? Color.white : Color.xDim)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.xSurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.xLine, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private struct TeamRow: View {
    let team: SportTeam
    let state: String
    let pinned: Bool
    var hasBall = false

    var body: some View {
        let loser = state == "post" && !team.winner
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(team.color.map { Color(hex: $0) } ?? Color.xLine)
                .frame(width: 4, height: 26)
            Group {
                if team.logo != nil {
                    CachedImage(url: team.logo, maxPixel: 96, contentMode: .fit, placeholderIcon: "sportscourt")
                } else {
                    Text(String(team.abbr.prefix(3))).font(.caption2.bold()).foregroundStyle(Color.xDim)
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    if team.rank > 0 {
                        Text("\(team.rank)").font(.caption2).foregroundStyle(Color.xDim)
                    }
                    Text(team.name)
                        .font(.subheadline.weight(team.winner || state == "in" ? .bold : .semibold))
                        .foregroundStyle(loser ? Color.xDim : .white)
                        .lineLimit(1)
                    if pinned { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Color.xGold) }
                    if hasBall {
                        Image(systemName: "arrowtriangle.left.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.xGold)
                            .accessibilityLabel("has the ball")
                    }
                }
                if !team.record.isEmpty {
                    Text(team.record).font(.caption2).foregroundStyle(Color.xDim)
                }
            }
            Spacer(minLength: 4)
            if state != "pre" {
                Text(team.score)
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .foregroundStyle(loser ? Color.xDim : .white)
            }
        }
    }
}

private struct ShowCard: View {
    let show: SportShow
    let hit: LiveHit?
    let haveNet: (String) -> Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(show.name)
                .font(.headline)
                .lineLimit(2)
            if let hit {
                Text("LIVE until \(hit.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption.bold())
                    .foregroundStyle(Color.xLive)
                Text(hit.title)
                    .font(.caption)
                    .foregroundStyle(Color.xDim)
                    .lineLimit(1)
            } else {
                Text(show.blurb)
                    .font(.caption)
                    .foregroundStyle(Color.xDim)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                ForEach(show.nets.prefix(3), id: \.self) { n in
                    let have = haveNet(n)
                    Text(n)
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(have ? Color.xFill : Color.xLine, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(have ? .white : Color.xDim)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .padding(12)
        .background(Color.xSurface, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(hit != nil ? Color.xLive.opacity(0.6) : Color.xLine, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

/// "Which channel?" for a game or show
struct WatchSheet: View {
    let title: String
    let subtitle: String
    let options: [(String, Item)]
    let emptyMessage: String
    /// For a game: adds the Lock Screen follow button
    var game: SportGame? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if options.isEmpty {
                        Text(emptyMessage).foregroundStyle(.secondary)
                    } else {
                        ForEach(options.indices, id: \.self) { i in
                            let option = options[i]
                            Button { play(option.1) } label: {
                                HStack(spacing: 12) {
                                    CachedImage(url: option.1.artURL, maxPixel: 160, contentMode: .fit, placeholderIcon: "tv")
                                        .frame(width: 56, height: 40)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(name(option.1)).lineLimit(2)
                                        Text(option.0).font(.caption).foregroundStyle(Color.xAccent).lineLimit(1)
                                    }
                                    Spacer()
                                    if model.player.isDead(option.1.id) {
                                        Text("NO SIGNAL").font(.caption2.bold()).foregroundStyle(Color.xWarning)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                } header: {
                    Text(subtitle).textCase(nil)
                }
            }
            .scrollContentBackground(.hidden)
            .xScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if let game, game.state != "post" {
                    ToolbarItem(placement: .primaryAction) {
                        let following = LiveGames.shared.isFollowing(game)
                        Button {
                            LiveGames.shared.toggle(game)
                            model.sports.startScoreWatch()
                        } label: {
                            Label(following ? "Following" : "Follow",
                                  systemImage: following ? "checkmark.circle.fill" : "platter.filled.bottom.iphone")
                                .labelStyle(.titleAndIcon)
                        }
                        .accessibilityLabel(following ? "Stop following on Lock Screen" : "Follow on Lock Screen")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func name(_ ch: Item) -> String {
        model.library(.live)?.title(ch) ?? ch.name
    }

    private func play(_ ch: Item) {
        let lib = model.library(.live)
        func playItem(_ c: Item) -> PlayItem {
            PlayItem(kind: .live, id: c.id, title: lib?.title(c) ?? c.name,
                     subtitle: title, art: c.artURL)
        }
        let queue = options.map { playItem($0.1) }
        let player = model.player
        dismiss()
        // let the sheet finish closing before the full-screen player opens
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            player.open(playItem(ch), queue: queue)
        }
    }
}

/// "Your team scored" banner, shown over everything for 9 seconds
struct ScoreBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let a = model.sports.alert {
            HStack(spacing: 10) {
                Image(systemName: "sportscourt.fill").foregroundStyle(Color.xGold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title).font(.subheadline.bold())
                    Text(a.line).font(.caption.monospacedDigit()).foregroundStyle(Color.xDimText)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.xRaised, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.xGold.opacity(0.5), lineWidth: 1))
            .shadow(radius: 10)
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { model.sports.alert = nil }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Dismiss")
        }
    }
}
