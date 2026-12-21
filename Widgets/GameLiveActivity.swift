import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ExtremeIPTVWidgets: WidgetBundle {
    var body: some Widget {
        GameLiveActivity()
    }
}

private let cyan = Color(red: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255)
private let gold = Color(red: 1, green: 0xC8 / 255, blue: 0x57 / 255)
private let liveRed = Color(red: 0xE5 / 255, green: 0x39 / 255, blue: 0x35 / 255)
private let night = Color(red: 0x07 / 255, green: 0x0B / 255, blue: 0x14 / 255)

/// The live score on the Lock Screen and in the Dynamic Island. Tapping it plays the game.
struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            LockScreenView(a: context.attributes, s: context.state, stale: context.isStale)
                .widgetURL(context.attributes.watchURL)
                .activityBackgroundTint(night.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let a = context.attributes, s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    TeamColumn(league: a.leagueKey, abbr: a.awayAbbr, color: a.awayColor,
                               score: s.awayScore, showScore: s.state != "pre", hasBall: s.possession == "away")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TeamColumn(league: a.leagueKey, abbr: a.homeAbbr, color: a.homeColor,
                               score: s.homeScore, showScore: s.state != "pre", hasBall: s.possession == "home")
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        StatusText(s: s)
                        Text(a.leagueLabel + (a.network.isEmpty ? "" : " · " + a.network))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        if !s.situation.isEmpty && s.state == "in" {
                            Text(s.situation).font(.caption.weight(.semibold)).lineLimit(1)
                        }
                        Spacer()
                        Label("Watch", systemImage: "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(cyan)
                    }
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    TeamMark(league: a.leagueKey, abbr: a.awayAbbr, color: a.awayColor, size: 20)
                    Text(s.state == "pre" ? a.awayAbbr : s.awayScore)
                        .font(.caption.weight(.heavy).monospacedDigit())
                }
            } compactTrailing: {
                HStack(spacing: 4) {
                    Text(s.state == "pre" ? a.homeAbbr : s.homeScore)
                        .font(.caption.weight(.heavy).monospacedDigit())
                    TeamMark(league: a.leagueKey, abbr: a.homeAbbr, color: a.homeColor, size: 20)
                }
            } minimal: {
                Text(s.state == "pre" ? "vs" : "\(s.awayScore)-\(s.homeScore)")
                    .font(.system(size: 11, weight: .heavy).monospacedDigit())
                    .minimumScaleFactor(0.6)
            }
            .widgetURL(a.watchURL)
            .keylineTint(s.state == "in" ? liveRed : cyan)
        }
    }
}

/// Logo if the app could save it, otherwise a circle in the team color with its abbreviation
private struct TeamMark: View {
    let league: String
    let abbr: String
    let color: UInt32?
    var size: CGFloat = 34

    var body: some View {
        if let img = LogoStore.image(league, abbr) {
            Image(uiImage: img)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Circle()
                .fill(Color.team(color))
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .overlay(
                    Text(String(abbr.prefix(4)))
                        .font(.system(size: size * 0.32, weight: .heavy))
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(.white)
                        .padding(2)
                )
                .frame(width: size, height: size)
        }
    }
}

private struct TeamColumn: View {
    let league: String
    let abbr: String
    let color: UInt32?
    let score: String
    let showScore: Bool
    let hasBall: Bool

    var body: some View {
        VStack(spacing: 4) {
            TeamMark(league: league, abbr: abbr, color: color, size: 36)
            HStack(spacing: 3) {
                if hasBall { Image(systemName: "football.fill").font(.system(size: 8)).foregroundStyle(gold) }
                Text(showScore ? score : abbr)
                    .font(.title2.weight(.heavy).monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
        .padding(.top, 4)
    }
}

private struct StatusText: View {
    let s: GameActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 4) {
            if s.state == "in" { Circle().fill(liveRed).frame(width: 6, height: 6) }
            Text(s.status)
                .font(.caption.weight(.bold))
                .foregroundStyle(s.state == "in" ? liveRed : .white)
                .lineLimit(1)
        }
    }
}

private struct LockScreenView: View {
    let a: GameActivityAttributes
    let s: GameActivityAttributes.ContentState
    let stale: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                team(a.awayAbbr, a.awayName, a.awayColor, s.awayScore, s.possession == "away", leading: true)
                VStack(spacing: 3) {
                    StatusText(s: s)
                    Text(a.leagueLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(minWidth: 70)
                team(a.homeAbbr, a.homeName, a.homeColor, s.homeScore, s.possession == "home", leading: false)
            }
            HStack(spacing: 6) {
                if !s.situation.isEmpty && s.state == "in" {
                    Text(s.situation).font(.caption.weight(.semibold)).lineLimit(1)
                } else if stale || s.state != "post" {
                    Text("Updated \(s.updated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(stale ? 0.8 : 0.5))
                }
                Spacer()
                if !a.network.isEmpty {
                    Text(a.network)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                }
                Label("Watch", systemImage: "play.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(cyan)
            }
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(
            LinearGradient(colors: [Color.team(a.awayColor).opacity(0.55), night.opacity(0.2),
                                    Color.team(a.homeColor).opacity(0.55)],
                           startPoint: .leading, endPoint: .trailing)
        )
    }

    private func team(_ abbr: String, _ name: String, _ color: UInt32?, _ score: String,
                      _ hasBall: Bool, leading: Bool) -> some View {
        HStack(spacing: 8) {
            if !leading { scoreText(score) }
            VStack(spacing: 3) {
                TeamMark(league: a.leagueKey, abbr: abbr, color: color, size: 38)
                HStack(spacing: 3) {
                    if hasBall { Image(systemName: "football.fill").font(.system(size: 8)).foregroundStyle(gold) }
                    Text(name).font(.caption2.weight(.semibold)).lineLimit(1)
                }
            }
            .frame(maxWidth: 90)
            if leading { scoreText(score) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func scoreText(_ score: String) -> some View {
        if s.state != "pre" {
            Text(score)
                .font(.system(size: 34, weight: .heavy).monospacedDigit())
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
        }
    }
}
