import Foundation

/// One saved IPTV login. The whole list is stored in the iPhone's Keychain (never in the repo).
struct Account: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var server: String
    var username: String
    var password: String

    /// The server address without "http://", for showing in lists
    var serverLabel: String {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["http://", "https://"] where s.lowercased().hasPrefix(p) { s = String(s.dropFirst(p.count)) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

/// Saves and loads the list of logins in the Keychain.
enum AccountStore {
    private static let key = "accounts"

    static func load() -> [Account] {
        guard let data = Keychain.data(for: key),
              let list = try? JSONDecoder().decode([Account].self, from: data) else { return [] }
        return list
    }

    static func save(_ accounts: [Account]) {
        Keychain.set(try? JSONEncoder().encode(accounts), for: key)
    }
}
