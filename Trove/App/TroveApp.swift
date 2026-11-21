import SwiftUI

@main
struct TroveApp: App {
    @State private var addonStore = AddonStore()
    @State private var account = AccountStore()
    @State private var taste = TasteModel()
    @State private var library = LibraryStore()
    @State private var profile = ProfileStore()
    @State private var resume = ResumeStore()
    @State private var sync = LibrarySync()
    @State private var addonSync = AddonSync()
    @State private var showLaunchAnimation = true

    init() {
        // The Keychain can outlive the app on a device. On the first launch of a fresh install, clear what an earlier install left
        // (the sign-in key, saved source addresses) so a reinstall really starts clean.
        if !UserDefaults.standard.bool(forKey: "Trove.install.marker") {
            Keychain.delete("authKey"); Keychain.delete("addonURLs")
            UserDefaults.standard.set(true, forKey: "Trove.install.marker")
        }
        #if DEBUG
        // TROVE_DEBUG_RESET=1 wipes saved test data (library, resume, taste, subtitle prefs). Quit right after.
        if ProcessInfo.processInfo.environment["TROVE_DEBUG_RESET"] != nil {
            for key in ["Trove.library.v1", "Trove.resume.v1", "Trove.taste.v1", "Trove.subtitles.enabled", "Trove.subtitles.language",
                        "Trove.profile.name", "Trove.profile.color"] { UserDefaults.standard.removeObject(forKey: key) }
            UserDefaults.standard.synchronize()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Theme.pitch.ignoresSafeArea()   // never the system's light ground, whatever the TV's appearance setting
                RootView(addonStore: addonStore, account: account)
                    .environment(taste)
                    .environment(library)
                    .environment(profile)
                    .environment(resume)
                    .environment(sync)
                    .environment(addonSync)
                    .task {
                        sync.attach(account: account, library: library, resume: resume)
                        addonSync.attach(store: addonStore, account: account)   // pulls and pushes only while the setting is on
                    }

                if showLaunchAnimation {
                    LaunchAnimationView { showLaunchAnimation = false }
                        .zIndex(1)
                }
            }
            .preferredColorScheme(.dark)   // Trove is a dark app: keeps materials, text fields and system controls dark on a light-mode TV
        }
    }
}
