import SwiftUI

/// Add an add-on by manifest URL, or import a whole list from a URL on your network.
/// Styled as a Trove panel (no stock Form / segmented control).
struct AddAddonView: View {
    let store: AddonStore
    @Environment(\.dismiss) private var dismiss

    @State private var manifestURLText = ""
    @State private var importURLText = ""
    @State private var importStatus: String?
    @State private var mode: Mode = .single

    enum Mode: String, CaseIterable, Identifiable {
        case single = "One add-on"
        case bulk = "Import a list"
        var id: Self { self }
    }

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 28) {
                Text("Add an add-on").font(Theme.Font.display(60)).foregroundStyle(Theme.bone)
                HStack(spacing: 14) {
                    ForEach(Mode.allCases) { m in
                        Button(m.rawValue) { mode = m }.buttonStyle(ChipStyle(selected: mode == m))
                    }
                }
                switch mode {
                case .single: single
                case .bulk: bulk
                }
                if let error = store.lastError {
                    Text(error).font(Theme.Font.ui(22)).foregroundStyle(Theme.emberText)
                }
                Spacer()
            }
            .padding(.horizontal, Theme.Spacing.edgePadding).padding(.top, 50)
        }
        .troveAtmosphere(0.4)
        .onExitCommand { dismiss() }
        #if DEBUG
        // TROVE_DEBUG_ADDON_URL=<manifest url> fills the field and installs it (typing on the simulator is unreliable).
        .task {
            if let u = ProcessInfo.processInfo.environment["TROVE_DEBUG_ADDON_URL"], manifestURLText.isEmpty {
                manifestURLText = u
                try? await Task.sleep(for: .seconds(1))
                if let url = URL(string: u) { await store.addAddon(transportUrl: url) }
            }
        }
        #endif
    }

    private var single: some View {
        VStack(alignment: .leading, spacing: 20) {
            label("Manifest URL", "The link to the add-on's manifest.json")
            TroveField(placeholder: "https://…/manifest.json", text: $manifestURLText, icon: "link")
            Button {
                Task {
                    if let url = URL(string: manifestURLText) {
                        await store.addAddon(transportUrl: url)
                        if store.lastError == nil { dismiss() }
                    }
                }
            } label: { Label(store.isLoading ? "Installing…" : "Install", systemImage: "plus") }
            .buttonStyle(EmberPill()).focusEffectDisabled()
            .disabled(URL(string: manifestURLText) == nil || store.isLoading)
            .opacity(URL(string: manifestURLText) == nil ? 0.5 : 1)
            Text("Only add sources you have the legal right to use. Trove doesn't provide, host or endorse any source or content.")
                .font(Theme.Font.ui(21)).foregroundStyle(Theme.slate)
        }
    }

    // tvOS has no system pasteboard, so bulk import fetches a hosted JSON array of manifest URLs.
    // Some add-on addresses embed private keys: host the file only on a network you trust.
    private var bulk: some View {
        VStack(alignment: .leading, spacing: 20) {
            label("List URL", "A JSON array of manifest URLs. Some addresses contain private keys, so host the file only on a network you trust.")
            TroveField(placeholder: "https://…/addons.json", text: $importURLText, icon: "list.bullet")
            if let importStatus { Text(importStatus).font(Theme.Font.ui(22)).foregroundStyle(Theme.mist) }
            Button {
                Task {
                    guard let listURL = URL(string: importURLText) else { return }
                    do {
                        let (data, _) = try await URLSession.shared.data(from: listURL)
                        let urls = try JSONDecoder().decode([String].self, from: data).compactMap(URL.init(string:))
                        importStatus = "Importing \(urls.count) add-on(s)…"
                        await store.importTransportURLs(urls)
                        if store.lastError == nil { dismiss() }
                    } catch {
                        importStatus = "Couldn't load that list: \(error.localizedDescription)"
                    }
                }
            } label: { Label("Import all", systemImage: "square.and.arrow.down") }
            .buttonStyle(EmberPill()).focusEffectDisabled()
            .disabled(URL(string: importURLText) == nil || store.isLoading)
            .opacity(URL(string: importURLText) == nil ? 0.5 : 1)
        }
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(Theme.Font.ui(19, .bold)).tracking(3.8).foregroundStyle(Theme.slate)
            Text(detail).font(Theme.Font.ui(22)).foregroundStyle(Theme.ash)
        }
    }
}
