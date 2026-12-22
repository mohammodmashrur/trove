import SwiftUI

struct MainTabs: View {
    let store: AddonStore
    let account: AccountStore

    @State private var tab = "home"
    @State private var homePath = NavigationPath()
    @Environment(PlayerPresenter.self) private var presenter

    var body: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house.fill", value: "home") {
                NavigationStack(path: $homePath) { HomeScreen(store: store).titleDestinations(store: store) }
            }
            Tab("Search", systemImage: "magnifyingglass", value: "search") {
                NavigationStack { SearchScreen(store: store).titleDestinations(store: store) }
            }
            Tab("Library", systemImage: "bookmark.fill", value: "library") {
                NavigationStack { LibraryScreen(store: store).titleDestinations(store: store) }
            }
            Tab("Settings", systemImage: "slider.horizontal.3", value: "settings") {
                NavigationStack { SettingsScreen(store: store, account: account) }
            }
        }
        #if DEBUG
        .task {
            tab = DebugLaunch.tab
            if let route = await DebugLaunch.route() { homePath.append(route) }
            if let playback = DebugLaunch.playback { presenter.play(playback) }
            // Forces the bad order: a late colour from underneath must not repaint the title on screen.
            if ProcessInfo.processInfo.environment["TROVE_DEBUG_LATE_ACCENT"] != nil {
                try? await Task.sleep(for: .seconds(12))
                AppAccent.shared.set(.green)
            }
        }
        #endif
    }
}
