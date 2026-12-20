import AVFoundation
import Observation
import UIKit

/// Something to play: a live channel, a movie, or an episode
struct PlayItem: Identifiable, Equatable {
    let kind: MediaKind
    let id: String               // stream id, or episode id
    let title: String
    var subtitle: String? = nil  // category, or series name
    var art: URL? = nil
    var ext: String? = nil       // container extension for movies / episodes
    /// For an episode: the series it belongs to (that's what goes in Recently watched)
    var parentID: String? = nil
    /// The description shown in the player's info sheet (episodes and movies)
    var plot: String? = nil

    var progressKey: String { "\(kind.rawValue):\(id)" }
}

struct ResumeAsk: Identifiable {
    let id = UUID()
    let item: PlayItem
    let queue: [PlayItem]
    let seconds: Double
}

/// The one player of the app: picks the engine, retries, remembers where you were,
/// and holds everything the player screens show.
@MainActor
@Observable
final class PlayerController {
    enum Presentation { case none, mini, full }

    // MARK: What's playing

    private(set) var item: PlayItem?
    /// Live: the channel list it was opened from (for next / previous channel). Series: the episodes.
    private(set) var queue: [PlayItem] = []
    var presentation: Presentation = .none
    private(set) var engineKind: EngineKind = .apple
    /// Changes whenever the engine (and so the video view) is replaced
    private(set) var engineID = UUID()
    @ObservationIgnored private var engine: PlaybackEngine?

    var videoView: UIView? { engine?.view }

    // MARK: Shown on screen

    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var errorTitle: String?
    private(set) var errorDetail: String?
    private(set) var retryNote: String?
    private(set) var audioTracks: [TrackOption] = []
    private(set) var subtitleTracks: [TrackOption] = []
    private(set) var canPiP = false
    private(set) var fill = false
    /// Goes up when failure counts or watched marks change, so lists redraw
    private(set) var changeTick = 0

    // MARK: Questions

    var resumeAsk: ResumeAsk?
    var favAsk: PlayItem?
    private(set) var nextUp: PlayItem?
    private(set) var nextUpSeconds = 0
    /// Live TV: the program on now, from the guide (checked every minute)
    private(set) var nowShowing: String?
    @ObservationIgnored private var guideCheckedAt = Date.distantPast

    /// Looks up a section library (set by AppModel) for favorites and recently watched
    @ObservationIgnored var library: ((MediaKind) -> SectionLibrary?)?

    @ObservationIgnored private var account: Account?
    @ObservationIgnored private var prefs: PlaybackPrefs?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var wantsPlay = false
    @ObservationIgnored private var currentExt = "m3u8"
    @ObservationIgnored private var triedAlternative = false
    @ObservationIgnored private var restarts = 0
    @ObservationIgnored private var lastCause = ""
    @ObservationIgnored private var lastPos: Double = -1
    @ObservationIgnored private var lastMoveAt = Date()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var nextTask: Task<Void, Never>?
    @ObservationIgnored private var lastWatchAt: [String: Date] = [:]

    // Same settings as the Android app
    private let maxRestarts = 5
    private let retryDelay: Double = 3
    private let freezeSeconds: Double = 60
    private let liveStartTimeout: Double = 8
    private let minResume: Double = 15
    private let finishedMargin: Double = 90

    init() {
        NowPlaying.attach(self)
    }

    /// Called when the login in use changes
    func setAccount(_ acc: Account?) {
        guard acc != account else { return }
        close()
        account = acc
        prefs = acc.map { PlaybackPrefs(accountID: $0.id) }
        lastWatchAt = [:]
    }

    // MARK: Opening

    /// Movies and episodes ask "Resume or start over?" if you were partway through
    func open(_ item: PlayItem, queue: [PlayItem] = []) {
        if item.kind != .live, let pos = prefs?.resume(item.progressKey), pos >= minResume {
            resumeAsk = ResumeAsk(item: item, queue: queue, seconds: pos)
            return
        }
        play(item, queue: queue)
    }

    /// "Start over" from a description page: forget the resume spot and play from the start
    func startOver(_ item: PlayItem, queue: [PlayItem] = []) {
        prefs?.setResume(item.progressKey, 0)
        changeTick += 1
        play(item, queue: queue)
    }

    /// "Resume" from a description page (backs up 5 seconds, like the dialog)
    func resume(_ item: PlayItem, queue: [PlayItem] = []) {
        let pos = prefs?.resume(item.progressKey) ?? 0
        play(item, queue: queue, startAt: pos >= minResume ? max(0, pos - 5) : 0)
    }

    func answerResume(_ ask: ResumeAsk, resume: Bool) {
        resumeAsk = nil
        if !resume { prefs?.setResume(ask.item.progressKey, 0) }
        play(ask.item, queue: ask.queue, startAt: resume ? max(0, ask.seconds - 5) : 0)
    }

    func play(_ item: PlayItem, queue: [PlayItem] = [], startAt: Double = 0) {
        saveProgress()   // remember where you were in whatever was playing before
        cancelNextUp()
        retryTask?.cancel()
        timeoutTask?.cancel()
        self.item = item
        self.queue = queue
        errorTitle = nil
        errorDetail = nil
        retryNote = nil
        triedAlternative = false
        restarts = 0
        lastCause = ""
        currentTime = startAt
        duration = 0
        audioTracks = []
        subtitleTracks = []
        presentation = .full

        let ext: String
        if item.kind == .live {
            ext = prefs?.streamExt(item.id) ?? "m3u8"
        } else {
            ext = item.ext?.lowercased().nilIfEmpty ?? "mp4"
        }
        start(ext: ext, at: startAt)

        nowShowing = nil
        guideCheckedAt = .distantPast
        if item.kind == .live {
            checkGuide()
            noteWatch(item)
        } else {
            library?(item.kind)?.addRecent(item.parentID ?? item.id)
        }
        NowPlaying.update(self)
    }

    // MARK: Engines

    private func start(ext: String, at seconds: Double, engine forced: EngineKind? = nil) {
        guard let item, let account else { return }
        let kind = forced ?? EngineKind.forExtension(ext)
        currentExt = ext
        hasStarted = false
        isBuffering = true
        timeoutTask?.cancel()

        guard let url = XtreamClient(account).streamURL(kind: item.kind, id: item.id, ext: ext) else {
            errorTitle = "This stream's address could not be built."
            return
        }
        if engine == nil || engineKind != kind {
            engine?.stop()
            let e = makeEngine(kind)
            e.setFill(fill)
            engine = e
            engineKind = kind
            engineID = UUID()
        }
        wantsPlay = true
        activateAudioSession()
        engine?.start(url: url, at: seconds)
        lastPos = -1
        lastMoveAt = Date()

        // A live channel still not playing after 8 s gets one try with the other stream type
        // (some channels never show an error, they just sit loading on the wrong type)
        if item.kind == .live && !triedAlternative {
            let id = item.id
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(self?.liveStartTimeout ?? 8))
                guard let self, !Task.isCancelled, self.item?.id == id, !self.hasStarted,
                      !self.triedAlternative, self.errorTitle == nil else { return }
                self.triedAlternative = true
                self.lastCause = "The stream took too long to start."
                self.start(ext: self.otherLiveExt, at: 0)
            }
        }
        startTicker()
    }

    private var otherLiveExt: String { currentExt == "ts" ? "m3u8" : "ts" }

    private func makeEngine(_ kind: EngineKind) -> PlaybackEngine {
        let e: PlaybackEngine = kind == .apple ? AppleEngine() : VLCEngine()
        e.onReady = { [weak self, weak e] in
            guard let self, let e, self.engine === e else { return }
            self.engineReady()
        }
        e.onFailed = { [weak self, weak e] failure in
            guard let self, let e, self.engine === e else { return }
            self.engineFailed(failure)
        }
        e.onEnded = { [weak self, weak e] in
            guard let self, let e, self.engine === e else { return }
            self.engineEnded()
        }
        if let apple = e as? AppleEngine {
            apple.onRestoreFromPiP = { [weak self] in self?.presentation = .full }
        }
        return e
    }

    private func engineReady() {
        guard let item else { return }
        hasStarted = true
        isBuffering = false
        timeoutTask?.cancel()
        // A live channel that plays: remember which stream type worked, and clear its failure count
        if item.kind == .live, let prefs {
            prefs.setStreamExt(item.id, currentExt)
            if prefs.failCount(item.id) != 0 {
                prefs.setFailCount(item.id, 0)
                changeTick += 1
            }
        }
        reloadTracks()
        // Some streams only list their tracks after a few seconds
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.reloadTracks()
        }
        NowPlaying.update(self)
    }

    private func engineFailed(_ f: EngineFailure) {
        guard let item, errorTitle == nil else { return }
        lastCause = f.httpStatus.map(XtreamError.httpMeaning) ?? f.message
        // Live: try the other stream type once before counting retries
        if item.kind == .live && !triedAlternative {
            triedAlternative = true
            start(ext: otherLiveExt, at: 0)
            return
        }
        // Movies / episodes: if Apple's player can't play it, VLC gets one try
        if item.kind != .live && engineKind == .apple && !triedAlternative {
            triedAlternative = true
            start(ext: currentExt, at: currentTime, engine: .vlc)
            return
        }
        retryOrFail()
    }

    private func engineEnded() {
        guard let item else { return }
        if item.kind == .live {
            lastCause = "The stream stopped sending data."
            retryOrFail()
            return
        }
        saveProgress(ended: true)
        wantsPlay = false
        isPlaying = false
        startNextUp()
    }

    /// Reload the stream, or give up after 5 tries and find out why
    private func retryOrFail() {
        guard let item else { return }
        guard restarts < maxRestarts else {
            fail()
            return
        }
        restarts += 1
        retryNote = "Reconnecting… (attempt \(restarts) of \(maxRestarts))"
        let resumeAt = item.kind == .live ? 0 : currentTime
        let id = item.id, ext = currentExt, kind = engineKind
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.retryDelay ?? 3))
            guard let self, !Task.isCancelled, self.item?.id == id, self.errorTitle == nil else { return }
            self.start(ext: ext, at: resumeAt, engine: kind)
        }
    }

    private func fail() {
        guard let item, let account else { return }
        if item.kind == .live, let prefs {
            prefs.setFailCount(item.id, prefs.failCount(item.id) + 1)
            changeTick += 1
        }
        engine?.stop()
        wantsPlay = false
        isPlaying = false
        isBuffering = false
        retryNote = nil
        errorTitle = "This could not be played after \(maxRestarts) tries."
        errorDetail = "Checking what went wrong…"
        let cause = lastCause
        let id = item.id
        let url = XtreamClient(account).streamURL(kind: item.kind, id: item.id, ext: currentExt)
        let server = account.server
        ErrorLog.shared.record("Playback of \(item.title): \(cause.isEmpty ? "failed" : cause)")
        Task { [weak self] in
            let why = await Diagnose.run(streamURL: url, server: server)
            guard let self, self.item?.id == id, self.errorTitle != nil else { return }
            self.errorDetail = cause.isEmpty ? why : "\(why)\n\nPlayer said: \(cause)"
        }
    }

    // MARK: Controls

    func togglePlay() {
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        wantsPlay = false
        engine?.pause()
        isPlaying = false
        saveProgress()
        NowPlaying.update(self)
    }

    func resume() {
        guard item != nil else { return }
        if errorTitle != nil || engine == nil {
            retry()
            return
        }
        wantsPlay = true
        activateAudioSession()
        engine?.play()
        NowPlaying.update(self)
    }

    func seek(to seconds: Double) {
        guard duration > 0 else { return }
        let t = min(max(0, seconds), max(0, duration - 1))
        engine?.seek(to: t)
        currentTime = t
        NowPlaying.update(self)
    }

    func skip(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    /// Next / previous channel in the list it was opened from (skips channels that keep failing)
    func zap(_ delta: Int) {
        guard let item, item.kind == .live else { return }
        let list = queue.filter { $0.id == item.id || !isDead($0.id) }
        guard list.count > 1, let i = list.firstIndex(where: { $0.id == item.id }) else { return }
        play(list[(i + delta + list.count) % list.count], queue: queue)
    }

    var canZap: Bool { item?.kind == .live && queue.count > 1 }

    /// Start again from where it was (the Retry button)
    func retry() {
        guard let item else { return }
        play(item, queue: queue, startAt: item.kind == .live ? 0 : currentTime)
    }

    func minimize() {
        if item != nil { presentation = .mini }
    }

    func close() {
        saveProgress()
        cancelNextUp()
        retryTask?.cancel()
        timeoutTask?.cancel()
        ticker?.cancel()
        ticker = nil
        engine?.stop()
        engine = nil
        engineID = UUID()
        item = nil
        queue = []
        presentation = .none
        isPlaying = false
        isBuffering = false
        errorTitle = nil
        errorDetail = nil
        retryNote = nil
        wantsPlay = false
        UIApplication.shared.isIdleTimerDisabled = false
        NowPlaying.clear()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setFill(_ on: Bool) {
        fill = on
        engine?.setFill(on)
    }

    func startPictureInPicture() { engine?.startPictureInPicture() }

    func reloadTracks() {
        guard let engine else { return }
        Task { [weak self] in
            let t = await engine.tracks()
            guard let self, self.engine === engine else { return }
            self.audioTracks = t.audio
            self.subtitleTracks = t.subtitles
        }
    }

    func selectAudio(_ t: TrackOption) {
        engine?.selectAudio(t.id)
        reloadTracks()
    }

    func selectSubtitle(_ t: TrackOption) {
        engine?.selectSubtitle(t.id)
        reloadTracks()
    }

    private func activateAudioSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
        try? s.setActive(true)
    }

    // MARK: Twice a second: update the screen, watch for a frozen picture, save the spot

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self else { return }
                self.tick()
            }
        }
    }

    private func tick() {
        guard let engine, let item else { return }
        let t = engine.currentTime, d = engine.duration, p = engine.isPlaying
        let b = errorTitle == nil && wantsPlay && engine.isBuffering
        if t != currentTime { currentTime = t }
        if d != duration { duration = d }
        if p != isPlaying { isPlaying = p; NowPlaying.update(self) }
        if b != isBuffering { isBuffering = b }
        let pip = engine.canPictureInPicture
        if pip != canPiP { canPiP = pip }
        UIApplication.shared.isIdleTimerDisabled = p && presentation == .full

        tickCount += 1
        if tickCount % 4 == 0 { watchdog(item) }                          // every 2 s
        if tickCount % 10 == 0 { saveProgress(); NowPlaying.update(self) } // every 5 s
        if item.kind == .live, Date().timeIntervalSince(guideCheckedAt) > 60 { checkGuide() }
    }

    /// Looks up what's on the live channel right now (the guide is cached for 5 minutes)
    private func checkGuide() {
        guard let item, item.kind == .live, let account else { return }
        guideCheckedAt = Date()
        let id = item.id
        Task { [weak self] in
            let list = (try? await Details.guide(account, streamID: id)) ?? []
            let now = Date()
            let title = list.first { $0.start <= now && now < $0.end }?.title.nilIfEmpty
            guard let self, self.item?.id == id else { return }
            if self.nowShowing != title { self.nowShowing = title }
        }
    }

    /// Live channels: if the picture hasn't moved for 60 s, reload it. Any movement resets the retry count.
    private func watchdog(_ item: PlayItem) {
        guard wantsPlay, errorTitle == nil else {
            lastPos = -1
            return
        }
        let now = Date()
        let pos = currentTime
        let moving = isPlaying && pos != lastPos
        if lastPos < 0 || moving {
            lastMoveAt = now
            if moving && hasStarted {
                restarts = 0
                retryNote = nil
            }
        }
        lastPos = pos
        guard item.kind == .live, now.timeIntervalSince(lastMoveAt) > freezeSeconds else { return }
        lastCause = isBuffering
            ? "The stream kept buffering for a minute without getting enough data."
            : "The picture froze even though the stream looked connected."
        retryOrFail()
        lastMoveAt = now
        lastPos = -1
    }

    // MARK: Resume spots and watched marks

    /// Remembers how far you are in the movie / episode (forgets it once finished)
    func saveProgress(ended: Bool = false) {
        guard let item, item.kind != .live, errorTitle == nil, let prefs else { return }
        if let engine, hasStarted {
            currentTime = engine.currentTime
            duration = engine.duration
        }
        let dur = duration
        guard dur > 0 else { return }
        let pos = ended ? dur : currentTime
        // Watched = it finished, or you got into the end credits (roughly the last 10%, at most 8 minutes)
        let remaining = dur - pos
        let creditsLine = max(finishedMargin, min(dur / 10, 480))
        let inCredits = remaining <= creditsLine && pos >= dur / 2
        if ended || inCredits {
            if !prefs.watched.contains(item.progressKey) {
                prefs.markWatched(item.progressKey)
                changeTick += 1
            }
        }
        if ended || inCredits || pos >= dur - finishedMargin {
            prefs.setResume(item.progressKey, 0)
        } else if pos >= minResume {
            prefs.setResume(item.progressKey, pos)
        }
    }

    func isWatched(_ kind: MediaKind, _ id: String) -> Bool {
        _ = changeTick
        return prefs?.watched.contains("\(kind.rawValue):\(id)") ?? false
    }

    func resumeSeconds(_ kind: MediaKind, _ id: String) -> Double {
        _ = changeTick
        return prefs?.resume("\(kind.rawValue):\(id)") ?? 0
    }

    /// A live channel that failed 3 times in a row
    func isDead(_ id: String) -> Bool {
        _ = changeTick
        return (prefs?.failCount(id) ?? 0) >= 3
    }

    // MARK: Next episode

    private func startNextUp() {
        guard let item, item.kind == .series, presentation == .full,
              let i = queue.firstIndex(where: { $0.id == item.id }), i + 1 < queue.count else { return }
        nextUp = queue[i + 1]
        nextTask = Task { [weak self] in
            for s in stride(from: 10, through: 1, by: -1) {
                self?.nextUpSeconds = s
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            guard let self, let next = self.nextUp else { return }
            self.nextUp = nil
            self.play(next, queue: self.queue)
        }
    }

    func playNextNow() {
        guard let next = nextUp else { return }
        cancelNextUp()
        play(next, queue: queue)
    }

    func cancelNextUp() {
        nextTask?.cancel()
        nextTask = nil
        nextUp = nil
    }

    // MARK: "Add to Favorites?" after a channel is watched 3 times

    private func noteWatch(_ item: PlayItem) {
        guard let prefs else { return }
        let now = Date()
        if let last = lastWatchAt[item.id], now.timeIntervalSince(last) < 120 { return }   // flipping past doesn't count
        lastWatchAt[item.id] = now
        let n = prefs.watchCount(item.id) + 1
        prefs.setWatchCount(item.id, n)
        guard n >= 3, favAsk == nil, let lib = library?(.live),
              !lib.isFavorite(id: item.id), !lib.hidden.contains(item.id),
              !prefs.favDeclined.contains(item.id) else { return }
        favAsk = item
    }

    func answerFavAsk(_ yes: Bool) {
        guard let a = favAsk else { return }
        favAsk = nil
        if yes {
            library?(.live)?.addFavorite(id: a.id)
        } else {
            prefs?.declineFavorite(a.id)   // never asked about this channel again
        }
    }
}
