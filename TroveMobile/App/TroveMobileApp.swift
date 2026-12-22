import SwiftUI

@main
struct TroveMobileApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var addonStore: AddonStore
    @State private var profiles: Profiles
    @State private var presenter = PlayerPresenter()

    init() {
        // The Keychain outlives the app on iPhone. On the first launch of a fresh install, clear what an earlier
        // install left (sign-in keys, saved source addresses) so a reinstall really starts clean.
        if !UserDefaults.standard.bool(forKey: "Trove.install.marker") {
            Keychain.deleteAll()
            UserDefaults.standard.set(true, forKey: "Trove.install.marker")
        }
        let store = AddonStore()
        _addonStore = State(initialValue: store)
        _profiles = State(initialValue: Profiles(addonStore: store))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if profiles.choosing {
                    ProfilePicker(profiles: profiles)
                } else {
                    let session = profiles.active
                    MobileRoot(addonStore: addonStore, account: session.account)
                        .environment(session.taste)
                        .environment(session.library)
                        .environment(session.profile)
                        .environment(session.resume)
                        .environment(session.librarySync)
                        .environment(profiles.addonSync)
                        .environment(profiles)
                        .environment(presenter)
                        .id(session.scope)   // a different person: every screen and its tasks start over
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

/// Only here so the app can stay portrait everywhere except the player.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}

@MainActor
enum OrientationLock {
    private(set) static var mask: UIInterfaceOrientationMask = .portrait

    /// Changes which orientations are allowed and rotates the window to match.
    static func set(_ newMask: UIInterfaceOrientationMask) {
        mask = newMask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            // The player is a presented controller, so the whole chain has to be told.
            var controller = scene.keyWindow?.rootViewController
            while let c = controller {
                c.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = c.presentedViewController
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: newMask)) { error in
                Log.player.info("rotation not applied: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
