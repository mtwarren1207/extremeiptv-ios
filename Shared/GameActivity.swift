import ActivityKit
import Foundation
import SwiftUI
import UIKit

// Shared by the app and the Lock Screen / Dynamic Island widget.

/// One followed game on the Lock Screen and in the Dynamic Island
struct GameActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var awayScore: String
        var homeScore: String
        var state: String        // "pre", "in" or "post"
        var status: String       // "Q3 5:21", "Final", "7:30 PM"
        var situation: String    // "3rd & 7 at KC 42" (football), else empty
        var possession: String   // "away", "home" or ""
        var updated: Date
    }

    var leagueKey: String
    var gameID: String
    var leagueLabel: String
    var awayName: String
    var awayAbbr: String
    var awayColor: UInt32?
    var homeName: String
    var homeAbbr: String
    var homeColor: UInt32?
    var network: String

    /// Opening this address plays the game (the app reads it in onOpenURL)
    var watchURL: URL {
        URL(string: "extremeiptv://game?league=\(leagueKey)&id=\(gameID)")!
    }
}

/// Team logos saved by the app into the shared App Group folder, so the widget can show them.
/// If the App Group isn't available (some sideloading setups), there's no folder and the widget shows colored badges.
enum LogoStore {
    static let appGroup = "group.com.micah.extremeiptv"

    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("Logos", isDirectory: true)
    }

    static func file(_ league: String, _ abbr: String) -> URL? {
        let safe = abbr.filter { $0.isLetter || $0.isNumber }
        return folder?.appendingPathComponent("\(league)-\(safe).png")
    }

    static func image(_ league: String, _ abbr: String) -> UIImage? {
        guard let f = file(league, abbr) else { return nil }
        return UIImage(contentsOfFile: f.path)
    }
}

extension Color {
    /// A team color, darkened a little so white text stays readable
    static func team(_ hex: UInt32?, fallback: Color = Color(red: 0.09, green: 0.13, blue: 0.2)) -> Color {
        guard let hex else { return fallback }
        return Color(.sRGB,
                     red: Double((hex >> 16) & 0xFF) / 255,
                     green: Double((hex >> 8) & 0xFF) / 255,
                     blue: Double(hex & 0xFF) / 255)
    }
}
