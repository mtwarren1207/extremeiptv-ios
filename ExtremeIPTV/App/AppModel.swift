import Foundation
import Observation

/// The app's shared state: the saved logins, which one is in use, and its three section libraries.
@MainActor
@Observable
final class AppModel {
    private(set) var accounts: [Account]
    private(set) var activeID: String?
    /// Live TV, Movies and Series for the login in use
    private(set) var libraries: [MediaKind: SectionLibrary] = [:]
    /// The one player of the app
    let player = PlayerController()
    /// The Sports tab (scores, My Teams, score alerts)
    let sports = SportsModel()
    /// A game opened from its Live Activity that none of your channels carry (shows its channel list)
    var noChannelGame: SportGame?
    /// A problem opening a game from its Live Activity
    var linkMessage: String?

    private static let activeKey = "activeAccount"

    init() {
        accounts = AccountStore.load()
        activeID = UserDefaults.standard.string(forKey: AppModel.activeKey)
        rebuildLibraries()
        player.library = { [weak self] kind in self?.libraries[kind] }
        player.setAccount(active)
        sports.liveLibrary = { [weak self] in self?.libraries[.live] }
        sports.playingChannel = { [weak self] in
            guard let item = self?.player.item, item.kind == .live else { return nil }
            return item.id
        }
        sports.isDead = { [weak self] id in self?.player.isDead(id) ?? false }
        sports.startScoreWatch()
    }

    func library(_ kind: MediaKind) -> SectionLibrary? { libraries[kind] }

    private func rebuildLibraries() {
        guard let acc = active else { libraries = [:]; return }
        var out: [MediaKind: SectionLibrary] = [:]
        for k in MediaKind.allCases { out[k] = SectionLibrary(kind: k, account: acc) }
        libraries = out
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
        SectionPrefs.removeAll(accountID: account.id)
        ListCache.removeAll(accountID: account.id)
        if activeID == account.id || accounts.isEmpty || libraries.values.first?.account.id == account.id {
            setActive(accounts.first?.id)
        }
    }

    private func setActive(_ id: String?) {
        activeID = id
        UserDefaults.standard.set(id, forKey: AppModel.activeKey)
        rebuildLibraries()
        player.setAccount(active)
    }
}

enum LoginFormError: LocalizedError {
    case missing
    var errorDescription: String? { "Fill in the server, username and password." }
}
