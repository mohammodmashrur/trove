import SwiftUI

enum LegalDoc: String, CaseIterable, Identifiable {
    case terms = "Terms of Use", privacy = "Privacy Policy", licences = "Licences & credits", licenceTexts = "Licence texts"
    var id: String { rawValue }
    var sections: [LegalSection] {
        switch self {
        case .terms: LegalContent.terms
        case .privacy: LegalContent.privacy
        case .licences: LegalContent.licences
        case .licenceTexts: LegalContent.licenceTexts
        }
    }
}

/// One legal document, scrolling.
struct LegalDocScreen: View {
    let doc: LegalDoc

    var body: some View {
        ScrollView {
            // Lazy: the licence texts are long.
            LazyVStack(alignment: .leading, spacing: 24) {
                ForEach(doc.sections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.heading).font(Theme.Font.ui(16, .bold)).foregroundStyle(Theme.bone)
                        Text(section.body).font(Theme.Font.ui(14)).foregroundStyle(Theme.mist).lineSpacing(4)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Layout.margin)
        }
        .background(Theme.pitch)
        .navigationTitle(doc.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The first thing a new viewer sees, and again whenever the terms change.
struct TermsScreen: View {
    let onAccept: () -> Void
    @State private var reading: LegalDoc?

    var body: some View {
        ZStack {
            Theme.pitch.ignoresSafeArea()
            TreasureGlow(intensity: 0.3).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                TroveWordmark(size: 64)
                Text("To begin, please agree to our Terms of Use and Privacy Policy.")
                    .font(Theme.Font.ui(16)).foregroundStyle(Theme.mist).multilineTextAlignment(.center)
                Spacer()
                HStack(spacing: 24) {
                    Button("Terms of Use") { reading = .terms }
                    Button("Privacy Policy") { reading = .privacy }
                }
                .font(Theme.Font.ui(14, .semibold)).foregroundStyle(Theme.bone).frame(minHeight: 44)
                Button("Agree and continue", action: onAccept).buttonStyle(CapsuleButtonStyle())
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .sheet(item: $reading) { doc in
            NavigationStack {
                LegalDocScreen(doc: doc)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reading = nil } } }
            }
        }
    }
}
