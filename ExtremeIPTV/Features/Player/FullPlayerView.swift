import SwiftUI

/// The full-screen player with its own controls.
/// Tap: show / hide controls. Double-tap left or right: back / forward 10 s. Swipe down: shrink to the mini-player.
struct FullPlayerView: View {
    @Environment(AppModel.self) private var model

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var scrubTime: Double = 0
    @State private var dragOffset: CGFloat = 0
    @State private var seekFlash: String?
    @State private var showInfo = false

    private var player: PlayerController { model.player }
    private var isLive: Bool { player.item?.kind == .live }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoSurface(view: player.videoView, id: player.engineID)
                .ignoresSafeArea()

            tapLayer.ignoresSafeArea()

            if player.isBuffering && player.errorTitle == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .allowsHitTesting(false)
            }

            if let flash = seekFlash {
                Text(flash)
                    .font(.title2.bold())
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.black.opacity(0.6), in: Capsule())
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }

            if player.errorTitle != nil {
                VStack {
                    topBar.padding(.horizontal, 16).padding(.top, 8)
                    Spacer()
                    errorCard
                    Spacer()
                }
                .foregroundStyle(.white)
            } else if controlsVisible {
                controls.transition(.opacity)
            }

            if let note = player.retryNote, player.errorTitle == nil {
                VStack {
                    Text(note)
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.xFill, in: Capsule())
                        .foregroundStyle(.white)
                        .padding(.top, 70)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            if let next = player.nextUp {
                nextUpCard(next)
            }
        }
        .offset(y: dragOffset)
        .statusBarHidden(!controlsVisible && player.errorTitle == nil)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .onAppear {
            Orientation.allowLandscape(true)
            showControls()
        }
        .onDisappear {
            Orientation.allowLandscape(false)
        }
        .sheet(isPresented: $showInfo) { PlayerInfoSheet() }
        .overlay(alignment: .top) { ScoreBanner() }
        .animation(.spring(duration: 0.35), value: model.sports.alert)
    }

    // MARK: Gestures

    private var tapLayer: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { doubleTap(-10) }
                .onTapGesture { toggleControls() }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { doubleTap(10) }
                .onTapGesture { toggleControls() }
        }
        .gesture(
            DragGesture(minimumDistance: 20)
                .onChanged { v in
                    if v.translation.height > 0 && abs(v.translation.height) > abs(v.translation.width) {
                        dragOffset = v.translation.height
                    }
                }
                .onEnded { v in
                    if v.translation.height > 120 {
                        dragOffset = 0
                        player.minimize()
                    } else {
                        withAnimation(.spring) { dragOffset = 0 }
                    }
                }
        )
    }

    private func doubleTap(_ seconds: Double) {
        guard player.duration > 0 else {
            toggleControls()
            return
        }
        player.skip(by: seconds)
        seekFlash = seconds > 0 ? "+\(Int(seconds)) s" : "−\(Int(-seconds)) s"
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            seekFlash = nil
        }
    }

    private func toggleControls() {
        if controlsVisible {
            withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
        } else {
            showControls()
        }
    }

    /// Shows the controls and hides them again after 4 s of playing
    private func showControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && player.isPlaying && !scrubbing {
                withAnimation(.easeOut(duration: 0.3)) { controlsVisible = false }
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            centerButtons
            Spacer()
            bottomBar
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [.black.opacity(0.75), .clear, .clear, .black.opacity(0.8)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Button { player.minimize() } label: {
                Image(systemName: "chevron.down")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Shrink player")

            VStack(alignment: .leading, spacing: 2) {
                Text(player.item?.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
                if let s = player.nowShowing.map({ "Now: \($0)" }) ?? player.item?.subtitle {
                    Text(s)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            Spacer()

            Button { showInfo = true } label: {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(isLive ? "Program guide" : "Description")

            AirPlayButton()
                .frame(width: 44, height: 44)
                .accessibilityLabel("AirPlay")

            if player.canPiP {
                Button { player.startPictureInPicture() } label: {
                    Image(systemName: "pip.enter")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Picture in Picture")
            }

            Button { player.close() } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Stop and close")
        }
    }

    private var centerButtons: some View {
        HStack(spacing: 48) {
            if isLive {
                Button { player.zap(-1); showControls() } label: {
                    Image(systemName: "backward.end.fill")
                }
                .disabled(!player.canZap)
                .opacity(player.canZap ? 1 : 0.3)
                .accessibilityLabel("Previous channel")
            } else {
                Button { player.skip(by: -10); showControls() } label: {
                    Image(systemName: "gobackward.10")
                }
                .accessibilityLabel("Back 10 seconds")
            }

            Button { player.togglePlay(); showControls() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 46))
                    .frame(width: 76, height: 76)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            if isLive {
                Button { player.zap(1); showControls() } label: {
                    Image(systemName: "forward.end.fill")
                }
                .disabled(!player.canZap)
                .opacity(player.canZap ? 1 : 0.3)
                .accessibilityLabel("Next channel")
            } else {
                Button { player.skip(by: 10); showControls() } label: {
                    Image(systemName: "goforward.10")
                }
                .accessibilityLabel("Forward 10 seconds")
            }
        }
        .font(.system(size: 30, weight: .semibold))
    }

    private var bottomBar: some View {
        VStack(spacing: 4) {
            if player.duration > 0 {
                Slider(value: Binding(get: { scrubbing ? scrubTime : min(player.currentTime, player.duration) },
                                      set: { scrubTime = $0 }),
                       in: 0...player.duration) { editing in
                    if editing {
                        scrubbing = true
                        scrubTime = player.currentTime
                        hideTask?.cancel()
                    } else {
                        player.seek(to: scrubTime)
                        scrubbing = false
                        showControls()
                    }
                }
                .tint(.xAccent)

                let shown = scrubbing ? scrubTime : player.currentTime
                HStack {
                    Text(formatTime(shown))
                    Spacer()
                    Text("−" + formatTime(player.duration - shown))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
            }

            HStack(spacing: 22) {
                if isLive {
                    Text("LIVE")
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.xLive, in: RoundedRectangle(cornerRadius: 4))
                }
                Text(player.engineKind.label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
                Spacer()
                tracksMenu
                Button { player.setFill(!player.fill); showControls() } label: {
                    Image(systemName: player.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityLabel(player.fill ? "Show whole picture" : "Fill the screen")
                Button { Orientation.toggleLandscape(); showControls() } label: {
                    Image(systemName: "rotate.right")
                }
                .accessibilityLabel("Rotate")
            }
            .font(.title3)
            .padding(.top, 4)
        }
    }

    private var tracksMenu: some View {
        Menu {
            if player.audioTracks.count > 1 {
                Section("Audio") {
                    ForEach(player.audioTracks) { t in
                        Button { player.selectAudio(t) } label: {
                            if t.selected { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                        }
                    }
                }
            }
            if !player.subtitleTracks.isEmpty {
                Section("Subtitles") {
                    ForEach(player.subtitleTracks) { t in
                        Button { player.selectSubtitle(t) } label: {
                            if t.selected { Label(t.name, systemImage: "checkmark") } else { Text(t.name) }
                        }
                    }
                }
            }
            if player.audioTracks.count <= 1 && player.subtitleTracks.isEmpty {
                Text("No other audio or subtitle tracks")
            }
        } label: {
            Image(systemName: "captions.bubble")
        }
        .accessibilityLabel("Audio and subtitles")
        .simultaneousGesture(TapGesture().onEnded { player.reloadTracks(); hideTask?.cancel() })
    }

    // MARK: Error and next episode

    private var errorCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.xWarning)
            Text(player.errorTitle ?? "")
                .font(.headline)
                .multilineTextAlignment(.center)
            if let d = player.errorDetail {
                ScrollView {
                    Text(d)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                }
                .frame(maxHeight: 200)
            }
            HStack(spacing: 12) {
                Button("Try again") { player.retry() }
                    .buttonStyle(.borderedProminent)
                Button("Close") { player.close() }
                    .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(maxWidth: 460)
        .background(Color.xSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: 18))
        .padding()
    }

    private func nextUpCard(_ next: PlayItem) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Up next in \(player.nextUpSeconds)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                    Text(next.title)
                        .font(.headline)
                        .lineLimit(2)
                    HStack {
                        Button("Play now") { player.playNextNow() }
                            .buttonStyle(.borderedProminent)
                        Button("Cancel") { player.cancelNextUp() }
                            .buttonStyle(.bordered)
                    }
                }
                .foregroundStyle(.white)
                .padding(16)
                .frame(maxWidth: 320, alignment: .leading)
                .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(24)
    }
}
