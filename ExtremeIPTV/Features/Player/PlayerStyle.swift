import SwiftUI

// Building blocks for the player's look: frosted-glass buttons, the glowing progress bar,
// the loading ring and the LIVE badge.

/// A round frosted-glass button that shrinks a little when pressed
struct GlassCircleStyle: ButtonStyle {
    var size: CGFloat = 44
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                if prominent {
                    Circle().fill(.white.opacity(0.18))
                        .background(.ultraThinMaterial, in: Circle())
                } else {
                    Circle().fill(.ultraThinMaterial)
                }
            }
            .overlay(Circle().strokeBorder(.white.opacity(prominent ? 0.35 : 0.14), lineWidth: prominent ? 1 : 0.5))
            .shadow(color: .black.opacity(0.35), radius: prominent ? 16 : 6, y: 2)
            .contentShape(Circle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A frosted-glass pill with an icon (and a label when there's room)
struct GlassChip: View {
    let icon: String
    let text: String
    var showText = true
    var active = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
            if showText {
                Text(text)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(active ? Color.xAccent : .white)
        .padding(.horizontal, showText ? 14 : 11)
        .frame(height: 38)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(active ? Color.xAccent.opacity(0.6) : .white.opacity(0.14), lineWidth: active ? 1 : 0.5))
        .contentShape(Capsule())
    }
}

/// Spinning gradient ring shown while the stream loads
struct LoadingRing: View {
    var size: CGFloat = 64
    var lineWidth: CGFloat = 4

    var body: some View {
        TimelineView(.animation) { ctx in
            let angle = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(AngularGradient(colors: [Color.xAccent.opacity(0), Color.xAccent, Color.xViolet],
                                        center: .center, startAngle: .degrees(0), endAngle: .degrees(260)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(angle))
                .shadow(color: Color.xAccent.opacity(0.7), radius: 6)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Loading")
    }
}

/// Red LIVE badge with a pulsing dot
struct LiveBadge: View {
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.xLive)
                .frame(width: 8, height: 8)
                .overlay(
                    Circle()
                        .stroke(Color.xLive, lineWidth: 2)
                        .scaleEffect(pulse ? 2.4 : 1)
                        .opacity(pulse ? 0 : 0.8)
                )
            Text("LIVE")
                .font(.caption.weight(.heavy))
                .tracking(1.5)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.xLive.opacity(0.5), lineWidth: 1))
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityLabel("Live")
    }
}

/// The progress bar: thin and glowing, grows when you drag it and shows the time in a bubble
struct Scrubber: View {
    let duration: Double
    let current: Double
    @Binding var scrubbing: Bool
    @Binding var scrubTime: Double
    let onBegin: () -> Void
    let onCommit: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let shown = scrubbing ? scrubTime : min(current, duration)
            let frac = duration > 0 ? CGFloat(max(0, min(1, shown / duration))) : 0
            let barHeight: CGFloat = scrubbing ? 8 : 4
            let knob: CGFloat = scrubbing ? 24 : 14

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.22))
                    .frame(height: barHeight)
                Capsule()
                    .fill(LinearGradient(colors: [Color.xAccent, Color.xViolet], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(barHeight, w * frac), height: barHeight)
                    .shadow(color: Color.xAccent.opacity(0.6), radius: 6)
                Circle()
                    .fill(.white)
                    .frame(width: knob, height: knob)
                    .shadow(color: Color.xAccent.opacity(0.9), radius: scrubbing ? 12 : 5)
                    .offset(x: w * frac - knob / 2)
            }
            .frame(height: 32)
            .overlay(alignment: .topLeading) {
                if scrubbing {
                    Text(formatTime(scrubTime))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.xAccent.opacity(0.5), lineWidth: 1))
                        .fixedSize()
                        .frame(width: 90)
                        .offset(x: min(max(0, w * frac - 45), w - 90), y: -40)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !scrubbing {
                            withAnimation(.spring(response: 0.25)) { scrubbing = true }
                            onBegin()
                        }
                        scrubTime = Double(max(0, min(1, v.location.x / w))) * duration
                    }
                    .onEnded { _ in
                        onCommit(scrubTime)
                        withAnimation(.spring(response: 0.3)) { scrubbing = false }
                    }
            )
        }
        .frame(height: 32)
        .animation(.spring(response: 0.25), value: scrubbing)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { min(current, duration) }, set: { onCommit($0) }), in: 0...max(duration, 1)) {
                Text("Position")
            }
        }
    }
}
