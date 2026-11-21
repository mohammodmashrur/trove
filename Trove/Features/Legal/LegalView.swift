import SwiftUI

/// Terms, privacy policy and open-source credits, readable on the TV. Left: the documents; right: the text, which scrolls
/// as you move down (each paragraph is focusable so the remote can step through it).
struct LegalView: View {
    var onDismiss: () -> Void = {}
    @State private var selection: Doc

    init(initial: Doc = .terms, onDismiss: @escaping () -> Void = {}) {
        self.onDismiss = onDismiss
        _selection = State(initialValue: initial)
    }

    enum Doc: String, CaseIterable, Identifiable {
        case terms = "Terms of Use", privacy = "Privacy Policy", licences = "Licences & credits", licenceTexts = "Licence texts"
        var id: String { rawValue }
        var sections: [LegalSection] {
            switch self { case .terms: LegalContent.terms; case .privacy: LegalContent.privacy; case .licences: LegalContent.licences
            case .licenceTexts: LegalContent.licenceTexts }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 64) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Legal").font(Theme.Font.display(56)).foregroundStyle(Theme.bone)
                ForEach(Doc.allCases) { d in
                    PanelRow { selection = d } content: {
                        HStack {
                            Text(d.rawValue).font(Theme.Font.ui(27, .semibold)).foregroundStyle(Theme.bone)
                            Spacer()
                            if selection == d { Image(systemName: "checkmark").foregroundStyle(Theme.emberText) }
                        }
                    }
                }
                Spacer()
                Text("Trove is independent and not affiliated with Stremio, TMDB, IMDb, Kitsu or Apple.")
                    .font(Theme.Font.ui(21)).foregroundStyle(Theme.slate)
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")  ·  Terms \(LegalInfo.version)")
                    .font(Theme.Font.ui(19)).foregroundStyle(Theme.slate).monospacedDigit()
            }
            .frame(width: 560)
            .focusSection()

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text(selection.rawValue).font(Theme.Font.display(44)).foregroundStyle(Theme.bone)
                    ForEach(selection.sections) { s in
                        LegalBlock(section: s)
                    }
                }
                .padding(.vertical, 8).padding(.horizontal, 6)
            }
            .focusSection()
        }
        .padding(.horizontal, Theme.Spacing.edgePadding).padding(.vertical, 56)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .troveAtmosphere(0.3)
        .onExitCommand(perform: onDismiss)
    }
}

/// One paragraph. Focusable so the remote can move through a long document; shows a soft highlight while focused.
private struct LegalBlock: View {
    let section: LegalSection
    @Environment(\.accent) private var accent
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.heading).font(Theme.Font.ui(28, .bold)).foregroundStyle(focused ? Theme.bone : Theme.mist)
            Text(section.body).font(Theme.Font.ui(25)).foregroundStyle(Theme.mist).lineSpacing(7)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(focused ? Theme.glassLift : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(accent.opacity(focused ? 0.8 : 0), lineWidth: 3))
        .focusable().focused($focused)
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// The first thing a new viewer sees (and again whenever the terms change): agree to the terms to begin, with the
/// documents one press away.
struct TermsAcceptanceView: View {
    let onAccept: () -> Void
    @State private var reading: LegalView.Doc?

    var body: some View {
        ZStack {
            Theme.pitch.ignoresSafeArea()
            TreasureGlow(intensity: 0.2).ignoresSafeArea()
            VStack(spacing: 40) {
                TroveWordmark(size: 110)
                Text("To begin, please agree to our Terms of Use and Privacy Policy.")
                    .font(Theme.Font.ui(32)).foregroundStyle(Theme.mist).multilineTextAlignment(.center).frame(maxWidth: 980)
                Button { onAccept() } label: { Label("Agree and continue", systemImage: "checkmark") }
                    .buttonStyle(EmberPill()).focusEffectDisabled()
                HStack(spacing: 22) {
                    Button { reading = .terms } label: { Text("Terms of Use") }
                        .buttonStyle(GlassPill()).focusEffectDisabled()
                    Button { reading = .privacy } label: { Text("Privacy Policy") }
                        .buttonStyle(GlassPill()).focusEffectDisabled()
                }
            }
            .padding(.horizontal, Theme.Spacing.edgePadding)
        }
        .fullScreenCover(item: $reading) { doc in LegalView(initial: doc, onDismiss: { reading = nil }) }
    }
}
