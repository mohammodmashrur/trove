import SwiftUI

/// Profile as a full-screen page: who you are and what Trove has learned on the left,
/// the things you can change on the right.
struct ProfileView: View {
    @Bindable var profile: ProfileStore
    let library: LibraryStore
    let taste: TasteModel
    /// Titles watched: Trove's own history or the Stremio account's, whichever is larger.
    let watchedCount: Int
    let account: AccountStore
    var onDismiss: () -> Void = {}
    let onOpenSettings: () -> Void
    /// Signed out: start pairing and take the user to the QR.
    var onConnect: () -> Void = {}

    @State private var confirmSignOut = false
    @Environment(Profiles.self) private var profiles

    var body: some View {
        HStack(alignment: .center, spacing: 72) {
            VStack(alignment: .leading, spacing: 26) {
                AvatarView(profile: profile, size: 200)
                    .id(profile.avatarIndex)
                    .transition(.scale(scale: 0.55).combined(with: .opacity))   // pops when you pick another
                    .animation(.spring(response: 0.45, dampingFraction: 0.55), value: profile.avatarIndex)
                Text(profile.displayName.isEmpty ? "Your profile" : profile.displayName)
                    .font(Theme.Font.display(72)).foregroundStyle(Theme.bone).lineLimit(2).minimumScaleFactor(0.6)
                Text(accountLine).font(Theme.Font.ui(26)).foregroundStyle(Theme.ash)
                HStack(spacing: 16) {
                    stat("\(library.items.count)", "in your Trove")
                    stat("\(watchedCount)", "watched")
                }
                .padding(.top, 8)
                Spacer(minLength: 0)
            }
            .frame(width: 640, alignment: .leading)

            VStack(alignment: .leading, spacing: 30) {
                section("Name") {
                    TextField(profile.accountName.isEmpty ? "Your name" : "\(profile.accountName) (from Stremio)", text: $profile.name)
                        .font(Theme.Font.ui(28)).padding(.horizontal, 6)
                }
                section("Avatar") {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(92), spacing: 22), count: 5), alignment: .leading, spacing: 22) {
                        ForEach(0..<AvatarArt.count, id: \.self) { i in
                            Button { profile.avatarIndex = i } label: {
                                FocusLabel { f in
                                    AvatarArtView(index: i, size: 92)
                                        .overlay(Circle().inset(by: -3).stroke(Theme.bone, lineWidth: profile.avatarIndex == i ? 4 : 0))
                                        .overlay(Circle().inset(by: -9).stroke(Theme.ember, lineWidth: f ? 4 : 0))
                                        .scaleEffect(f ? 1.08 : 1).animation(Theme.Motion.focus, value: f)
                                }
                            }.buttonStyle(BareStyle()).focusEffectDisabled().accessibilityLabel(AvatarArt.names[i])
                        }
                    }
                    .padding(.vertical, 10).padding(.horizontal, 10)
                }
                if !taste.topGenres(5).isEmpty {
                    section("You tend to watch") {
                        HStack(spacing: 12) { ForEach(taste.topGenres(5), id: \.self) { Badge(text: $0, hot: true) } }
                    }
                }
                section("Stremio") {
                    if account.isSignedIn {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Connected", systemImage: "checkmark.seal.fill").font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                            if let e = account.userEmail { Text(e).font(Theme.Font.ui(22)).foregroundStyle(Theme.ash) }
                        }
                        .padding(.vertical, 6)
                        PanelRow(action: { confirmSignOut = true }) {
                            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                                .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                        }
                    } else {
                        PanelRow(action: onConnect) {
                            Label("Connect Stremio", systemImage: "qrcode")
                                .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                        }
                    }
                }
                section("Who's watching") {
                    PanelRow(action: {
                        onDismiss()
                        // Let this page close before the screen behind it is replaced.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { profiles.choosing = true }
                    }) {
                        Label("Switch profile", systemImage: "person.2")
                            .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                    }
                }
                section("Account") {
                    PanelRow(action: onOpenSettings) {
                        Label("Add-ons & Stremio account", systemImage: "puzzlepiece.extension")
                            .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
        .padding(.horizontal, Theme.Spacing.edgePadding).padding(.vertical, 50)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .confirmationDialog("Sign out of Stremio?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { account.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your library and add-ons stay on this Apple TV. Sync stops until you sign in again.") }
        .troveAtmosphere(0.5)
        .onExitCommand(perform: onDismiss)
    }

    private var accountLine: String {
        if case .signedIn = account.status { return "Signed in to Stremio" }
        return "Not signed in to Stremio"
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title.uppercased()).font(Theme.Font.ui(19, .bold)).tracking(3.8).foregroundStyle(Theme.slate)
            content()
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(Theme.Font.display(52)).monospacedDigit().foregroundStyle(Theme.bone)
            Text(label).font(Theme.Font.ui(22)).foregroundStyle(Theme.ash)
        }
        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.glass.opacity(0.6)))
    }
}
