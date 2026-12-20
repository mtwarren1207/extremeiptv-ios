import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ErrorLog.self) private var log
    @Environment(\.dismiss) private var dismiss

    @State private var addingLogin = false
    @State private var confirmSignOut: Account?
    @State private var info: UserInfo?
    @State private var infoError: String?

    var body: some View {
        NavigationStack {
            List {
                loginsSection
                thisLoginSection
                errorSection
                Section("About") {
                    LabeledContent("Version", value: appVersion)
                }
            }
            .xScreenBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $addingLogin) {
                LoginView(isAdding: true)
            }
            .confirmationDialog("Sign out of \(confirmSignOut?.name ?? "this login")?",
                                isPresented: Binding(get: { confirmSignOut != nil },
                                                     set: { if !$0 { confirmSignOut = nil } }),
                                titleVisibility: .visible,
                                presenting: confirmSignOut) { acc in
                Button("Sign out", role: .destructive) { model.signOut(acc) }
            } message: { _ in
                Text("This removes the login and everything saved for it on this iPhone.")
            }
            .task(id: model.active?.id) { await loadInfo() }
        }
    }

    // MARK: Sections

    private var loginsSection: some View {
        Section {
            ForEach(model.accounts) { acc in
                Button {
                    model.switchTo(acc.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(acc.name).foregroundStyle(.primary)
                            Text("\(acc.username) · \(acc.serverLabel)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if acc.id == model.active?.id {
                            Image(systemName: "checkmark").foregroundStyle(Color.xAccent).bold()
                        }
                    }
                    .contentShape(Rectangle())
                }
                .swipeActions {
                    Button("Sign out", role: .destructive) { confirmSignOut = acc }
                }
            }
            Button {
                addingLogin = true
            } label: {
                Label("Add another login", systemImage: "plus")
            }
        } header: {
            Text("Logins")
        } footer: {
            if model.accounts.count > 1 {
                Text("Tap a login to switch to it. Swipe left to sign out.")
            }
        }
    }

    private var thisLoginSection: some View {
        Section("This login") {
            if let info {
                LabeledContent("Status", value: (info.status ?? "Unknown").capitalized)
                LabeledContent("Expires", value: info.expiry?.formatted(date: .long, time: .omitted) ?? "Never")
                if let max = info.maxConnections {
                    LabeledContent("Connections", value: "\(info.activeConnections ?? "0") in use of \(max)")
                }
            } else if let infoError {
                Text(infoError).foregroundStyle(Color.xError)
            } else {
                HStack { ProgressView(); Text("Checking…").foregroundStyle(.secondary) }
            }
            if let acc = model.active {
                Button("Sign out of this login", role: .destructive) { confirmSignOut = acc }
            }
        }
    }

    private var errorSection: some View {
        Section {
            if let text = log.lastError {
                Text(text)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .lineLimit(30)
                Button("Copy") { UIPasteboard.general.string = text }
                Button("Clear", role: .destructive) { log.clear() }
            } else {
                Text("Nothing has gone wrong yet.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Last error / crash")
        }
    }

    // MARK: Helpers

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    private func loadInfo() async {
        info = nil
        infoError = nil
        guard let acc = model.active else { return }
        do {
            info = try await XtreamClient(acc).login()
        } catch is CancellationError {
        } catch {
            infoError = friendlyMessage(error)
        }
    }
}
