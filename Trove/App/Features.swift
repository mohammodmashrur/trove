import Foundation

/// Product switches for what ships. Flip these to change the distribution posture without touching feature code.
enum Features {
    /// Bring the Stremio account's add-on collection to this device, and write changes back. Off by default: library and
    /// watch progress still sync, but add-ons are never imported from (or exported to) the account. The viewer can turn it on
    /// under Settings > Advanced (only available while `customAddons` is on).
    static var accountAddonSync: Bool { customAddons && UserDefaults.standard.bool(forKey: addonSyncKey) }
    static let addonSyncKey = "Trove.addons.accountSync"
    /// Write the viewer's library and watch progress back to their Stremio account (and, when add-on sync is
    /// also on, their add-on list). Off by default: the viewer opts in under Settings > Advanced, so no
    /// account is ever changed unless they ask for it. Reads (pull/merge) happen regardless of this switch.
    static var writesToStremioAccount: Bool { UserDefaults.standard.bool(forKey: writeBackKey) }
    static let writeBackKey = "Trove.account.writeBack"
    /// Let the viewer add their own source by pasting an address (Settings > "Add your own source"). Off removes the screen.
    static let customAddons = true
}
