import SwiftUI

/// "Who's watching?": pick a person, add one, or (press and hold) delete one. Shared by Apple TV and iPhone.
struct ProfilePicker: View {
    let profiles: Profiles
    @State private var doomed: String?

    #if os(tvOS)
    private let avatar: CGFloat = 220, spacing: CGFloat = 60, titleSize: CGFloat = 62, nameSize: CGFloat = 30, hintSize: CGFloat = 22
    #else
    private let avatar: CGFloat = 104, spacing: CGFloat = 24, titleSize: CGFloat = 30, nameSize: CGFloat = 16, hintSize: CGFloat = 13
    #endif

    var body: some View {
        VStack(spacing: spacing) {
            Text("Who's watching?").font(Theme.Font.display(titleSize)).foregroundStyle(Theme.bone)
            tiles
            if profiles.ids.count > 1 {
                Text("Press and hold a profile to delete it.").font(Theme.Font.ui(hintSize)).foregroundStyle(Theme.slate)
            }
        }
        .padding(spacing / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.pitch.ignoresSafeArea())
        .confirmationDialog("Delete this profile?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let doomed { profiles.remove(doomed) }; doomed = nil }
            Button("Cancel", role: .cancel) { doomed = nil }
        } message: {
            Text("Its library, watch history and recommendations are removed from this device.")
        }
    }

    @ViewBuilder private var tiles: some View {
        #if os(tvOS)
        HStack(alignment: .top, spacing: spacing) { content }.focusSection()
        #else
        LazyVGrid(columns: [GridItem(.adaptive(minimum: avatar + 16), spacing: spacing)], spacing: spacing) { content }
            .frame(maxWidth: 420)
        #endif
    }

    @ViewBuilder private var content: some View {
        ForEach(profiles.ids, id: \.self) { id in
            tile(profiles.name(of: id)) {
                AvatarArtView(index: profiles.session(id).profile.avatarIndex, size: avatar)
            } action: {
                profiles.select(id)
            }
            .contextMenu {
                if id != ProfileScope.main.id {
                    Button("Delete profile", systemImage: "trash", role: .destructive) { doomed = id }
                }
            }
        }
        if profiles.ids.count < Profiles.limit {
            tile("Add profile") {
                Image(systemName: "plus").font(.system(size: avatar * 0.36, weight: .semibold)).foregroundStyle(Theme.bone)
                    .frame(width: avatar, height: avatar)
                    .background(Circle().fill(Theme.glass))
            } action: {
                profiles.add()
            }
        }
    }

    private func tile<Art: View>(_ name: String, @ViewBuilder art: () -> Art, action: @escaping () -> Void) -> some View {
        let picture = art()
        return Button(action: action) {
            #if os(tvOS)
            FocusLabel { focused in
                VStack(spacing: 20) {
                    picture
                        .overlay(Circle().inset(by: -8).stroke(Theme.bone, lineWidth: focused ? 6 : 0))
                        .scaleEffect(focused ? 1.1 : 1)
                    Text(name).font(Theme.Font.ui(nameSize, .semibold)).foregroundStyle(focused ? Theme.bone : Theme.ash).lineLimit(1)
                }
                .animation(Theme.Motion.focus, value: focused)
                .frame(width: avatar + 40)
            }
            #else
            VStack(spacing: 10) {
                picture
                Text(name).font(Theme.Font.ui(nameSize, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
            }
            #endif
        }
        #if os(tvOS)
        .buttonStyle(BareStyle()).focusEffectDisabled()
        #else
        .buttonStyle(.plain)
        #endif
    }
}

/// Asked after signing in, before anything is pulled: should this person be the primary profile for Stremio history?
struct HistoryQuestion: ViewModifier {
    let account: AccountStore
    @Environment(LibrarySync.self) private var sync
    @Environment(ProfileStore.self) private var profile

    func body(content: Content) -> some View {
        let name = profile.displayName.isEmpty ? "this profile" : profile.displayName
        content.alert("Make this the primary profile?",
                      isPresented: Binding(get: { account.isSignedIn && sync.needsHistoryAnswer }, set: { _ in })) {
            Button("Yes, sync \(name) with Stremio") { sync.setSyncsHistory(true); Task { await sync.syncNow() } }
            Button("No, keep \(name) off Stremio") { sync.setSyncsHistory(false) }
        } message: {
            Text("Only the primary profile's library and watch history go to and from Stremio. Other profiles never touch it. Sources are shared either way.")
        }
    }
}
