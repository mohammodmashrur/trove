import SwiftUI

/// Terms first, then sign-in until setup is finished, then the tabs. Also keeps the account in step while the app is open.
struct MobileRoot: View {
    let addonStore: AddonStore
    let account: AccountStore

    @Environment(LibrarySync.self) private var sync
    @Environment(AddonSync.self) private var addonSync
    @Environment(ProfileStore.self) private var profile
    @Environment(PlayerPresenter.self) private var presenter
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastForegroundSync = Date.distantPast
    @State private var acceptedTerms: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_SKIP_SETUP"] != nil { return true }
        #endif
        return UserDefaults.standard.string(forKey: "Trove.terms.accepted") == LegalInfo.version
    }()
    @State private var hasCompletedSetup: Bool = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_SKIP_SETUP"] != nil { return true }
        #endif
        return UserDefaults.standard.bool(forKey: "Trove.hasCompletedSetup")
    }()

    var body: some View {
        @Bindable var presenter = presenter
        content
            .modifier(HistoryQuestion(account: account))
            .environment(\.accent, AppAccent.shared.color)
            .tint(AppAccent.shared.color)
            .background(Theme.pitch.ignoresSafeArea())
            .fullScreenCover(item: $presenter.item) { item in
                PlayerScreen(route: item.route, store: addonStore)
            }
            // Coming back to the app syncs straight away instead of waiting for the next tick.
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, account.isSignedIn, Date().timeIntervalSince(lastForegroundSync) > 20 else { return }
                lastForegroundSync = Date()
                Task { if Features.accountAddonSync { await addonSync.pull() }; await sync.syncNow() }
            }
            .task(id: account.isSignedIn) { await keepInStep() }
    }

    /// Name, add-ons, then library and progress from the account; repeated while the app is on screen.
    private func keepInStep() async {
        guard account.isSignedIn else { profile.accountName = ""; return }
        try? await Task.sleep(for: .seconds(1))
        await account.refreshUser()
        profile.accountName = AccountStore.displayName(fromEmail: account.userEmail)
        if Features.accountAddonSync { await addonSync.pull() }
        await sync.syncNow()
        while !Task.isCancelled && account.isSignedIn {
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled, scenePhase == .active else { continue }
            if Features.accountAddonSync { await addonSync.pull() }
            await sync.syncNow()
        }
    }

    @ViewBuilder private var content: some View {
        if !acceptedTerms {
            TermsScreen {
                UserDefaults.standard.set(LegalInfo.version, forKey: "Trove.terms.accepted")
                withAnimation(.easeInOut(duration: 0.3)) { acceptedTerms = true }
            }
        } else if hasCompletedSetup {
            MainTabs(store: addonStore, account: account)
        } else {
            SignInScreen(account: account, addonStore: addonStore) {
                UserDefaults.standard.set(true, forKey: "Trove.hasCompletedSetup")
                withAnimation { hasCompletedSetup = true }
            }
        }
    }
}
