import SwiftUI
import AetherEngineKit

/// Plays a direct source through AetherEngine, full screen and in landscape. Resume saving, source fallback and
/// next-episode autoplay follow the TV player (`Trove/Features/Player/PlayerView.swift`); only the controls differ.
///
/// The source and track lists are drawn inside this view rather than presented: a presentation would make the video
/// view disappear, which stops the engine.
struct PlayerScreen: View {
    let route: PlaybackRoute
    let store: AddonStore

    @Environment(TasteModel.self) private var taste
    @Environment(ResumeStore.self) private var resume
    @Environment(LibrarySync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var engine: AetherEngine?
    @State private var errorMessage: String?
    @State private var remainingCandidates: [StreamItem] = []
    @State private var activeStream: StreamItem?

    // Episode playback state: starts as the routed episode, advances on auto-play.
    @State private var episodeId = ""
    @State private var title: String?
    @State private var candidates: [StreamItem] = []
    @State private var subtitles: [Subtitle] = []
    @State private var countdown: Int?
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
    private static let lead: Double = 40
    private static let countdownSeconds = 8

    private var currentEpisodeId: String { episodeId.isEmpty ? route.episodeId : episodeId }
    private var nextEpisode: EpisodeRef? {
        guard let i = route.episodes.firstIndex(where: { $0.id == currentEpisodeId }),
              i + 1 < route.episodes.count else { return nil }
        return route.episodes[i + 1]
    }
    private var current: StreamItem { activeStream ?? route.stream }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if case .direct(let url) = current.kind, let engine {
                PlayerStage(engine: engine, title: route.seriesName.isEmpty ? (title ?? route.title) : route.seriesName,
                            subtitle: episodeSubtitle, candidates: candidates, currentId: current.id,
                            lastUsed: LastSource.get(route.metaId),
                            suppressControls: countdown != nil,
                            onClose: { dismiss() },
                            onPickSource: switchSource,
                            onNext: (nextEpisode != nil && !advancing) ? { Task { await advance() } } : nil,
                            onPlaybackFailed: tryNextCandidate,
                            onProgress: handleProgress,
                            onEnded: episodeEnded,
                            onFinalProgress: recordWatchProgress)
                    .task(id: url) { await load(engine: engine, url: url) }
            } else {
                VStack(spacing: 16) {
                    if errorMessage == nil { TroveLoader(size: 64) }
                    GlassCircleButton(systemName: "xmark", label: "Close player", size: 44) { dismiss() }
                }
                .task { if case .direct = current.kind { makeEngine() } else { errorMessage = "This source can't be played here." } }
            }

            if let countdown, let next = nextEpisode {
                UpNextCard(label: next.label, title: next.title, thumbnail: next.thumbnail,
                           secondsLeft: countdown, total: max(countdownTotal, 1),
                           onPlay: { Task { await advance() } }, onCancel: cancelUpNext)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.opacity.combined(with: .offset(y: 16)))
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .padding(.bottom, 24).padding(.horizontal, 24)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            candidates = route.candidates
            subtitles = route.subtitles
            remainingCandidates = route.candidates.filter { $0.id != route.stream.id }
            OrientationLock.set(.landscape)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            countdownTask?.cancel(); endWatchdog?.cancel(); prefetchTask?.cancel()
            OrientationLock.set(.portrait)
            UIApplication.shared.isIdleTimerDisabled = false
        }
        // A phone can be locked or swiped away mid-film: keep the place while the app still runs.
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            saveResume(time: lastProgress.time, duration: lastProgress.duration)
            sync.flush()
            if phase == .background { engine?.pause() }
        }
        .titleAccent(route.artwork.flatMap(URL.init(string:)))
    }

    private var episodeSubtitle: String? {
        guard let ref = route.episodes.first(where: { $0.id == currentEpisodeId }) else { return nil }
        return "\(ref.label) · \(ref.title)"
    }

    private func makeEngine() {
        do {
            let e = try AetherEngine()
            e.videoGravity = .resizeAspect   // always the whole picture: never zoomed or cropped
            engine = e
        } catch {
            errorMessage = "Couldn't start the player: \(error.localizedDescription)"
        }
    }

    private func load(engine: AetherEngine, url: URL) async {
        do {
            var options = LoadOptions()
            if let proxyHeaders = current.behaviorHints?.proxyHeaders?.request {
                options.httpHeaders = proxyHeaders
            }
            // Same startup savings as on the TV: Trove draws subtitles itself and shows no scrub thumbnails.
            options.skipsContainerAttachments = true
            options.generatesBackgroundScrubPreviews = false
            options.progressiveSegmentDelivery = true
            // Resume / source-switch position goes straight into the load (no seek-after-start race).
            let startAt = pendingSeek ?? (resumedEpisodes.contains(currentEpisodeId) ? nil : resume.position(for: currentEpisodeId))
            _ = try await engine.load(url: url, startPosition: startAt, options: options)
            engine.play()
            awaitingNewClock = false
            errorMessage = nil
            if let pos = startAt {
                resumedEpisodes.insert(currentEpisodeId)
                pendingSeek = nil
                lastSaved = pos
                Log.player.info("start at \(Int(pos), privacy: .public)s for \(currentEpisodeId, privacy: .public)")
                // A placeholder clip ("no playable video") is shorter than any real resume point: show it from the top.
                if engine.duration > 0, engine.duration < 300 { _ = try? await engine.seek(to: 0) }
            }
            canSave = true

            for subtitle in subtitles {
                guard let subtitleURL = URL(string: subtitle.url) else { continue }
                _ = engine.addExternalSubtitleTrack(ExternalSubtitleTrack(url: subtitleURL, name: subtitle.lang, language: subtitle.lang))
            }
            // Tracks populate shortly after load: poll for a few seconds instead of one fixed wait.
            for _ in 0..<12 {
                if SubtitlePreference.applyDefault(to: engine) { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
        } catch {
            guard !Task.isCancelled else { return }
            canSave = true
            errorMessage = "Playback failed: \(error.localizedDescription)"
            tryNextCandidate()
        }
    }

    private func switchSource(_ picked: StreamItem) {
        errorMessage = nil
        if lastProgress.time > 5 { pendingSeek = lastProgress.time }   // keep your place across a source switch
        LastSource.save(metaId: route.metaId, stream: picked)
        activeStream = picked
    }

    private func tryNextCandidate() {
        while let next = remainingCandidates.first {
            remainingCandidates.removeFirst()
            guard case .direct = next.kind else { continue }
            errorMessage = "That source didn't play. Trying \(SourceText.clean(next.displayName))…"
            activeStream = next   // .task(id: url) loads it
            return
        }
        errorMessage = "None of the sources for this title would play."
    }

    // MARK: Next episode

    private func handleProgress(time: Double, duration: Double) {
        lastProgress = (time, duration)
        if !awaitingNewClock && duration > 0 && abs(time - lastSaved) >= 10 { saveResume(time: time, duration: duration) }
        // The engine can still report the previous file for a tick after a swap.
        if awaitingNewClock {
            if time < 60 { awaitingNewClock = false } else { return }
        }
        guard nextEpisode != nil, !upNextDismissed, !advancing, duration > 0 else { return }
        // Only in the final stretch of a real episode: never near the start, never for short clips.
        guard duration >= 300, time >= duration * 0.6 else { return }
        let remaining = duration - time
        guard remaining <= Self.lead else { return }

        // The card rides out the credits and its number is the real time left, so it can never cut the episode short.
        if countdown == nil {
            countdownTotal = max(1, Int(remaining.rounded()))
            withAnimation(Theme.easing) { countdown = countdownTotal }
            prefetchNext()
        } else {
            countdown = max(0, Int(remaining.rounded()))
        }
        // Some files never report `.ended`: if the clock runs out and nothing arrives, go anyway.
        if remaining <= 1, endWatchdog == nil {
            endWatchdog = Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, countdown != nil, !advancing, !upNextDismissed else { return }
                // A separate task: advance() cancels this one, and that must not reach the source lookup.
                Task { @MainActor in await advance() }
            }
        }
    }

    private func episodeEnded() {
        guard nextEpisode != nil, !upNextDismissed, !advancing else { return }
        if countdown != nil {
            Task { @MainActor in await advance() }
        } else {
            startGraceCountdown()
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
            Task { @MainActor in await advance() }
        }
    }

    /// The same release group as the one playing (`bingeGroup`), else the same resolution, else anything playable.
    private func pickNext(from results: [StreamItem]) -> StreamItem? {
        var playable = results.filter { if case .direct = $0.kind { true } else { false } }
        // Older iPhones have no hardware AV1 decode: avoid it when anything else exists.
        let nonAV1 = playable.filter { !$0.displayName.uppercased().contains("AV1") }
        if !nonAV1.isEmpty { playable = nonAV1 }
        let group = current.behaviorHints?.bingeGroup
        let sameGroup = group.map { g in playable.filter { $0.behaviorHints?.bingeGroup == g } } ?? []
        let sameRes = playable.filter { $0.quality.resolution == current.quality.resolution }
        let pool = !sameGroup.isEmpty ? sameGroup : (sameRes.isEmpty ? playable : sameRes)
        return pool.max(by: { $0.quality.score < $1.quality.score })
    }

    /// Looks up the next episode's sources while the card is on screen.
    private func prefetchNext() {
        guard let next = nextEpisode, prefetched?.id != next.id, prefetchTask == nil else { return }
        prefetchTask = Task { @MainActor in
            async let streams = StreamFetcher.fetch(store: store, type: route.type, videoId: next.id)
            async let subs = SubtitleFetcher.fetch(store: store, type: route.type, videoId: next.id)
            let (s, sub) = await (streams, subs)
            guard !Task.isCancelled else { return }
            prefetched = (next.id, s, sub)
            guard let pick = pickNext(from: s), case .direct(let url) = pick.kind else { return }
            await AetherEngine.prewarm(url: url, httpHeaders: pick.behaviorHints?.proxyHeaders?.request ?? [:])
        }
    }

    private func cancelUpNext() {
        countdownTask?.cancel(); countdownTask = nil
        endWatchdog?.cancel(); endWatchdog = nil
        prefetchTask?.cancel(); prefetchTask = nil
        upNextDismissed = true
        withAnimation(Theme.easing) { countdown = nil }
    }

    /// Finds sources for the next episode and swaps it in on the same engine.
    private func advance() async {
        guard let next = nextEpisode, !advancing else { return }
        advancing = true
        countdownTask?.cancel(); countdownTask = nil
        endWatchdog?.cancel(); endWatchdog = nil
        withAnimation(Theme.easing) { countdown = nil }
        recordWatchProgress(currentTime: lastProgress.time, duration: lastProgress.duration)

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

    // MARK: Progress

    private func saveResume(time: Double, duration: Double) {
        // Skip placeholder clips and trailers: only real episodes and films resume.
        guard canSave, time >= 5, !route.metaId.isEmpty, duration >= 300 else { return }
        lastSaved = time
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
}
