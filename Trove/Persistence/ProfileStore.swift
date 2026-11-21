import SwiftUI
import Observation

@MainActor
@Observable
final class ProfileStore {
    var name: String { didSet { UserDefaults.standard.set(name, forKey: "Trove.profile.name") } }
    /// Name taken from the Stremio account; used until the user types their own.
    var accountName: String { didSet { UserDefaults.standard.set(accountName, forKey: "Trove.profile.account") } }
    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? accountName : name }
    /// Which of the drawn avatars (`AvatarArt`) the profile uses.
    var avatarIndex: Int { didSet { UserDefaults.standard.set(avatarIndex, forKey: "Trove.profile.avatar") } }

    init() {
        name = UserDefaults.standard.string(forKey: "Trove.profile.name") ?? ""
        accountName = UserDefaults.standard.string(forKey: "Trove.profile.account") ?? ""
        avatarIndex = UserDefaults.standard.integer(forKey: "Trove.profile.avatar")
    }

    var initial: String { displayName.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "T" }
}

struct AvatarView: View {
    let profile: ProfileStore
    var size: CGFloat = 56
    var body: some View { AvatarArtView(index: profile.avatarIndex, size: size) }
}
