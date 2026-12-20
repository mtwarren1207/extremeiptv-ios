import Foundation

// MARK: - Login answer

struct UserInfo: Decodable {
    let username: String?
    let auth: String?
    let status: String?
    let expDate: String?
    let maxConnections: String?
    let activeConnections: String?

    enum CodingKeys: String, CodingKey {
        case username, auth, status
        case expDate = "exp_date"
        case maxConnections = "max_connections"
        case activeConnections = "active_cons"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = c.loose(.username)
        auth = c.loose(.auth)
        status = c.loose(.status)
        expDate = c.loose(.expDate)
        maxConnections = c.loose(.maxConnections)
        activeConnections = c.loose(.activeConnections)
    }

    /// When the subscription ends (nil = never, or unknown)
    var expiry: Date? {
        guard let s = expDate, let t = TimeInterval(s), t > 0 else { return nil }
        return Date(timeIntervalSince1970: t)
    }
}

private struct LoginResponse: Decodable {
    let userInfo: UserInfo?
    enum CodingKeys: String, CodingKey { case userInfo = "user_info" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userInfo = try? c.decodeIfPresent(UserInfo.self, forKey: .userInfo)
    }
}

// MARK: - Errors in plain English

enum XtreamError: LocalizedError {
    case badServer
    case loginRejected
    case notXtream
    case http(Int)

    var isLoginRejected: Bool {
        if case .loginRejected = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .badServer:
            return "That server address doesn't look right. It should look like http://example.com:8080"
        case .loginRejected:
            return "Login failed. Check your details."
        case .notXtream:
            return "The server answered, but not like an Xtream Codes IPTV server. Check the server address (and port)."
        case .http(let code):
            return XtreamError.httpMeaning(code)
        }
    }

    static func httpMeaning(_ code: Int) -> String {
        switch code {
        case 401, 403:
            return "The provider refused the request (HTTP \(code)). Your login may be expired, or too many devices may be using it at once."
        case 404:
            return "The provider says this does not exist (HTTP 404). It may have been removed."
        case 500...599:
            return "The provider's server had an error (HTTP \(code))."
        default:
            return "The provider answered with HTTP \(code)."
        }
    }
}

/// Turns any error into a short message a person can act on.
func friendlyMessage(_ error: Error) -> String {
    if let x = error as? XtreamError { return x.errorDescription ?? "Something went wrong." }
    if let u = error as? URLError {
        switch u.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "This iPhone isn't connected to the internet right now."
        case .cannotFindHost, .dnsLookupFailed:
            return "Could not find that server. Check the server address."
        case .cannotConnectToHost:
            return "Could not connect to the provider's server. It may be down, or the port may be wrong."
        case .timedOut:
            return "The provider's server took too long to answer."
        case .badURL, .unsupportedURL:
            return XtreamError.badServer.errorDescription!
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return "The server's secure (https) connection failed. Try the address with http:// instead."
        case .cancelled:
            return "Cancelled."
        default:
            return "Could not connect: \(u.localizedDescription)"
        }
    }
    if error is DecodingError { return XtreamError.notXtream.errorDescription! }
    if let l = error as? LocalizedError, let d = l.errorDescription { return d }
    return "Something went wrong: \(error.localizedDescription)"
}

// MARK: - Client

/// Talks to the provider's player_api.php (the Xtream Codes API), the same calls the Android app makes.
struct XtreamClient {
    let server: String
    let username: String
    let password: String

    init(server: String, username: String, password: String) {
        self.server = server
        self.username = username
        self.password = password
    }

    init(_ account: Account) {
        self.init(server: account.server, username: account.username, password: account.password)
    }

    /// "example.com:8080" -> "http://example.com:8080/"
    static func baseURL(_ server: String) -> String {
        var b = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.lowercased().hasPrefix("http") { b = "http://" + b }
        if !b.hasSuffix("/") { b += "/" }
        return b
    }

    var base: String { XtreamClient.baseURL(server) }

    /// One shared connection setup for every API call
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 120
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData   // lists are cached by the app itself
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    /// player_api.php?username=..&password=..&<params>
    func apiURL(_ params: [(String, String)] = []) throws -> URL {
        guard var comps = URLComponents(string: base + "player_api.php"), comps.host?.isEmpty == false else {
            throw XtreamError.badServer
        }
        comps.queryItems = [URLQueryItem(name: "username", value: username),
                            URLQueryItem(name: "password", value: password)]
            + params.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents leaves "+" alone, but servers read it as a space; passwords can contain "+"
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else { throw XtreamError.badServer }
        return url
    }

    /// Downloads one API answer as raw bytes, checking the HTTP status
    func data(_ params: [(String, String)] = []) async throws -> Data {
        let (data, response) = try await XtreamClient.session.data(from: try apiURL(params))
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if params.isEmpty && (http.statusCode == 401 || http.statusCode == 403) { throw XtreamError.loginRejected }
            throw XtreamError.http(http.statusCode)
        }
        return data
    }

    func get<T: Decodable>(_ type: T.Type, _ params: [(String, String)] = []) async throws -> T {
        let raw = try await data(params)
        do {
            return try JSONDecoder().decode(T.self, from: raw)
        } catch {
            throw XtreamError.notXtream
        }
    }

    /// All categories of a section, sorted by name
    func categories(_ kind: MediaKind) async throws -> [Category] {
        try await get(LossyList<Category>.self, [("action", kind.categoriesAction)]).items
            .filter { !$0.id.isEmpty }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Everything in one category. Each item is filed under the category it was asked for
    /// (some servers send a different or empty category_id on the item itself).
    func items(_ kind: MediaKind, category: String) async throws -> [Item] {
        try await get(LossyList<Item>.self, [("action", kind.itemsAction), ("category_id", category)]).items
            .filter { !$0.id.isEmpty }
            .map { var i = $0; i.categoryID = category; return i }
    }

    /// Address of a stream: live/user/pass/id.ext, movie/user/pass/id.ext or series/user/pass/episodeId.ext
    func streamURL(kind: MediaKind, id: String, ext: String) -> URL? {
        let folder: String
        switch kind {
        case .live: folder = "live"
        case .movies: folder = "movie"
        case .series: folder = "series"
        }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        guard let u = username.addingPercentEncoding(withAllowedCharacters: allowed),
              let p = password.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: base + "\(folder)/\(u)/\(p)/\(id).\(ext)")
    }

    /// Checks the login. Returns the account details, or throws `loginRejected`.
    func login() async throws -> UserInfo {
        let raw = try await data()
        let r: LoginResponse
        do {
            r = try JSONDecoder().decode(LoginResponse.self, from: raw)
        } catch {
            // Many servers answer a wrong password with an empty body or "[]"
            let text = String(decoding: raw.prefix(200), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || text == "[]" || text == "{}" { throw XtreamError.loginRejected }
            throw XtreamError.notXtream
        }
        guard let info = r.userInfo, info.auth == "1" else { throw XtreamError.loginRejected }
        return info
    }
}
