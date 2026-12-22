import SwiftUI
import Observation

/// Home's data: the feed saved by the last launch is shown at once, and a fresh one is built behind it.
/// The screen is never reshuffled under your finger; the fresh feed shows next launch or on pull to refresh.
@MainActor
@Observable
final class HomeFeed {
    private(set) var featured: [BandEntry] = []
    private(set) var rows: [BrowseRow] = []
    private(set) var failed = false
    private var running: Task<Void, Never>?
    private var queued: (inputs: Inputs, show: Bool)?
    private let scope = ProfileScope.current
    /// Read once per launch, so a second build in the same session keeps the banner in the same order.
    private let shownBefore = Set(ShownHistory.ids)

    var isEmpty: Bool { featured.isEmpty && rows.isEmpty }

    struct Inputs {
        let store: AddonStore
        let taste: TasteModel
        let library: LibraryStore
        let resume: ResumeStore
        let sync: LibrarySync
    }

    func load(_ inputs: Inputs) async {
        if isEmpty, let cached = HomeFeedCache.load(maxAge: 12 * 3600) {
            apply(cached)
            await build(inputs, show: false)
        } else {
            await build(inputs, show: true)
        }
    }

    func refresh(_ inputs: Inputs) async { await build(inputs, show: true) }

    private func apply(_ feed: HomeFeedCache.Restored) {
        featured = Array(feed.entries.prefix(6))
        rows = feed.rows.filter { !$0.entries.isEmpty }
        ShownHistory.record(featured.map(\.item.id))
    }

    /// Builds run in their own task. SwiftUI cancels the screen's `.task` when the add-on list changes, and a
    /// cancelled build keeps only the catalogues that had already answered. A request that arrives mid-build
    /// is queued and runs next, with its newer add-ons.
    private func build(_ inputs: Inputs, show: Bool) async {
        queued = (inputs, show || queued?.show == true)
        if let running { return await running.value }
        let task = Task {
            while let next = queued {
                queued = nil
                await buildOnce(next.inputs, show: next.show)
            }
            running = nil
        }
        running = task
        await task.value
    }

    private func buildOnce(_ inputs: Inputs, show: Bool) async {
        failed = false
        let client = AddonClient()
        // Installed add-ons plus the built-in public catalogues, so the feed is never one source alone.
        let builtIn = await BuiltInCatalogs.addons(client: client)
        let installed = Set(inputs.store.addons.map(\.manifest.id))
        let pool = inputs.store.addons + builtIn.filter { !installed.contains($0.manifest.id) }
        let signals = await TasteSignals.collect(taste: inputs.taste, library: inputs.library, resume: inputs.resume, sync: inputs.sync)
        let planned = await HomePlanner.build(pool: pool, signals: signals, shown: shownBefore, client: client)
        guard !planned.entries.isEmpty else {
            failed = isEmpty
            return
        }
        HomeFeedCache.save(HomeFeedCache.snapshot(entries: planned.entries, pool: planned.pool, rows: planned.rows), scope: scope)
        if show { apply(planned) }
    }
}
