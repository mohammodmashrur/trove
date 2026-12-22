import SwiftUI

@main
struct TroveApp: App {
    @State private var addonStore: AddonStore
    @State private var profiles: Profiles
    @State private var showLaunchAnimation = true

    init() {
        // The Keychain can outlive the app on a device. On the first launch of a fresh install, clear what an earlier install left
        // (the sign-in key, saved source addresses) so a reinstall really starts clean.
        if !UserDefaults.standard.bool(forKey: "Trove.install.marker") {
            Keychain.deleteAll()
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
        // Created after the clean-up above, so nothing reads a key that is about to be wiped.
        let store = AddonStore()
        _addonStore = State(initialValue: store)
        _profiles = State(initialValue: Profiles(addonStore: store))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Theme.pitch.ignoresSafeArea()   // never the system's light ground, whatever the TV's appearance setting
                if profiles.choosing {
                    ProfilePicker(profiles: profiles)
                } else {
                    let session = profiles.active
                    RootView(addonStore: addonStore, account: session.account)
                        .environment(session.taste)
                        .environment(session.library)
                        .environment(session.profile)
                        .environment(session.resume)
                        .environment(session.librarySync)
                        .environment(profiles.addonSync)
                        .environment(profiles)
                        .id(session.scope)   // a different person: every screen and its tasks start over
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
