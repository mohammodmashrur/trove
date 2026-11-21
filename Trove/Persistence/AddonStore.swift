import Foundation
import Observation

/// Owns the installed addon list and persists it to disk, mirroring the role
/// of `addons[]` in Stremio's own ~/Library/Application Support/stremio-core/profile.json.
///
/// Sources an addon can come from: a signed-in Stremio account's synced
/// collection (AccountStore.syncAddons(), preferred -- see SetupView), a
/// manually pasted manifest URL, or Scripts/export-stremio-addons.swift's
/// output imported via a hosted URL. Local disk storage here is a cache:
/// tvOS can purge Application Support, so the account (when signed in)
/// stays the source of truth and re-syncs on next launch.
@MainActor
@Observable
final class AddonStore {
    private(set) var addons: [Addon] = []
    private(set) var isLoading = false
    private(set) var lastError: String?
    /// Fired after every change to the list (install, remove, reorder) so the account sync can follow.
    var onChange: (() -> Void)?

    private let client = AddonClient()
    private let fileURL: URL

    /// Stremio itself ships with Cinemeta pre-installed, so a fresh Trove
    /// install isn't a blank "No addons installed" screen. Only runs once
    /// (tracked separately from `addons.isEmpty`) so deliberately removing
    /// every addon later doesn't bring it back.
    private static let defaultAddonManifestURL = URL(string: "https://v3-cinemeta.strem.io/manifest.json")!
    private static let hasSeededKey = "AddonStore.hasSeededDefaults"

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("addons.json")
        load()

        #if DEBUG
        // Lets development/testing use a real addon list without typing
        // URLs on the Siri Remote and without those URLs ever passing
        // through a tool call: point TROVE_DEBUG_ADDONS_FILE at a local
        // JSON file (array of manifest URL strings) and the app reads it
        // directly. Never wired into Release builds.
        if let path = ProcessInfo.processInfo.environment["TROVE_DEBUG_ADDONS_FILE"],
           let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let urls = try? JSONDecoder().decode([String].self, from: data) {
            Task { await importTransportURLs(urls.compactMap(URL.init(string:))) }
        }
        #endif

        if !UserDefaults.standard.bool(forKey: Self.hasSeededKey) {
            // Set the flag only after a successful install -- an offline
            // first launch should retry on the next launch, not seed never.
            Task {
                if !addons.contains(where: { $0.transportUrl == Self.defaultAddonManifestURL }) { await addAddon(transportUrl: Self.defaultAddonManifestURL) }
                if addons.contains(where: { $0.transportUrl == Self.defaultAddonManifestURL }) {
                    UserDefaults.standard.set(true, forKey: Self.hasSeededKey)
                }
            }
        }
    }

    /// UserDefaults keeps just the manifest URLs: small, and tvOS guarantees it persists even if
    /// file storage is purged or unavailable. The file is a fast cache of full manifests.
    private static let urlsKey = "Trove.addons.urls.v1"

    /// The list of source addresses lives in the Keychain (some addresses embed private keys), not in UserDefaults.
    private static func savedURLs() -> [String] {
        if let json = Keychain.get("addonURLs"), let data = json.data(using: .utf8),
           let list = try? JSONDecoder().decode([String].self, from: data) { return list }
        // One-time move from the old location.
        let old = UserDefaults.standard.stringArray(forKey: urlsKey) ?? []
        if !old.isEmpty { saveURLs(old); UserDefaults.standard.removeObject(forKey: urlsKey) }
        return old
    }

    private static func saveURLs(_ urls: [String]) {
        guard let data = try? JSONEncoder().encode(urls), let json = String(data: data, encoding: .utf8) else { return }
        Keychain.set(json, for: "addonURLs")
        UserDefaults.standard.removeObject(forKey: urlsKey)
    }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Addon].self, from: data), !decoded.isEmpty {
            addons = decoded
            Self.saveURLs(decoded.map { $0.transportUrl.absoluteString })
            return
        }
        let urls = Self.savedURLs().compactMap(URL.init(string:))
        if !urls.isEmpty { Task { await importTransportURLs(urls) } }
    }

    func persist() {
        Self.saveURLs(addons.map { $0.transportUrl.absoluteString })
        guard let data = try? JSONEncoder().encode(addons) else { return }
        try? data.write(to: fileURL, options: .atomic)
        onChange?()
    }

    /// A transportUrl pointing at 127.0.0.1/localhost -- Stremio's "Local
    /// Files" addon being the common case -- can never be reached from a
    /// separate Apple TV; importing it would just be a silent dead entry.
    private func isReachableFromThisDevice(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return !["127.0.0.1", "localhost", "::1"].contains(host)
    }

    /// Fetches manifest.json from a transport URL and adds it if not already installed.
    func addAddon(transportUrl: URL) async {
        guard isReachableFromThisDevice(transportUrl) else {
            lastError = "That addon only works on the device that installed it (it points at 127.0.0.1), so it can't run on the Apple TV."
            return
        }
        isLoading = true
        lastError = nil
        defer { isLoading = false }
        do {
            let manifest = try await client.fetchManifest(from: transportUrl)
            // Dedupe by transportUrl, not manifest.id: the same addon is routinely installed twice
            // with different configurations baked into the URL, and those are legitimately different installs.
            if addons.contains(where: { $0.transportUrl == transportUrl }) {
                lastError = "\(manifest.name) is already installed."
                return
            }
            addons.append(Addon(transportUrl: transportUrl, manifest: manifest))
            persist()
        } catch {
            lastError = "Couldn't install add-on: \(error.localizedDescription)"
        }
    }

    /// Bulk-imports transport URLs, e.g. from Scripts/export-stremio-addons.swift output:
    /// `["https://host/addon/manifest.json", ...]`
    func importTransportURLs(_ urls: [URL]) async {
        for url in urls where !addons.contains(where: { $0.transportUrl == url }) {
            await addAddon(transportUrl: url)
        }
    }

    /// Merges a signed-in account's synced collection in -- these already
    /// carry their manifest, so no per-addon network round trip is needed.
    func mergeSynced(_ synced: [Addon]) {
        for addon in synced
        where isReachableFromThisDevice(addon.transportUrl)
            && !addons.contains(where: { $0.transportUrl == addon.transportUrl }) {
            addons.append(addon)
        }
        persist()
    }

    /// Applies the account's collection: removes add-ons that were removed on another device, adds new ones, and
    /// follows the account's order. `previouslySynced` are the URLs the account held last time.
    func applyAccount(_ remote: [Addon], previouslySynced: Set<String>) {
        let remoteURLs = remote.map { $0.transportUrl.absoluteString }
        let remoteSet = Set(remoteURLs)
        addons.removeAll { previouslySynced.contains($0.transportUrl.absoluteString) && !remoteSet.contains($0.transportUrl.absoluteString) }
        for a in remote where isReachableFromThisDevice(a.transportUrl) && !addons.contains(where: { $0.transportUrl == a.transportUrl }) {
            addons.append(a)
        }
        // Account order first (as on the phone), anything only on this Apple TV after it.
        let rank = Dictionary(uniqueKeysWithValues: remoteURLs.enumerated().map { ($1, $0) })
        addons = addons.enumerated().sorted { l, r in
            let a = rank[l.element.transportUrl.absoluteString] ?? (1000 + l.offset)
            let b = rank[r.element.transportUrl.absoluteString] ?? (1000 + r.offset)
            return a < b
        }.map(\.element)
        persist()
    }

    func remove(_ addon: Addon) {
        addons.removeAll { $0.id == addon.id }
        persist()
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        addons.move(fromOffsets: fromOffsets, toOffset: toOffset)
        persist()
    }

    func addons(supporting resource: String, type: String) -> [Addon] {
        addons.filter { $0.manifest.supports(resource: resource, type: type) }
    }

    /// Addons that should be asked for `resource` on this specific `type`/`id`,
    /// in install order -- honors idPrefixes so e.g. a meta addon scoped to
    /// `tt` ids isn't asked about a `kitsu:` id just because it's installed.
    func addons(handling resource: String, type: String, id: String) -> [Addon] {
        addons.filter { $0.manifest.handles(resource: resource, type: type, id: id) }
    }
}
