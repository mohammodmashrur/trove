import SwiftUI

struct RootView: View {
    let addonStore: AddonStore
    let account: AccountStore
    @Environment(LibrarySync.self) private var sync
    @Environment(AddonSync.self) private var addonSync
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastForegroundSync = Date.distantPast
    @State private var acceptedTerms: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_SKIP_SETUP"] != nil { return true }
        #endif
        return UserDefaults.standard.string(forKey: "Trove.terms.accepted") == LegalInfo.version
    }()
    @Environment(ProfileStore.self) private var profile

    @State private var hasCompletedSetup: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_SKIP_SETUP"] != nil { return true }
        #endif
        return UserDefaults.standard.bool(forKey: "Trove.hasCompletedSetup")
    }()

    var body: some View {
        content
            .modifier(HistoryQuestion(account: account))
            .environment(\.accent, AppAccent.shared.color)
            // Coming back to the app (or waking the TV) syncs straight away instead of waiting for the next minute.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, account.isSignedIn, Date().timeIntervalSince(lastForegroundSync) > 20 else { return }
                lastForegroundSync = Date()
                Task { if Features.accountAddonSync { await addonSync.pull() }; await sync.syncNow() }
            }
            // Whenever the account becomes signed in (or the app starts signed in), pull and merge the library.
            .task(id: account.isSignedIn) {
                #if DEBUG
                if ProcessInfo.processInfo.environment["TROVE_DEBUG_SYNC_FIXTURE"] != nil {
                    try? await Task.sleep(for: .seconds(2))   // let attach() run first
                    await sync.syncNow()
                    return
                }
                #endif
                if account.isSignedIn {
                    try? await Task.sleep(for: .seconds(1))
                    // Name, add-ons, then library and progress: all from the Stremio account.
                    await account.refreshUser()
                    profile.accountName = AccountStore.displayName(fromEmail: account.userEmail)
                    if Features.accountAddonSync { await addonSync.pull() }
                    await sync.syncNow()
                    // Then keep both sides current while the app is open: what changes on a phone shows up here within a minute.
                    while !Task.isCancelled && account.isSignedIn {
                        try? await Task.sleep(for: .seconds(45))
                        guard !Task.isCancelled, scenePhase == .active else { continue }
                        if Features.accountAddonSync { await addonSync.pull() }
                        await sync.syncNow()
                    }
                } else {
                    profile.accountName = ""
                }
            }
    }

    @ViewBuilder private var content: some View {
        if !acceptedTerms {
            TermsAcceptanceView {
                UserDefaults.standard.set(LegalInfo.version, forKey: "Trove.terms.accepted")
                withAnimation(.easeInOut(duration: 0.4)) { acceptedTerms = true }
            }
        } else if hasCompletedSetup {
            HomeView(store: addonStore, account: account)
        } else {
            SetupView(account: account, addonStore: addonStore) {
                UserDefaults.standard.set(true, forKey: "Trove.hasCompletedSetup")
                withAnimation { hasCompletedSetup = true }
            }
        }
    }
}
