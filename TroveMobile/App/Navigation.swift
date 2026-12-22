import SwiftUI
import Observation

struct PlayerItem: Identifiable {
    let id = UUID()
    let route: PlaybackRoute
}

/// The player covers the whole app, so it is presented from the root and any screen can ask for it.
/// A screen showing a sheet must dismiss the sheet first: iOS will not present a second cover over it.
@MainActor
@Observable
final class PlayerPresenter {
    var item: PlayerItem?

    func play(_ route: PlaybackRoute) { item = PlayerItem(route: route) }
}

extension View {
    /// The title page, reachable from every tab's navigation stack.
    func titleDestinations(store: AddonStore) -> some View {
        navigationDestination(for: MetaRoute.self) { route in
            DetailScreen(route: route, store: store)
        }
    }
}

extension AddonStore {
    /// The add-on to open a saved or remembered title with: one that describes it, else any installed one.
    func metaAddon(type: String, id: String) -> Addon? {
        addons(handling: "meta", type: type, id: id).first ?? addons.first
    }
}
