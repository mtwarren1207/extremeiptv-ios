import SwiftUI

/// The bar above the tab bar while something plays and the full player is shrunk. Tap to open it again.
struct MiniPlayerBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        if let item = player.item, player.presentation == .mini {
            HStack(spacing: 12) {
                CachedImage(url: item.art, maxPixel: 160,
                            contentMode: item.kind == .live ? .fit : .fill,
                            placeholderIcon: item.kind.icon)
                    .frame(width: 54, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    status(player, item)
                        .font(.caption)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)

                Button { player.togglePlay() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                Button { player.close() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 36, height: 40)
                }
                .accessibilityLabel("Stop and close")
            }
            .foregroundStyle(.primary)
            .padding(.leading, 8)
            .padding(.trailing, 4)
            .padding(.vertical, 6)
            .background(Color.xSurface)
            .overlay(alignment: .bottom) {
                if player.duration > 0 {
                    GeometryReader { g in
                        Rectangle()
                            .fill(Color.xAccent)
                            .frame(width: g.size.width * min(1, player.currentTime / player.duration), height: 2)
                    }
                    .frame(height: 2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.xLine))
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .onTapGesture { player.presentation = .full }
            .accessibilityAction(named: "Open player") { player.presentation = .full }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func status(_ player: PlayerController, _ item: PlayItem) -> some View {
        if player.errorTitle != nil {
            Text("Couldn't play. Tap for details").foregroundStyle(Color.xError)
        } else if let note = player.retryNote {
            Text(note).foregroundStyle(Color.xWarning)
        } else if player.isBuffering {
            Text("Loading…").foregroundStyle(.secondary)
        } else {
            Text(player.nowShowing.map { "Now: \($0)" } ?? item.subtitle ?? item.kind.label).foregroundStyle(.secondary)
        }
    }
}
