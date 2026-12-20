import SwiftUI

// "Nightfall" colors from the Android app (Screens.kt / Sports.kt): deep navy, electric cyan, violet.
extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    static let xBackground = Color(hex: 0x070B14)   // app background
    static let xSurface = Color(hex: 0x111827)      // cards, sheets
    static let xPanel = Color(hex: 0x0C1220)        // side panels, guide
    static let xRaised = Color(hex: 0x172033)       // artwork placeholder, pressed cards
    static let xLine = Color(hex: 0x1F2A3D)         // dividers
    static let xAccent = Color(hex: 0x22D3EE)       // electric cyan
    static let xFill = Color(hex: 0x0E7490)         // cyan as a fill behind white text
    static let xAccentSoft = Color(hex: 0x15303F)
    static let xViolet = Color(hex: 0xA78BFA)       // "ON NOW" / "COMING UP" labels
    static let xDim = Color(hex: 0x7C8AA3)          // hints
    static let xDimText = Color(hex: 0xB8C4D9)      // secondary text in descriptions
    static let xError = Color(hex: 0xFF6B6B)
    static let xGold = Color(hex: 0xFFC857)         // favorite star
    static let xWatched = Color(hex: 0x3B82F6)      // watched check
    static let xLive = Color(hex: 0xE53935)         // LIVE badge
    static let xWarning = Color(hex: 0xFFB300)      // "no signal"
}

extension View {
    /// Lists and forms on the app's navy background instead of the system gray
    func xScreenBackground() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.xBackground.ignoresSafeArea())
    }
}
