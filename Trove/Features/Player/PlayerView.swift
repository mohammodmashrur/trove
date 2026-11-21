import SwiftUI
import AetherEngineKit

/// Plays direct `url` streams through AetherEngine, which demuxes MKV/HEVC/Atmos via FFmpeg on top of AVPlayer.
/// Other source kinds are not playable here and surface a clear message instead of failing silently.
struct PlayerView: View {
    let route: PlaybackRoute
    var store: AddonStore?

    @Environment(TasteModel.self) private var taste
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @State private var engine: AetherEngine?
    @State private var errorMessage: String?
    @State private var remainingCandidates: [StreamItem] = []
    @State private var activeStream: StreamItem?
    @State private var showSources = false

    // Episode playback state: starts as the routed episode, advances on auto-play.
    @State private var episodeId = ""
    @State private var title: String?
    @State private var candidates: [StreamItem] = []
    @State private var subtitles: [Subtitle] = []
    @State private var countdown: Int?
    /// What the countdown bar fills over: the credits run when the card rides out the end of the episode,
    /// or the short grace beat when the file ended before the card had been shown.
    @State private var countdownTotal = 0
    @State private var countdownTask: Task<Void, Never>?
    @State private var endWatchdog: Task<Void, Never>?
    /// The next episode's sources, fetched while the card is on screen so the swap at the end is instant.
    @State private var prefetched: (id: String, streams: [StreamItem], subtitles: [Subtitle])?
    @State private var prefetchTask: Task<Void, Never>?
    @State private var upNextDismissed = false
    @State private var advancing = false
    @State private var lastSaved: Double = -100
    @State private var canSave = false   // off until the resume decision is made, so startup ticks never clobber it
    @State private var resumedEpisodes: Set<String> = []
    @State private var pendingSeek: Double?   // set on a mid-episode source switch
    @State private var awaitingNewClock = false   // ignore the old episode's time/duration after a swap
    @State private var lastProgress: (time: Double, duration: Double) = (0, 0)

    /// Show "Up next" this many seconds before the end (credits usually start around here).
    private var lead: Double {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["TROVE_DEBUG_NEXT_LEAD"], let d = Double(v) { return d }
        #endif
        return 40
    }
    private static var countdownSeconds: Int {
        #if DEBUG
        if let v = ProcessInfo.processInfo.environment["TROVE_DEBUG_COUNTDOWN"], let n = Int(v) { return n }
        #endif
        return 8
    }

    private var currentEpisodeId: String { episodeId.isEmpty ? route.episodeId : episodeId }
    private var nextEpisode: EpisodeRef? {
        guard let i = route.episodes.firstIndex(where: { $0.id == currentEpisodeId }),
              i + 1 < route.episodes.count else { return nil }
        return route.episodes[i + 1]
    }

    private var current: StreamItem { activeStream ?? route.stream }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
                .task { if let a = route.artwork.flatMap(URL.init(string:)) { AppAccent.shared.set(await TintExtractor.shared.tint(for: a).accent) } }

            switch current.kind {
            case .direct(let url):
                if let engine {
                    PlaybackSurface(engine: engine, title: title ?? route.title, onPlaybackFailed: tryNextCandidate, onFinalProgress: recordWatchProgress, onShowSources: { showSources = true }, onProgress: handleProgress, onEnded: episodeEnded, suppressOverlay: countdown != nil,
                                    onNext: (nextEpisode != nil && !advancing) ? { Task { await advance() } } : nil)
                        .task(id: url) { await load(engine: engine, url: url) }
                } else {
                    ProgressView().task { await makeEngine() }
                }
            case .torrent:
                unsupported("This source type isn't supported", "Pick another source for this title.")
            case .youtube(let id):
                unsupported("YouTube streams aren't supported yet", "Pick another source for this title. (\(id))")
            case .nzb:
                unsupported("Usenet streams aren't supported", "Pick another source for this title.")
            case .external(let url):
                unsupported("This source opens outside Trove", "Pick another source, or open this link on another device:\n\(url.absoluteString)")
            case .unsupported:
                unsupported("Format not recognised", "Pick another source for this title.")
            }

            if let countdown, let next = nextEpisode {
                // Bottom-right, resting on the TV-safe margin (the transport controls are hidden meanwhile).
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        UpNextCard(label: next.label, title: next.title, thumbnail: next.thumbnail,
                                   secondsLeft: countdown, total: max(countdownTotal, 1),
                                   onPlay: { Task { await advance() } }, onCancel: cancelUpNext)
                    }
                }
                .padding(.trailing, 110).padding(.bottom, 90)
                .focusSection()
                // The card owns Menu while it is up: Back dismisses it rather than leaving the player.
                .onExitCommand(perform: cancelUpNext)
                .transition(.opacity.combined(with: .offset(y: 28)))
            }

            if let errorMessage {
                VStack {
                    Spacer()
                    HStack(spacing: 14) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.ember)
                        Text(errorMessage).font(Theme.Font.ui(25, .semibold)).foregroundStyle(Theme.bone)
                    }
                    .padding(.horizontal, 30).padding(.vertical, 18)
                    .background(Capsule().fill(Color(hex: 0x0D0D11, opacity: 0.92)))
                    .overlay(Capsule().stroke(Theme.hair, lineWidth: 1))
                    .padding(.bottom, 90)
                }
            }
        }
        .onAppear {
            candidates = route.candidates
            subtitles = route.subtitles
            remainingCandidates = route.candidates.filter { $0.id != route.stream.id }
        }
        .onDisappear { countdownTask?.cancel(); endWatchdog?.cancel(); prefetchTask?.cancel() }
        .fullScreenCover(isPresented: $showSources) {
            SourceSwitcherView(candidates: candidates, currentId: current.id, metaId: route.metaId, onPick: { picked in
                showSources = false
                errorMessage = nil
                if lastProgress.time > 5 { pendingSeek = lastProgress.time }   // keep your place across a source switch
                activeStream = picked
            }, onDismiss: { showSources = false })
                .presentationBackground(.clear)
        }
    }

    private func makeEngine() async {
        do {
            let e = try AetherEngine()
            e.videoGravity = .resizeAspect   // always the whole picture, letterboxed to the TV: never zoomed or cropped
            engine = e
        } catch {
            errorMessage = "Couldn't start the player engine: \(error.localizedDescription)"
        }
    }

    private func load(engine: AetherEngine, url: URL) async {
        do {
            var options = LoadOptions()
            if let proxyHeaders = current.behaviorHints?.proxyHeaders?.request {
                options.httpHeaders = proxyHeaders
            }
            // Matroska keeps the fonts for its ASS subtitles as attachments, tens of megabytes on anime
            // releases, and the demuxer reads all of them before the first packet. Trove draws subtitles
            // itself as plain text and never uses those fonts, so skipping them is pure startup time back.
            options.skipsContainerAttachments = true
            // Trove's scrub bar shows no thumbnails, so the engine need not build the still ladder for them.
            options.generatesBackgroundScrubPreviews = false
            // Start on a segment's first fragments rather than waiting for the whole segment: it takes a
            // download out of both startup and any seek past the buffer. On a fast source it changes nothing.
            options.progressiveSegmentDelivery = true
            // Resume / source-switch position goes straight into the load (no seek-after-start race).
            let startAt = pendingSeek ?? (resumedEpisodes.contains(currentEpisodeId) ? nil : resume.position(for: currentEpisodeId))
            _ = try await engine.load(url: url, startPosition: startAt, options: options)
            engine.play()
            // The new file's clock is live from here, so progress ticks are trustworthy again.
            // (Resuming an episode past the 60 s mark used to leave this set for the whole episode,
            // which silently stopped resume saves and the Up next card.)
            awaitingNewClock = false
            errorMessage = nil
            if let pos = startAt {
                resumedEpisodes.insert(currentEpisodeId)
                pendingSeek = nil
                lastSaved = pos
                Log.player.info("start at \(Int(pos), privacy: .public)s for \(currentEpisodeId, privacy: .public)")
                // A placeholder clip ("no playable video") is shorter than any real resume point: show it from the top.
                if engine.duration > 0, engine.duration < 300 { try? await engine.seek(to: 0) }
            }
            canSave = true

            for subtitle in subtitles {
                guard let subtitleURL = URL(string: subtitle.url) else { continue }
                _ = engine.addExternalSubtitleTrack(ExternalSubtitleTrack(
                    url: subtitleURL,
                    name: subtitle.lang,
                    language: subtitle.lang
                ))
            }
            // Subtitles on by default (unless the viewer turned them off). Tracks populate just after load.
            Log.subs.info("subtitle tracks after registration: \(engine.subtitleTracks.count, privacy: .public) for \(currentEpisodeId, privacy: .public)")
            // Tracks populate shortly after load: poll for a few seconds instead of one fixed wait.
            for _ in 0..<12 {
                if SubtitlePreference.applyDefault(to: engine) { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
            #if DEBUG
            if let v = ProcessInfo.processInfo.environment["TROVE_DEBUG_SEEK_TO"], let t = Double(v), resume.position(for: currentEpisodeId) == nil {
                for _ in 0..<40 where engine.duration <= 0 { try? await Task.sleep(for: .milliseconds(500)) }
                try? await engine.seek(to: t)
            }
            if let v = ProcessInfo.processInfo.environment["TROVE_DEBUG_SEEK_END"], let lead = Double(v) {
                for _ in 0..<40 where engine.duration <= 0 { try? await Task.sleep(for: .milliseconds(500)) }
                try? await Task.sleep(for: .seconds(6))   // let playback settle before a test seek
                let d = engine.duration
                if d > lead {
                    Log.player.info("debug seek to end-\(Int(lead), privacy: .public)")
                    try? await engine.seek(to: d - lead)
                }
            }
            #endif
        } catch {
            canSave = true
            errorMessage = "Playback failed: \(error.localizedDescription)"
            tryNextCandidate()
        }
    }

    private func tryNextCandidate() {
        guard let next = remainingCandidates.first else {
            if errorMessage == nil { errorMessage = "No other sources for this title worked either." }
            return
        }
        remainingCandidates.removeFirst()
        errorMessage = "That source didn't play. Trying \(SourceList.clean(next.displayName))…"
        // Re-entering via a new route keeps PlaybackSurface's .task(id:) honest.
        Task { @MainActor in
            guard let engine, case .direct(let url) = next.kind else { tryNextCandidate(); return }
            await load(engine: engine, url: url)
        }
    }

    // MARK: Next episode

    private func handleProgress(time: Double, duration: Double) {
        lastProgress = (time, duration)
        if !awaitingNewClock && duration > 0 && abs(time - lastSaved) >= 10 { saveResume(time: time, duration: duration) }
        // The engine can still report the previous file for a tick after a swap; `load` clears this once the
        // new file is open. The time test is only a safety net for a swap that never reaches `load`.
        if awaitingNewClock {
            if time < 60 { awaitingNewClock = false } else { return }
        }
        guard nextEpisode != nil, !upNextDismissed, !advancing, duration > 0 else { return }
        // Only in the final stretch of a real episode: never near the start, never for short clips.
        guard duration >= 300, time >= duration * 0.6 else { return }
        let remaining = duration - time
        guard remaining <= lead else { return }

        // The card rides out the credits and the number on it IS the real time left, so it can never
        // cut the episode short and it freezes by itself while paused. The swap happens at the end
        // (`episodeEnded`); "Play now" is there for anyone who wants to skip the credits.
        if countdown == nil {
            countdownTotal = max(1, Int(remaining.rounded()))
            withAnimation(Theme.easing) { countdown = countdownTotal }
            prefetchNext()
        } else {
            countdown = max(0, Int(remaining.rounded()))
        }
        // Some files never report `.ended` (a truncated tail, a duration that overshoots): if the clock
        // runs out and nothing arrives, go anyway rather than sitting on a frozen last frame.
        if remaining <= 1, endWatchdog == nil {
            endWatchdog = Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, countdown != nil, !advancing, !upNextDismissed else { return }
                // A separate task: advance() cancels this one, and that cancellation must not reach
                // the source lookup it starts (it would come back empty: "no sources").
                Task { @MainActor in await advance() }
            }
        }
    }

    /// Playback reached the end of the file.
    private func episodeEnded() {
        guard nextEpisode != nil, !upNextDismissed, !advancing else { return }
        if countdown != nil {
            Task { @MainActor in await advance() }     // the card has been up through the credits: go now
        } else {
            startGraceCountdown()                      // never shown (a seek to the end, a short file): a brief beat first
        }
    }

    /// No card was shown before the file ended: show one for a few seconds so the change is never abrupt.
    private func startGraceCountdown() {
        guard countdownTask == nil else { return }
        countdownTotal = Self.countdownSeconds
        prefetchNext()
        withAnimation(Theme.easing) { countdown = countdownTotal }
        countdownTask = Task { @MainActor in
            while let left = countdown, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                countdown = left - 1
            }
            guard !Task.isCancelled else { return }
            // Separate task: advance() cancels countdownTask, and that cancellation must not
            // reach the source lookup it starts (it would come back empty: "no sources").
            Task { @MainActor in await advance() }
        }
    }

    /// Which source to use for the following episode: the same release group as the one playing (add-ons tag
    /// these as `bingeGroup`), else the same resolution, else anything playable, best quality within that.
    private func pickNext(from results: [StreamItem]) -> StreamItem? {
        var playable = results.filter { if case .direct = $0.kind { true } else { false } }
        // AV1 has no hardware decode on Apple TV (the engine falls back to software): avoid it when anything else exists.
        let nonAV1 = playable.filter { !$0.displayName.uppercased().contains("AV1") }
        if !nonAV1.isEmpty { playable = nonAV1 }
        let group = current.behaviorHints?.bingeGroup
        let sameGroup = group.map { g in playable.filter { $0.behaviorHints?.bingeGroup == g } } ?? []
        let sameRes = playable.filter { $0.quality.resolution == current.quality.resolution }
        Log.player.info("next pick: group=\(group ?? "-", privacy: .public) sameGroup=\(sameGroup.count, privacy: .public) sameRes=\(sameRes.count, privacy: .public) playable=\(playable.count, privacy: .public)")
        let pool = !sameGroup.isEmpty ? sameGroup : (sameRes.isEmpty ? playable : sameRes)
        return pool.max(by: { $0.quality.score < $1.quality.score })
    }

    /// Looks up the next episode's sources while the card is on screen, so the swap costs nothing at the end.
    private func prefetchNext() {
        guard let next = nextEpisode, let store, prefetched?.id != next.id, prefetchTask == nil else { return }
        prefetchTask = Task { @MainActor in
            async let streams = StreamFetcher.fetch(store: store, type: route.type, videoId: next.id)
            async let subs = SubtitleFetcher.fetch(store: store, type: route.type, videoId: next.id)
            let (s, sub) = await (streams, subs)
            guard !Task.isCancelled else { return }
            prefetched = (next.id, s, sub)
            Log.player.info("prefetched \(s.count, privacy: .public) sources for \(next.id, privacy: .public)")
            // Pull the opening bytes of the file we are going to play into memory, so the swap at the end
            // of the credits opens where those bytes end instead of waiting on a first byte.
            guard let pick = pickNext(from: s), case .direct(let url) = pick.kind else { return }
            let headers = pick.behaviorHints?.proxyHeaders?.request ?? [:]
            await AetherEngine.prewarm(url: url, httpHeaders: headers)
        }
    }

    private func cancelUpNext() {
        countdownTask?.cancel(); countdownTask = nil
        endWatchdog?.cancel(); endWatchdog = nil
        prefetchTask?.cancel(); prefetchTask = nil
        upNextDismissed = true
        withAnimation(Theme.easing) { countdown = nil }
    }

    /// Finds sources for the next episode, picks one at the same resolution, and swaps it in on the same engine.
    private func advance() async {
        guard let next = nextEpisode, let store, !advancing else { return }
        advancing = true
        countdownTask?.cancel(); countdownTask = nil
        endWatchdog?.cancel(); endWatchdog = nil
        withAnimation(Theme.easing) { countdown = nil }
        recordWatchProgress(currentTime: lastProgress.time, duration: lastProgress.duration)

        // Usually already in hand: the card fetched these while the credits ran.
        let ready = prefetched?.id == next.id ? prefetched : nil
        let results: [StreamItem]
        if let ready { results = ready.streams } else { results = await StreamFetcher.fetch(store: store, type: route.type, videoId: next.id) }
        guard let pick = pickNext(from: results) else {
            advancing = false
            upNextDismissed = true   // don't re-arm and loop on an episode with no sources
            errorMessage = "No sources found for \(next.label)."
            return
        }
        prefetchTask?.cancel(); prefetchTask = nil
        episodeId = next.id
        title = next.playerTitle ?? next.title
        candidates = results
        remainingCandidates = results.filter { $0.id != pick.id }
        upNextDismissed = false
        errorMessage = nil
        if let ready { subtitles = ready.subtitles } else { subtitles = await SubtitleFetcher.fetch(store: store, type: route.type, videoId: next.id) }
        prefetched = nil
        awaitingNewClock = true
        canSave = false
        activeStream = pick           // .task(id: url) reloads the engine with the new file
        advancing = false
    }

    private func saveResume(time: Double, duration: Double) {
        // Skip placeholder clips ("no playable video") and trailers: only real episodes/films resume.
        guard canSave, time >= 5, !route.metaId.isEmpty, duration >= 300 else { return }
        lastSaved = time
        Log.player.info("resume save \(Int(time), privacy: .public)/\(Int(duration), privacy: .public) \(currentEpisodeId, privacy: .public)")
        let ep = route.episodes.first { $0.id == currentEpisodeId }
        resume.save(ResumeEntry(metaId: route.metaId, type: route.type, name: route.seriesName, artwork: route.artwork,
                                videoId: currentEpisodeId, label: ep?.label, time: time, duration: duration, updatedAt: Date(),
                                nextId: nextEpisode?.id, nextLabel: nextEpisode?.label))
    }

    private func recordWatchProgress(currentTime: Double, duration: Double) {
        saveResume(time: currentTime, duration: duration)
        sync.flush()   // send the final position to the account as the player closes
        guard !route.metaId.isEmpty, duration > 0 else { return }
        taste.recordWatch(metaId: route.metaId, genres: route.genres, completionFraction: currentTime / duration)
    }

    private func unsupported(_ title: String, _ message: String) -> some View {
        EmptyMessage(icon: "exclamationmark.triangle", title: title, message: message)
    }
}
