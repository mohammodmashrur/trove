import Foundation

/// Product switches for what ships. Flip these to change the distribution posture without touching feature code.
enum Features {
    /// Bring the Stremio account's add-on collection to this device, and write changes back. Off by default: library and
    /// watch progress still sync, but add-ons are never imported from (or exported to) the account. The viewer can turn it on
    /// under Settings > Advanced (only available while `customAddons` is on).
    static var accountAddonSync: Bool { customAddons && UserDefaults.standard.bool(forKey: addonSyncKey) }
    static let addonSyncKey = "Trove.addons.accountSync"
    /// Let the viewer add their own source by pasting an address (Settings > "Add your own source"). Off removes the screen.
    /// Trove only ever reads from a Stremio account. It never writes library, progress or add-on changes back.
    static let writesToStremioAccount = false
    static let customAddons = true
}
