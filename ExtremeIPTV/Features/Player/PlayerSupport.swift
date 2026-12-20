import AVKit
import SwiftUI
import UIKit

/// The whole app turns with the phone. The player's rotate button can lock it sideways.
@MainActor
enum Orientation {
    private static var forcedLandscape = false

    /// Called when the player opens and closes. Leaving the player undoes the rotate button's lock
    /// (and turns back upright if that lock is what had turned the screen).
    static func allowLandscape(_ allow: Bool) {
        let wasForced = forcedLandscape
        forcedLandscape = false
        AppDelegate.orientationLock = .allButUpsideDown
        guard let scene = windowScene else { return }
        refresh(scene)
        if !allow && wasForced {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
        }
    }

    /// The rotate button: lock to landscape, or back to turning freely
    static func toggleLandscape() {
        guard let scene = windowScene else { return }
        forcedLandscape.toggle()
        AppDelegate.orientationLock = forcedLandscape ? .landscape : .allButUpsideDown
        refresh(scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: forcedLandscape ? .landscapeRight : .portrait)) { _ in }
    }

    private static var windowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private static func refresh(_ scene: UIWindowScene) {
        for w in scene.windows {
            var vc = w.rootViewController
            while let v = vc {
                v.setNeedsUpdateOfSupportedInterfaceOrientations()
                vc = v.presentedViewController
            }
        }
    }
}

/// Holds the engine's video view and always stretches it to its own full size.
/// (Copying the size once is not enough: when the player first appears the size is still 0 × 0.)
final class VideoHostView: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        for v in subviews { v.frame = bounds }
    }
}

/// Shows an engine's video view inside SwiftUI
struct VideoSurface: UIViewRepresentable {
    let view: UIView?
    /// Changes when the engine changes, so the new view is put in
    let id: UUID

    func makeUIView(context: Context) -> VideoHostView {
        let c = VideoHostView()
        c.backgroundColor = .black
        return c
    }

    func updateUIView(_ c: VideoHostView, context: Context) {
        guard let view else {
            c.subviews.forEach { $0.removeFromSuperview() }
            return
        }
        if view.superview !== c {
            c.subviews.forEach { $0.removeFromSuperview() }
            view.autoresizingMask = []
            c.addSubview(view)
        }
        c.setNeedsLayout()
    }
}

/// The system AirPlay button
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Color.xAccent)
        v.prioritizesVideoDevices = true
        return v
    }

    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

/// 1:05:09 / 4:07
func formatTime(_ seconds: Double) -> String {
    let t = Int(max(0, seconds.isFinite ? seconds : 0))
    let h = t / 3600, m = (t % 3600) / 60, s = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
