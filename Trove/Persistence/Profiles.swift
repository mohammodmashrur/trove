import Foundation
import Observation

/// Everything that belongs to one person: their Stremio sign-in (if any), library, progress, taste and sync.
@MainActor
final class ProfileSession {
    let scope: ProfileScope
    let account: AccountStore
    let taste: TasteModel
    let library: LibraryStore
    let resume: ResumeStore
    let profile: ProfileStore
    let librarySync: LibrarySync

    init(scope: ProfileScope) {
        self.scope = scope
        account = AccountStore(scope: scope)
        taste = TasteModel(scope: scope)
        library = LibraryStore(scope: scope)
        resume = ResumeStore(scope: scope)
        profile = ProfileStore(scope: scope)
        librarySync = LibrarySync(scope: scope)
        librarySync.attach(account: account, library: library, resume: resume)
    }
}

/// The people who use this device. Sessions are created once and kept, so a sync still running for one person
/// finishes against their own data after someone else takes over.
@MainActor
@Observable
final class Profiles {
    static let limit = 5
    private static let listKey = "Trove.profiles.v1"

    private(set) var ids: [String]
    private(set) var active: ProfileSession
    /// True while the "Who's watching?" screen is up.
    var choosing: Bool
    /// Sources are shared by everyone on the device, and follow the main profile's Stremio account.
    let addonSync = AddonSync()
    @ObservationIgnored private var sessions: [String: ProfileSession] = [:]

    init(addonStore: AddonStore) {
        var list = UserDefaults.standard.stringArray(forKey: Self.listKey) ?? [ProfileScope.main.id]
        if !list.contains(ProfileScope.main.id) { list.insert(ProfileScope.main.id, at: 0) }
        var current = ProfileScope.current.id
        if !list.contains(current) { current = ProfileScope.main.id }
        var ask = list.count > 1
        #if DEBUG
        // TROVE_DEBUG_PROFILE=<n> starts in the n-th profile (creating up to it); "pick" shows the chooser.
        if let wanted = ProcessInfo.processInfo.environment["TROVE_DEBUG_PROFILE"] {
            if let n = Int(wanted), n >= 1, n <= Self.limit {
                while list.count < n { list.append("debug\(list.count + 1)") }
                current = list[n - 1]; ask = false
            } else {
                while list.count < 2 { list.append("debug\(list.count + 1)") }
                ask = true
            }
            UserDefaults.standard.set(list, forKey: Self.listKey)
        }
        #endif
        UserDefaults.standard.set(current, forKey: ProfileScope.activeKey)
        let session = ProfileSession(scope: ProfileScope(id: current))
        ids = list
        active = session
        choosing = ask
        sessions[current] = session
        let main = current == ProfileScope.main.id ? session : ProfileSession(scope: .main)
        sessions[ProfileScope.main.id] = main
        addonSync.attach(store: addonStore, account: main.account)   // pulls and pushes only while the setting is on
    }

    func session(_ id: String) -> ProfileSession {
        if let found = sessions[id] { return found }
        let made = ProfileSession(scope: ProfileScope(id: id))
        sessions[id] = made
        return made
    }

    /// The name shown in the chooser, with a stand-in until one is typed or comes from the account.
    func name(of id: String) -> String {
        let typed = session(id).profile.displayName
        if !typed.isEmpty { return typed }
        return "Profile \((ids.firstIndex(of: id) ?? 0) + 1)"
    }

    func select(_ id: String) {
        guard ids.contains(id) else { return }
        UserDefaults.standard.set(id, forKey: ProfileScope.activeKey)
        active = session(id)
        choosing = false
    }

    func add() {
        guard ids.count < Self.limit else { return }
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        ids.append(id)
        UserDefaults.standard.set(ids, forKey: Self.listKey)
        session(id).profile.avatarIndex = (ids.count - 1) % AvatarArt.count
        select(id)
    }

    func remove(_ id: String) {
        let scope = ProfileScope(id: id)
        guard !scope.isMain, ids.contains(id) else { return }
        ids.removeAll { $0 == id }
        UserDefaults.standard.set(ids, forKey: Self.listKey)
        if active.scope == scope {
            UserDefaults.standard.set(ProfileScope.main.id, forKey: ProfileScope.activeKey)
            active = session(ProfileScope.main.id)
        }
        sessions[id]?.account.signOut()
        sessions[id]?.librarySync.clearPending()
        sessions[id] = nil
        scope.erase()
    }
}
