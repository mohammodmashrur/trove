import Foundation
import Observation

/// Two-way sync of the add-on list with the Stremio account. Pull: add-ons added, removed or reordered on another
/// device follow here. Push: add-ons installed, removed or reordered on this Apple TV are written back. The account's
/// own entries are sent back untouched (official flags and all), and entries Trove can't run (local-only add-ons) are
/// kept, so the account's collection is never trimmed by this app.
@MainActor
@Observable
final class AddonSync {
    private(set) var lastSynced: Date?
    private(set) var lastError: String?

    private weak var store: AddonStore?
    private weak var account: AccountStore?
    private var remoteRaw: [String: Data] = [:]      // transportUrl -> descriptor exactly as the account holds it
    private var remoteOrder: [String] = []
    private var applying = false
    private var pulled = false                        // never push before we have seen the account's list this session
    private var pushTask: Task<Void, Never>?
    private static let knownKey = "Trove.addons.accountURLs.v1"

    private var known: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.knownKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.knownKey) }
    }

    func attach(store: AddonStore, account: AccountStore) {
        self.store = store
        self.account = account
        store.onChange = { [weak self] in self?.localChanged() }
    }

    /// Pulls the account's collection and applies it here.
    func pull() async {
        guard Features.accountAddonSync, let store, let key = account?.authKey, account?.isSignedIn == true else { return }
        do {
            let raw = try await StremioAPI.addonCollectionRaw(authKey: key)
            var addons: [Addon] = []
            var map: [String: Data] = [:]
            var order: [String] = []
            for data in raw {
                guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let url = obj["transportUrl"] as? String, let u = URL(string: url),
                      let manifestObj = obj["manifest"], let mdata = try? JSONSerialization.data(withJSONObject: manifestObj),
                      let manifest = try? JSONDecoder().decode(AddonManifest.self, from: mdata) else { continue }
                map[url] = data; order.append(url)
                addons.append(Addon(transportUrl: u, manifest: manifest))
            }
            remoteRaw = map; remoteOrder = order
            applying = true
            store.applyAccount(addons, previouslySynced: known)
            applying = false
            known = Set(order)
            pulled = true
            lastSynced = Date(); lastError = nil
            Log.sync.info("add-ons pulled: \(addons.count, privacy: .public) from account, \(store.addons.count, privacy: .public) installed")
            // Nothing is written back on a pull: the account only changes when you change your add-ons on this device.
        } catch {
            lastError = "Couldn't fetch your add-ons from Stremio."
            Log.sync.error("add-on pull failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func localChanged() {
        guard Features.accountAddonSync, !applying, pulled, account?.isSignedIn == true else { return }
        schedulePush(after: 3)
    }

    private func schedulePush(after seconds: Double) {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    /// The collection this device would write, and whether it differs from what the account holds.
    private func desired() -> [Data] {
        guard let store else { return [] }
        var out: [Data] = []
        var used = Set<String>()
        for a in store.addons {
            let url = a.transportUrl.absoluteString
            used.insert(url)
            if let raw = remoteRaw[url] { out.append(raw); continue }
            // New on this device: a fresh descriptor (the manifest as we hold it).
            if let m = try? JSONEncoder().encode(a.manifest), let mobj = try? JSONSerialization.jsonObject(with: m),
               let d = try? JSONSerialization.data(withJSONObject: ["transportUrl": url, "transportName": "", "manifest": mobj, "flags": [String: Any]()] as [String: Any]) {
                out.append(d)
            }
        }
        // Entries on the account that this app can't hold (e.g. local-only add-ons) stay; entries removed here go.
        let known = self.known
        for url in remoteOrder where !used.contains(url) {
            let removedHere = known.contains(url) && !(URL(string: url).map { ["127.0.0.1", "localhost", "::1"].contains($0.host?.lowercased() ?? "") } ?? false)
            if !removedHere, let raw = remoteRaw[url] { out.append(raw) }
        }
        return out
    }

    private func needsPush() -> Bool {
        let want = desired().compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }.compactMap { $0["transportUrl"] as? String }
        return want != remoteOrder
    }

    private func push() async {
        guard Features.writesToStremioAccount, Features.accountAddonSync, pulled, let store, let key = account?.authKey, account?.isSignedIn == true else { return }
        // Never write an empty collection from here: a failed load must not be able to wipe the account.
        guard !store.addons.isEmpty else { return }
        let body = desired()
        guard needsPush() else { return }
        do {
            try await StremioAPI.setAddonCollection(authKey: key, addons: body)
            var map: [String: Data] = [:]; var order: [String] = []
            for d in body {
                if let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let u = o["transportUrl"] as? String { map[u] = d; order.append(u) }
            }
            remoteRaw = map; remoteOrder = order
            known = Set(order)
            lastSynced = Date(); lastError = nil
            Log.sync.info("add-ons pushed: \(order.count, privacy: .public)")
        } catch {
            lastError = "Couldn't send your add-on changes to Stremio. They'll retry."
            Log.sync.error("add-on push failed: \(error.localizedDescription, privacy: .public)")
            schedulePush(after: 60)
        }
    }
}
