import SwiftUI

struct SettingsScreen: View {
    let store: AddonStore
    let account: AccountStore

    @Environment(LibrarySync.self) private var sync
    @Environment(AddonSync.self) private var addonSync
    @Environment(ProfileStore.self) private var profile
    @Environment(Profiles.self) private var profiles
    @State private var addonSyncOn = Features.accountAddonSync
    @State private var writeBackOn = Features.writesToStremioAccount
    @State private var subtitlesOn = SubtitlePreference.enabled
    @State private var showAddSource = false
    @State private var showSignIn = false
    @State private var confirmSignOut = false

    var body: some View {
        List {
            profileSection
            accountSection
            if Features.customAddons { sourcesSection }
            Section("Playback") {
                Toggle("Subtitles on by default", isOn: $subtitlesOn)
                    .onChange(of: subtitlesOn) { _, on in SubtitlePreference.enabled = on }
            }
            Section("About") {
                ForEach(LegalDoc.allCases) { doc in
                    NavigationLink(doc.rawValue) { LegalDocScreen(doc: doc) }
                }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.pitch.ignoresSafeArea())
        .navigationTitle("Settings")
        .toolbar { if store.addons.count > 1 { EditButton() } }
        .sheet(isPresented: $showAddSource) { AddSourceSheet(store: store) }
        .fullScreenCover(isPresented: $showSignIn) {
            SignInScreen(account: account, addonStore: store) { showSignIn = false }
        }
        .confirmationDialog("Sign out of Stremio?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { sync.clearPending(); account.signOut() }
        } message: {
            Text("Titles and watch progress already on this iPhone stay here.")
        }
    }

    private var profileSection: some View {
        @Bindable var profile = profile
        return Section("Profile") {
            HStack(spacing: 16) {
                AvatarView(profile: profile, size: 56)
                TextField(profile.accountName.isEmpty ? "Your name" : profile.accountName, text: $profile.name)
                    .textContentType(.givenName).submitLabel(.done)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(0..<AvatarArt.count, id: \.self) { i in
                        Button { profile.avatarIndex = i } label: {
                            AvatarArtView(index: i, size: 44)
                                .padding(3)
                                .overlay(Circle().stroke(i == profile.avatarIndex ? Theme.ember : .clear, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Avatar \(i + 1)")
                        .accessibilityAddTraits(i == profile.avatarIndex ? .isSelected : [])
                    }
                }
            }
            Button("Switch profile", systemImage: "person.2") { profiles.choosing = true }
        }
    }

    @ViewBuilder private var accountSection: some View {
        Section {
            if account.isSignedIn {
                LabeledContent("Signed in", value: account.userEmail ?? "Stremio")
                Button {
                    account.report(nil)
                    Task {
                        if Features.accountAddonSync { await addonSync.pull() }
                        await sync.syncNow()
                    }
                } label: {
                    HStack {
                        Text("Sync now")
                        Spacer()
                        if sync.isSyncing { ProgressView() }
                    }
                }
                .disabled(sync.isSyncing)
                if Features.customAddons {
                    Toggle("Sync sources with Stremio", isOn: $addonSyncOn)
                        .onChange(of: addonSyncOn) { _, on in
                            UserDefaults.standard.set(on, forKey: Features.addonSyncKey)
                            if on { Task { await addonSync.pull() } }
                        }
                }
                Toggle("Primary profile (syncs history)", isOn: Binding(get: { sync.syncsHistory }, set: { on in
                    sync.setSyncsHistory(on)
                    if on { Task { await sync.syncNow() } }
                }))
                Toggle("Save changes to Stremio", isOn: $writeBackOn)
                    .onChange(of: writeBackOn) { _, on in
                        UserDefaults.standard.set(on, forKey: Features.writeBackKey)
                        if on { Task { await sync.syncNow() } } else { sync.clearPending() }
                    }
                Button("Sign out", role: .destructive) { confirmSignOut = true }
            } else {
                Button("Sign in with Stremio") { showSignIn = true }
            }
        } header: {
            Text("Stremio account")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let error = sync.lastError ?? addonSync.lastError, account.isSignedIn {
                    Text(error).foregroundStyle(Theme.emberText)
                }
                if account.isSignedIn {
                    if let synced = sync.lastSynced { Text("Last synced \(synced.formatted(.relative(presentation: .named))).") }
                    Text("Both switches are off by default. Source sync copies your account's add-on list here; only use sources you have the right to use. Saving changes writes your library and progress back to your account, and your source list too if source sync is on.")
                } else {
                    Text("Brings your library and watch progress to this iPhone. You sign in on Stremio's own page.")
                }
            }
        }
    }

    private var sourcesSection: some View {
        Section {
            ForEach(store.addons) { addon in
                VStack(alignment: .leading, spacing: 2) {
                    Text(addon.manifest.name)
                    Text(addon.manifest.resources.map(\.name).filter { $0 != "addon_catalog" }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(Theme.ash)
                }
            }
            .onDelete { offsets in offsets.map { store.addons[$0] }.forEach(store.remove) }
            .onMove { store.move(fromOffsets: $0, toOffset: $1) }
            Button("Add your own source", systemImage: "plus") { showAddSource = true }
        } header: {
            Text("Sources")
        } footer: {
            Text(store.addons.isEmpty
                 ? "No sources yet. Home and Search use the public catalogues; playing something needs a source that provides streams."
                 : "Asked in this order. Swipe to remove one.")
        }
    }
}
