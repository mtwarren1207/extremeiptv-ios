import Foundation

/// After a stream fails 5 times: a few quick checks that say which link in the chain is broken
/// (same idea as the Android app)
enum Diagnose {
    static func run(streamURL: URL?, server: String) async -> String {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        /// Status code of an address, reading only the start of the answer
        func status(_ url: URL) async throws -> Int {
            var req = URLRequest(url: url)
            req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
            let (bytes, response) = try await session.bytes(for: req)
            bytes.task.cancel()
            return (response as? HTTPURLResponse)?.statusCode ?? 0
        }

        // 1. Is the internet working at all?
        let probe = URL(string: "https://captive.apple.com/hotspot-detect.html")!
        let online = (try? await status(probe)).map { (200...399).contains($0) } ?? false
        if !online {
            return "This iPhone can't reach the internet right now. Check Wi-Fi or cellular data."
        }
        // 2. Does the provider's server answer?
        if let base = URL(string: XtreamClient.baseURL(server)) {
            do {
                _ = try await status(base)
            } catch {
                return "The internet works, but your provider's server is not answering. It is probably down or blocking this connection."
            }
        }
        // 3. Does this particular stream open?
        guard let streamURL else { return "" }
        do {
            let code = try await status(streamURL)
            if (200...299).contains(code) {
                return "The provider's server answered and this stream opened fine just now. It was most likely a short outage on the provider's side or a weak signal. Try again."
            }
            return XtreamError.httpMeaning(code)
        } catch {
            return "The provider's server is up, but this stream would not open. The channel may be offline."
        }
    }
}
