import SwiftUI

/// No saved login: show the sign-in screen. Otherwise go straight in (auto-login).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(ErrorLog.self) private var log

    var body: some View {
        Group {
            if model.active == nil {
                LoginView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .id(model.active?.id)   // switching login starts every tab fresh
                    .transition(.opacity)
            }
        }
        .animation(.default, value: model.active?.id)
        .background(Color.xBackground.ignoresSafeArea())
        .alert("The app closed unexpectedly last time",
               isPresented: Binding(get: { log.crashToShow != nil },
                                    set: { if !$0 { log.crashToShow = nil } })) {
            Button("OK") { log.crashToShow = nil }
        } message: {
            Text(String((log.crashToShow ?? "").prefix(300)) + "\n\nThe full details are in Settings → Last error.")
        }
    }
}
