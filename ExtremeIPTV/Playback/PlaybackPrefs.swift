import Foundation

/// Playback memory for one login: resume spots, watched titles, which stream type works for each
/// live channel, failure counts, and the "add to Favorites?" counters (same as the Android app).
struct PlaybackPrefs {
    let accountID: String

    private var d: UserDefaults { .standard }
    private var progressKey: String { "\(accountID)_progress" }
    private var watchedKey: String { "\(accountID)_watched" }
    private var declinedKey: String { "\(accountID)_favno" }

    // MARK: Resume spots ("movies:123" / "series:456" -> seconds)

    func resume(_ key: String) -> Double {
        (d.dictionary(forKey: progressKey) as? [String: Double])?[key] ?? 0
    }

    /// 0 or less forgets the spot (finished, or started over)
    func setResume(_ key: String, _ seconds: Double) {
        var m = (d.dictionary(forKey: progressKey) as? [String: Double]) ?? [:]
        if seconds <= 0 {
            guard m.removeValue(forKey: key) != nil else { return }
        } else {
            m[key] = seconds
        }
        d.set(m, forKey: progressKey)
    }

    // MARK: Watched (all the way, or into the end credits)

    var watched: Set<String> {
        Set(d.stringArray(forKey: watchedKey) ?? [])
    }

    func markWatched(_ key: String) {
        var w = watched
        if w.insert(key).inserted { d.set(Array(w), forKey: watchedKey) }
    }

    // MARK: Live channels

    /// The stream type ("m3u8" or "ts") that last worked for a channel
    func streamExt(_ id: String) -> String? { d.string(forKey: "\(accountID)_ext_\(id)") }
    func setStreamExt(_ id: String, _ ext: String) {
        if streamExt(id) != ext { d.set(ext, forKey: "\(accountID)_ext_\(id)") }
    }

    /// Failed attempts in a row (3 or more shows "NO SIGNAL")
    func failCount(_ id: String) -> Int { d.integer(forKey: "\(accountID)_fail_\(id)") }
    func setFailCount(_ id: String, _ n: Int) {
        if failCount(id) != n { d.set(n, forKey: "\(accountID)_fail_\(id)") }
    }

    func watchCount(_ id: String) -> Int { d.integer(forKey: "\(accountID)_watch_\(id)") }
    func setWatchCount(_ id: String, _ n: Int) { d.set(n, forKey: "\(accountID)_watch_\(id)") }

    /// Channels you said "no" to adding to Favorites (never asked again)
    var favDeclined: Set<String> { Set(d.stringArray(forKey: declinedKey) ?? []) }
    func declineFavorite(_ id: String) {
        var s = favDeclined
        s.insert(id)
        d.set(Array(s), forKey: declinedKey)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
