import Foundation
import Observation

/// The app's shared state: the saved logins and which one is in use.
/// (Lists, favorites and playback are added to the app in the next steps.)
@MainActor
@Observable
final class AppModel {
    private(set) var accounts: [Account]
    private(set) var activeID: String?

    private static let activeKey = "activeAccount"

    init() {
        accounts = AccountStore.load()
        activeID = UserDefaults.standard.string(forKey: AppModel.activeKey)
    }

    /// The login in use. Having one means the app opens straight to the channels (auto-login).
    var active: Account? {
        accounts.first { $0.id == activeID } ?? accounts.first
    }

    /// Checks the details with the server, then saves them (replacing a login with the same server and username)
    func addLogin(name: String, server: String, username: String, password: String) async throws {
        let server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.isEmpty, !username.isEmpty, !password.isEmpty else {
            throw LoginFormError.missing
        }

        _ = try await XtreamClient(server: server, username: username, password: password).login()

        var list = accounts
        let existing = list.firstIndex {
            $0.server.caseInsensitiveCompare(server) == .orderedSame && $0.username == username
        }
        let label = name.isEmpty ? (existing.map { list[$0].name } ?? username) : name
        let acc = Account(id: existing.map { list[$0].id } ?? "a\(Int(Date().timeIntervalSince1970 * 1000))",
                          name: label, server: server, username: username, password: password)
        if let i = existing { list[i] = acc } else { list.append(acc) }
        accounts = list
        AccountStore.save(list)
        setActive(acc.id)
    }

    func switchTo(_ id: String) {
        guard id != active?.id, accounts.contains(where: { $0.id == id }) else { return }
        setActive(id)
    }

    /// Removes a login and everything saved for it, then selects the next one
    func signOut(_ account: Account) {
        accounts.removeAll { $0.id == account.id }
        AccountStore.save(accounts)
        if activeID == account.id || accounts.isEmpty { setActive(accounts.first?.id) }
    }

    private func setActive(_ id: String?) {
        activeID = id
        UserDefaults.standard.set(id, forKey: AppModel.activeKey)
    }
}

enum LoginFormError: LocalizedError {
    case missing
    var errorDescription: String? { "Fill in the server, username and password." }
}
