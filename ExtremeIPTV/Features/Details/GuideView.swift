import SwiftUI

/// A live channel's program guide: what's on now (with a progress bar) and what's coming up
struct GuideView: View {
    let account: Account
    let streamID: String

    @State private var programs: [Program] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let current = programs.first { $0.start <= now && now < $0.end }
            let upcoming = programs.filter { $0.start > now }
            VStack(alignment: .leading, spacing: 16) {
                if loading && programs.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if let error, programs.isEmpty {
                    VStack(spacing: 8) {
                        Text("Couldn't load the guide").font(.subheadline.bold())
                        Text(error).font(.caption).foregroundStyle(.secondary)
                        Button("Try again", action: load).buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                } else if current == nil && upcoming.isEmpty {
                    Text("This channel has no guide information.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding()
                } else {
                    if let current {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("ON NOW")
                                .font(.caption.bold())
                                .foregroundStyle(Color.xLive)
                            Text(current.title).font(.title3.bold())
                            Text(timeRange(current))
                                .font(.caption)
                                .foregroundStyle(Color.xDim)
                            ProgressView(value: current.progress(at: now))
                                .tint(Color.xAccent)
                            if !current.description.isEmpty {
                                Text(current.description)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.xDimText)
                            }
                        }
                    }
                    if !upcoming.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("COMING UP")
                                .font(.caption.bold())
                                .foregroundStyle(Color.xDim)
                            ForEach(upcoming) { p in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Text(p.start.formatted(date: .omitted, time: .shortened))
                                            .font(.subheadline.monospacedDigit())
                                            .foregroundStyle(Color.xAccent)
                                            .frame(width: 76, alignment: .leading)
                                        Text(p.title).font(.subheadline.bold())
                                    }
                                    if !p.description.isEmpty {
                                        Text(p.description)
                                            .font(.caption)
                                            .foregroundStyle(Color.xDimText)
                                            .lineLimit(2)
                                            .padding(.leading, 76)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .task(id: streamID) { load() }
    }

    private func timeRange(_ p: Program) -> String {
        "\(p.start.formatted(date: .omitted, time: .shortened)) – \(p.end.formatted(date: .omitted, time: .shortened))"
    }

    private func load() {
        loading = true
        error = nil
        Task {
            do { programs = try await Details.guide(account, streamID: streamID) }
            catch { self.error = friendlyMessage(error) }
            loading = false
        }
    }
}

/// The guide as its own sheet (from a channel's long-press menu)
struct GuideSheet: View {
    let account: Account
    let item: Item
    let title: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                GuideView(account: account, streamID: item.id)
                    .padding(16)
            }
            .xScreenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The ⓘ sheet in the player: guide for live TV, description for movies and episodes
struct PlayerInfoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let player = model.player
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let item = player.item {
                        if item.kind == .live, let account = model.active {
                            GuideView(account: account, streamID: item.id)
                        } else {
                            if let s = item.subtitle {
                                Text(s).font(.subheadline).foregroundStyle(Color.xDim)
                            }
                            Text(item.plot ?? "No description for this one.")
                                .foregroundStyle(item.plot == nil ? .secondary : Color.xDimText)
                            if item.kind == .series, let next = nextEpisode(player) {
                                Button {
                                    dismiss()
                                    player.play(next, queue: player.queue)
                                } label: {
                                    Label("Next: \(next.title)", systemImage: "forward.end.fill")
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.xFill)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .xScreenBackground()
            .navigationTitle(player.item?.title ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func nextEpisode(_ player: PlayerController) -> PlayItem? {
        guard let item = player.item, let i = player.queue.firstIndex(where: { $0.id == item.id }),
              i + 1 < player.queue.count else { return nil }
        return player.queue[i + 1]
    }
}
