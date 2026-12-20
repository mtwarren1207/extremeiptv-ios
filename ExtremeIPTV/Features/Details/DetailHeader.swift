import SwiftUI

/// The top of a description page: a wide picture fading into the background, the poster, title and details
struct DetailHeader: View {
    let title: String
    let poster: URL?
    let backdrop: URL?
    let meta: String
    var watched = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.xPanel
                .frame(height: 230)
                .overlay {
                    if let backdrop {
                        CachedImage(url: backdrop, maxPixel: 1000)
                    } else {
                        CachedImage(url: poster, maxPixel: 300)
                            .blur(radius: 24)
                            .opacity(0.6)
                    }
                }
                .clipped()
                .overlay {
                    LinearGradient(colors: [.clear, Color.xBackground.opacity(0.7), Color.xBackground],
                                   startPoint: .top, endPoint: .bottom)
                }

            HStack(alignment: .bottom, spacing: 14) {
                Color.xRaised
                    .frame(width: 100, height: 150)
                    .overlay { CachedImage(url: poster, maxPixel: 400, placeholderIcon: "film") }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(radius: 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.title2.bold())
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.footnote)
                            .foregroundStyle(Color.xDimText)
                    }
                    if watched {
                        Label("Watched", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold())
                            .foregroundStyle(Color.xWatched)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .offset(y: 40)
        }
        .padding(.bottom, 40)
    }
}

/// A plot that shows 4 lines and opens with "More"
struct ExpandableText: View {
    let text: String
    var lines = 4
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.body)
                .foregroundStyle(Color.xDimText)
                .lineLimit(expanded ? nil : lines)
                .fixedSize(horizontal: false, vertical: true)
            if text.count > 180 {
                Button(expanded ? "Less" : "More") { withAnimation { expanded.toggle() } }
                    .font(.subheadline.bold())
            }
        }
    }
}

/// "Cast" / "Director" lines
struct CreditLine: View {
    let label: String
    let value: String

    var body: some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption.bold())
                    .foregroundStyle(Color.xDim)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(Color.xDimText)
            }
        }
    }
}

/// Spinner or "couldn't load" with a retry
struct DetailLoadState: View {
    let loading: Bool
    let error: String?
    let retry: () -> Void

    var body: some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity).padding()
        } else if let error {
            VStack(spacing: 8) {
                Text("Couldn't load the description")
                    .font(.subheadline.bold())
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try again", action: retry)
                    .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
    }
}

/// The big wide button(s) on a description page
struct PlayButtons: View {
    let playTitle: String
    var resumeSeconds: Double = 0
    let play: () -> Void
    let startOver: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: play) {
                Label(resumeSeconds >= 15 ? "Resume from \(formatTime(resumeSeconds))" : playTitle,
                      systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.xFill)
            if resumeSeconds >= 15 {
                Button(action: startOver) {
                    Label("Start over", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
