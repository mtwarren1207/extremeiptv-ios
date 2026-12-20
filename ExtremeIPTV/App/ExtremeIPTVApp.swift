import AVFoundation
import SwiftUI
import UIKit

@main
struct ExtremeIPTVApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @State private var log = ErrorLog.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(log)
                .tint(.xAccent)
                .preferredColorScheme(.dark)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Which ways the screen may turn. Browsing stays upright; the player allows landscape.
    static var orientationLock: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        CrashCatcher.install()
        MainActor.assumeIsolated { CrashCatcher.collectPrevious() }
        Task.detached(priority: .background) { ImageLoader.shared.trim() }
        // Video app: sound plays with the silent switch on, and keeps going in the background
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
        return true
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
}
