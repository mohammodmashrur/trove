import SwiftUI

/// Add-ons & account as a full-screen page: account and "add" controls on the left,
/// the installed add-ons (in priority order) on the right.
struct SettingsView: View {
    let store: AddonStore
    let account: AccountStore
    @Environment(LibrarySync.self) private var sync
    var onDismiss: () -> Void = {}
    @State private var showAddAddon = false
    @State private var editing: Addon?
    @State private var showLegal = false
    @State private var addonSyncOn = Features.accountAddonSync
    @State private var writeBackOn = Features.writesToStremioAccount
    @Environment(AddonSync.self) private var addonSync

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            header
            HStack(alignment: .top, spacing: 56) {
                VStack(alignment: .leading, spacing: 16) {
                    sectionLabel("Account")
                    accountSection
                    if Features.customAddons {
                        sectionLabel("Advanced").padding(.top, 14)
                        PanelRow { showAddAddon = true } content: {
                            Label("Add your own source", systemImage: "plus").font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                        }
                        if account.isSignedIn {
                            PanelRow {
                                addonSyncOn.toggle()
                                UserDefaults.standard.set(addonSyncOn, forKey: Features.addonSyncKey)
                                if addonSyncOn { Task { await addonSync.pull() } }
                            } content: {
                                HStack {
                                    Label("Sync sources with Stremio", systemImage: "arrow.triangle.2.circlepath")
                                        .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                                    Spacer()
                                    Text(addonSyncOn ? "On" : "Off").font(Theme.Font.ui(24, .semibold))
                                        .foregroundStyle(addonSyncOn ? Theme.emberText : Theme.slate)
                                }
                            }
                            Text("Off by default. When on, the source list from your Stremio account is copied here. Only use sources you have the right to use.")
                                .font(Theme.Font.ui(20)).foregroundStyle(Theme.slate).padding(.horizontal, 6)

                            PanelRow {
                                writeBackOn.toggle()
                                UserDefaults.standard.set(writeBackOn, forKey: Features.writeBackKey)
                                if writeBackOn { Task { await sync.syncNow() } } else { sync.clearPending() }
                            } content: {
                                HStack {
                                    Label("Save changes to Stremio", systemImage: "square.and.arrow.up")
                                        .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                                    Spacer()
                                    Text(writeBackOn ? "On" : "Off").font(Theme.Font.ui(24, .semibold))
                                        .foregroundStyle(writeBackOn ? Theme.emberText : Theme.slate)
                                }
                            }
                            Text("Off by default. When on, titles you add or remove and where you stopped are written back to your Stremio account, so changes made here show up on your other Stremio apps. If \"Sync sources with Stremio\" is also on, your source list is written back too. When off, Trove only reads your account.")
                                .font(Theme.Font.ui(20)).foregroundStyle(Theme.slate).padding(.horizontal, 6)
                        }
                    }
                    if account.isSignedIn {
                        PanelRow {
                            sync.setSyncsHistory(!sync.syncsHistory)
                            if sync.syncsHistory { Task { await sync.syncNow() } }
                        } content: {
                            HStack {
                                Label("Primary profile (syncs history)", systemImage: "person.crop.circle.badge.checkmark")
                                    .font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                                Spacer()
                                Text(sync.syncsHistory ? "On" : "Off").font(Theme.Font.ui(24, .semibold))
                                    .foregroundStyle(sync.syncsHistory ? Theme.emberText : Theme.slate)
                            }
                        }
                    }
                    sectionLabel("About").padding(.top, 14)
                    PanelRow { showLegal = true } content: {
                        Label("Legal, privacy & licences", systemImage: "doc.text").font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                    }
                    if let e = store.lastError {
                        Text(e).font(Theme.Font.ui(21)).foregroundStyle(Theme.emberText).padding(.horizontal, 6)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 660)
                .focusSection()

                VStack(alignment: .leading, spacing: 16) {
                    sectionLabel("Installed, in the order they are asked")
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(store.addons) { addon in addonRow(addon) }
                        }
                        .padding(.top, 6).padding(.bottom, 60).padding(.horizontal, 4)
                    }
                    .scrollClipDisabled()
                    // Fade the list out at the bottom edge instead of cutting it off.
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                }
                .frame(maxWidth: .infinity)
                .focusSection()
            }
        }
        .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 60).padding(.bottom, 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .troveAtmosphere(0.5)
        .onExitCommand(perform: onDismiss)
        .sheet(isPresented: $showAddAddon) { AddAddonView(store: store) }
        .fullScreenCover(isPresented: $showLegal) { LegalView(onDismiss: { showLegal = false }) }
        .confirmationDialog(editing?.manifest.name ?? "Add-on", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }),
                            titleVisibility: .visible, presenting: editing) { addon in
            let i = store.addons.firstIndex(where: { $0.id == addon.id })
            if let i, i > 0 { Button("Move up") { store.move(fromOffsets: IndexSet(integer: i), toOffset: i - 1) } }
            if let i, i < store.addons.count - 1 { Button("Move down") { store.move(fromOffsets: IndexSet(integer: i), toOffset: i + 2) } }
            Button("Remove", role: .destructive) { store.remove(addon) }
            Button("Cancel", role: .cancel) {}
        } message: { addon in
            Text("Add-ons higher in the list are asked first. \(addon.manifest.name) provides \(addon.manifest.resources.map(\.name).filter { $0 != "addon_catalog" }.joined(separator: ", ")).")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text("Add-ons").font(Theme.Font.display(72)).foregroundStyle(Theme.bone)
            Text("& account").font(Theme.Font.ui(30)).foregroundStyle(Theme.ash)
            Spacer()
            Text("\(store.addons.count) installed").font(Theme.Font.ui(24, .semibold)).monospacedDigit().foregroundStyle(Theme.slate)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased()).font(Theme.Font.ui(19, .bold)).tracking(3.8).foregroundStyle(Theme.slate)
    }

    @ViewBuilder private var accountSection: some View {
        switch account.status {
        case .signedOut:
            PanelRow { account.beginLinkSignIn() } content: {
                accountLine("Sign in to Stremio", "Scan a code with your phone. No typing on the remote.", icon: "person.crop.circle")
            }
            if let e = account.lastError {
                Text(e).font(Theme.Font.ui(21)).foregroundStyle(Theme.emberText).padding(.horizontal, 6)
            }
        case .linking(let code, let url):
            VStack(alignment: .leading, spacing: 18) {
                QRCodeView(content: url).frame(width: 230, height: 230)
                    .padding(12).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16))
                Text("Scan with your phone").font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                Text(url).font(Theme.Font.ui(22)).foregroundStyle(Theme.emberText)
                Text("Code \(code)").font(Theme.Font.ui(22)).monospacedDigit().foregroundStyle(Theme.ash)
                Button("Cancel") { account.cancelLinkSignIn() }.buttonStyle(GlassPill()).focusEffectDisabled()
            }
            .padding(26).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.glass.opacity(0.6)))
        case .signedIn:
            PanelRow {
                account.report(nil)
                Task {
                    if Features.accountAddonSync {
                        do { store.mergeSynced(try await account.syncAddons()) }
                        catch { account.report("Couldn't sync your add-ons. Check your connection and try again.") }
                    }
                    await sync.syncNow()
                }
            } content: {
                accountLine(account.isSyncing || sync.isSyncing ? "Syncing…" : "Sync now", syncSubtitle, icon: "arrow.triangle.2.circlepath")
            }
            PanelRow { sync.clearPending(); account.signOut() } content: {
                accountLine("Sign out", nil, icon: "rectangle.portrait.and.arrow.right")
            }
            if let e = account.lastError ?? sync.lastError {
                Text(e).font(Theme.Font.ui(21)).foregroundStyle(Theme.emberText).padding(.horizontal, 6)
            }
        }
    }

    private var syncSubtitle: String {
        guard let t = sync.lastSynced else { return "Signed in to Stremio. Your library and progress are read from your account." }
        return "Signed in to Stremio. Library and progress read \(t.formatted(.relative(presentation: .named)))."
    }

    private func accountLine(_ title: String, _ sub: String?, icon: String) -> some View {
        HStack(spacing: 18) {
            Image(systemName: icon).font(.system(size: 28)).foregroundStyle(Theme.emberText).frame(width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                if let sub { Text(sub).font(Theme.Font.ui(21)).foregroundStyle(Theme.ash).lineLimit(2) }
            }
        }
    }

    private func addonRow(_ addon: Addon) -> some View {
        PanelRow { editing = addon } content: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(addon.manifest.name).font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone).lineLimit(1)
                    HStack(spacing: 10) {
                        ForEach(addon.manifest.resources.map(\.name).filter { $0 != "addon_catalog" }, id: \.self) { Badge(text: $0, hot: $0 == "stream") }
                    }
                }
                Spacer(minLength: 0)
                Text("Edit").font(Theme.Font.ui(21, .semibold)).foregroundStyle(Theme.slate)
            }
        }
    }
}
