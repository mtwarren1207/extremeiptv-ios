import SwiftUI

/// The full-screen player with its own controls.
/// Tap: show / hide controls. Double-tap left or right: back / forward 10 s (tap again to add more).
/// Swipe down: shrink to the mini-player.
struct FullPlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var scrubTime: Double = 0
    @State private var dragOffset: CGFloat = 0
    @State private var seekSide = 0          // -1 left, 1 right, 0 none
    @State private var seekAmount = 0
    @State private var seekTask: Task<Void, Never>?
    @State private var showInfo = false
    @State private var haptic = 0

    private var player: PlayerController { model.player }
    private var isLive: Bool { player.item?.kind == .live }
    private var landscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VideoSurface(view: player.videoView, id: player.engineID)
                .ignoresSafeArea()

            tapLayer.ignoresSafeArea()

            if player.errorTitle == nil {
                if controlsVisible {
                    controls.transition(.opacity)
                } else if player.isBuffering {
                    LoadingRing().allowsHitTesting(false)
                }
            } else {
                errorLayer
            }

            if seekSide != 0 { seekFlash }

            if let note = player.retryNote, player.errorTitle == nil {
                VStack {
                    HStack(spacing: 8) {
                        LoadingRing(size: 16, lineWidth: 2)
                        Text(note).font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.xWarning.opacity(0.5), lineWidth: 1))
                    .padding(.top, 76)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let next = player.nextUp {
                nextUpCard(next)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, .dark)
        .offset(y: dragOffset)
        .scaleEffect(1 - min(dragOffset, 300) / 3000)
        .statusBarHidden(!controlsVisible && player.errorTitle == nil)
        .persistentSystemOverlays(controlsVisible ? .automatic : .hidden)
        .animation(.easeInOut(duration: 0.25), value: player.retryNote)
        .animation(.spring(response: 0.4), value: player.nextUp)
        .animation(.easeInOut(duration: 0.2), value: player.isBuffering)
        .sensoryFeedback(.impact(weight: .light), trigger: haptic)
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
                .onTapGesture(count: 2) { doubleTap(-1) }
                .onTapGesture { toggleControls() }
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { doubleTap(1) }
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

    /// Each double-tap skips 10 s; quick repeats add up (+10, +20, +30…)
    private func doubleTap(_ side: Int) {
        guard player.duration > 0 else {
            toggleControls()
            return
        }
        player.skip(by: Double(side * 10))
        haptic += 1
        withAnimation(.spring(response: 0.3)) {
            seekAmount = seekSide == side ? seekAmount + 10 : 10
            seekSide = side
        }
        seekTask?.cancel()
        seekTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.3)) { seekSide = 0 }
        }
    }

    private var seekFlash: some View {
        GeometryReader { g in
            ZStack {
                // a soft glow on the side you tapped
                Ellipse()
                    .fill(RadialGradient(colors: [.white.opacity(0.18), .clear],
                                         center: .center, startRadius: 0, endRadius: g.size.height * 0.6))
                    .frame(width: g.size.width * 0.8, height: g.size.height * 1.3)
                    .position(x: seekSide < 0 ? 0 : g.size.width, y: g.size.height / 2)
                VStack(spacing: 6) {
                    Image(systemName: seekSide < 0 ? "backward.fill" : "forward.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .symbolEffect(.bounce, value: seekAmount)
                    Text("\(seekAmount) seconds")
                        .font(.footnote.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText())
                }
                .foregroundStyle(.white)
                .frame(width: 120, height: 120)
                .background(.ultraThinMaterial, in: Circle())
                .position(x: seekSide < 0 ? g.size.width * 0.22 : g.size.width * 0.78, y: g.size.height / 2)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func toggleControls() {
        if controlsVisible {
            withAnimation(.easeOut(duration: 0.25)) { controlsVisible = false }
        } else {
            showControls()
        }
    }

    /// Shows the controls and hides them again after 4 s of playing
    private func showControls() {
        withAnimation(.easeOut(duration: 0.25)) { controlsVisible = true }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && player.isPlaying && !scrubbing {
                withAnimation(.easeOut(duration: 0.4)) { controlsVisible = false }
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
        .padding(.horizontal, landscape ? 24 : 16)
        .padding(.vertical, 8)
        .foregroundStyle(.white)
        .background { scrims.allowsHitTesting(false) }
    }

    /// Dark fades at the top and bottom so the buttons stand out on bright pictures
    private var scrims: some View {
        ZStack {
            Color.black.opacity(0.18)
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.8), .black.opacity(0.35), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 190)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 260)
            }
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { player.minimize() } label: {
                Image(systemName: "chevron.down").font(.system(size: 17, weight: .bold))
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Shrink player")

            if let art = player.item?.art {
                CachedImage(url: art, maxPixel: 160, contentMode: isLive ? .fit : .fill, placeholderIcon: "tv")
                    .padding(isLive ? 4 : 0)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(player.item?.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
                if let now = player.nowShowing {
                    HStack(spacing: 4) {
                        Text("NOW").font(.caption2.weight(.heavy)).foregroundStyle(Color.xAccent)
                        Text(now).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                    }
                } else if let s = player.item?.subtitle {
                    Text(s)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 4)
            Spacer(minLength: 4)

            // info, AirPlay and PiP share one glass capsule
            HStack(spacing: 0) {
                Button { showInfo = true } label: {
                    Image(systemName: "info.circle").font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(isLive ? "Program guide" : "Description")

                AirPlayButton()
                    .frame(width: 40, height: 40)
                    .accessibilityLabel("AirPlay")

                if player.canPiP {
                    Button { player.startPictureInPicture() } label: {
                        Image(systemName: "pip.enter").font(.system(size: 16, weight: .semibold))
                            .frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("Picture in Picture")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 2)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5))

            Button { player.close() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold))
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Stop and close")
        }
    }

    private var centerButtons: some View {
        HStack(spacing: landscape ? 64 : 40) {
            if isLive {
                Button { player.zap(-1); haptic += 1; showControls() } label: {
                    Image(systemName: "backward.end.fill").font(.system(size: 22, weight: .semibold))
                }
                .buttonStyle(GlassCircleStyle(size: 60))
                .disabled(!player.canZap)
                .opacity(player.canZap ? 1 : 0.35)
                .accessibilityLabel("Previous channel")
            } else {
                Button { player.skip(by: -10); haptic += 1; showControls() } label: {
                    Image(systemName: "gobackward.10").font(.system(size: 24, weight: .semibold))
                }
                .buttonStyle(GlassCircleStyle(size: 60))
                .accessibilityLabel("Back 10 seconds")
            }

            Button { player.togglePlay(); haptic += 1; showControls() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 38, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: player.isPlaying ? 0 : 3)
                    .opacity(player.isBuffering ? 0.35 : 1)
            }
            .buttonStyle(GlassCircleStyle(size: 92, prominent: true))
            .overlay {
                if player.isBuffering { LoadingRing(size: 104, lineWidth: 3).allowsHitTesting(false) }
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            if isLive {
                Button { player.zap(1); haptic += 1; showControls() } label: {
                    Image(systemName: "forward.end.fill").font(.system(size: 22, weight: .semibold))
                }
                .buttonStyle(GlassCircleStyle(size: 60))
                .disabled(!player.canZap)
                .opacity(player.canZap ? 1 : 0.35)
                .accessibilityLabel("Next channel")
            } else {
                Button { player.skip(by: 10); haptic += 1; showControls() } label: {
                    Image(systemName: "goforward.10").font(.system(size: 24, weight: .semibold))
                }
                .buttonStyle(GlassCircleStyle(size: 60))
                .accessibilityLabel("Forward 10 seconds")
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if player.duration > 0 {
                Scrubber(duration: player.duration,
                         current: player.currentTime,
                         scrubbing: $scrubbing,
                         scrubTime: $scrubTime,
                         onBegin: { hideTask?.cancel(); haptic += 1 },
                         onCommit: { t in
                             player.seek(to: t)
                             showControls()
                         })

                let shown = scrubbing ? scrubTime : player.currentTime
                HStack {
                    Text(formatTime(shown))
                    Spacer()
                    Text("−" + formatTime(player.duration - shown))
                }
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            }

            HStack(spacing: 8) {
                if isLive { LiveBadge() }
                Text(player.engineKind.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                tracksMenu
                Button { player.setFill(!player.fill); haptic += 1; showControls() } label: {
                    GlassChip(icon: player.fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                              text: player.fill ? "Fit" : "Fill", showText: landscape, active: player.fill)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.fill ? "Show whole picture" : "Fill the screen")
                Button { Orientation.toggleLandscape(); showControls() } label: {
                    GlassChip(icon: "rotate.right", text: "Rotate", showText: landscape)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rotate")
            }
        }
        .padding(.bottom, landscape ? 4 : 8)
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
            GlassChip(icon: "captions.bubble.fill", text: "Audio & Subtitles", showText: landscape)
        }
        .accessibilityLabel("Audio and subtitles")
        .simultaneousGesture(TapGesture().onEnded { player.reloadTracks(); hideTask?.cancel() })
    }

    // MARK: Error and next episode

    private var errorLayer: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea().allowsHitTesting(false)
            VStack {
                topBar.padding(.horizontal, 16).padding(.top, 8)
                Spacer()
                errorCard
                Spacer()
            }
            .foregroundStyle(.white)
        }
        .transition(.opacity)
    }

    private var errorCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color.xWarning.opacity(0.35), Color.xError.opacity(0.25)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 72, height: 72)
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.xWarning)
            }
            Text(player.errorTitle ?? "")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            if let d = player.errorDetail {
                ScrollView {
                    Text(d)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .frame(maxHeight: 180)
            }
            HStack(spacing: 12) {
                Button { player.retry() } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.xFill)
                Button { player.close() } label: {
                    Text("Close")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
        .padding(24)
        .frame(maxWidth: 440)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .padding()
    }

    private func nextUpCard(_ next: PlayItem) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                HStack(spacing: 14) {
                    Color.xRaised
                        .frame(width: 112, height: 63)
                        .overlay { CachedImage(url: next.art, maxPixel: 300, placeholderIcon: "play.rectangle") }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("UP NEXT")
                            .font(.caption2.weight(.heavy))
                            .tracking(1.5)
                            .foregroundStyle(Color.xAccent)
                        Text(next.title)
                            .font(.subheadline.bold())
                            .lineLimit(2)
                        Button("Cancel") { player.cancelNextUp() }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Button { player.playNextNow() } label: {
                        ZStack {
                            Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                            Circle()
                                .trim(from: 0, to: CGFloat(player.nextUpSeconds) / 10)
                                .stroke(Color.xAccent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 1), value: player.nextUpSeconds)
                            Image(systemName: "play.fill").font(.system(size: 18, weight: .bold))
                        }
                        .frame(width: 50, height: 50)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play next episode now, starts in \(player.nextUpSeconds) seconds")
                }
                .foregroundStyle(.white)
                .padding(12)
                .frame(maxWidth: 420)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.4), radius: 20)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 110)
    }
}
