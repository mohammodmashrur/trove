import SwiftUI

/// Install one add-on from its manifest address.
struct AddSourceSheet: View {
    let store: AddonStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var problem: String?

    /// Stremio's "stremio://" links are the same addresses over https.
    private var url: URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("stremio://") { text = "https://" + text.dropFirst("stremio://".count) }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…/manifest.json", text: $address)
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.go).onSubmit(install)
                    PasteButton(payloadType: String.self) { strings in
                        if let first = strings.first { Task { @MainActor in address = first } }
                    }
                } header: {
                    Text("Manifest address")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let problem { Text(problem).foregroundStyle(Theme.emberText) }
                        Text("Only add sources you have the legal right to use. Trove doesn't provide, host or endorse any source or content.")
                    }
                }
            }
            .navigationTitle("Add a source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if store.isLoading { ProgressView() } else { Button("Install", action: install).disabled(url == nil) }
                }
            }
        }
        #if DEBUG
        // TROVE_DEBUG_ADDON_URL=<manifest url> fills the field.
        .task { if let u = ProcessInfo.processInfo.environment["TROVE_DEBUG_ADDON_URL"] { address = u } }
        #endif
    }

    private func install() {
        guard let url, !store.isLoading else { return }
        problem = nil
        Task {
            await store.addAddon(transportUrl: url)
            if let error = store.lastError {
                // The shared store words this for the TV.
                problem = error.replacingOccurrences(of: "Apple TV", with: "iPhone")
            } else {
                dismiss()
            }
        }
    }
}
