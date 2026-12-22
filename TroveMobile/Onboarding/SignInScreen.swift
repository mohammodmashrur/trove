import SwiftUI

/// Sign in with Stremio (on Stremio's own page), or skip and start with the public catalogues.
struct SignInScreen: View {
    let account: AccountStore
    let addonStore: AddonStore
    let onFinished: () -> Void

    @Environment(AddonSync.self) private var addonSync
    @State private var phase: Phase = .intro
    @State private var web = StremioWebSignIn()
    /// Set by the button, so a pairing started elsewhere never opens the sheet on its own.
    @State private var wantsSheet = false
    @State private var sheetProblem: String?
    @State private var closeTask: Task<Void, Never>?
    @State private var welcomeName = ""

    private enum Phase: Equatable { case intro, bringing, askAddons, addingAddons, addonsFailed, done }

    private var isWaiting: Bool {
        if wantsSheet, case .linking = account.status { return true }
        return wantsSheet && account.lastError == nil && !account.isSignedIn
    }

    var body: some View {
        ZStack {
            Theme.pitch.ignoresSafeArea()
            switch phase {
            case .intro: intro
            case .bringing: progress("Signed in. Bringing your things over…")
            case .askAddons: askAddons
            case .addingAddons: progress("Bringing your add-ons over…")
            case .addonsFailed: addonsFailed
            case .done: done
            }
        }
        .animation(.easeInOut(duration: 0.3), value: phase)
        .sensoryFeedback(.success, trigger: phase) { _, new in new == .done }
        .task { if account.isSignedIn { phase = .bringing } }
        .onChange(of: account.status) { _, status in statusChanged(status) }
        .onChange(of: account.lastError) { _, error in
            guard error != nil else { return }
            web.close()
            wantsSheet = false
        }
        .onDisappear { closeTask?.cancel(); web.close() }
    }

    // MARK: Signing in

    private func signIn() {
        sheetProblem = nil
        closeTask?.cancel()
        wantsSheet = true
        account.beginLinkSignIn()
    }

    private func statusChanged(_ status: AccountStore.Status) {
        switch status {
        case .linking(_, let address):
            guard wantsSheet, !web.isOpen else { return }
            guard let url = URL(string: address), url.scheme == "https",
                  web.open(url, onUserClose: sheetClosed) else {
                account.cancelLinkSignIn()
                wantsSheet = false
                sheetProblem = "Couldn't open Stremio's sign-in page. Please try again."
                return
            }
        case .signedIn:
            guard phase == .intro else { return }
            closeTask?.cancel()
            web.close()
            wantsSheet = false
            phase = .bringing
        case .signedOut:
            break
        }
    }

    /// Closing the sheet right after approving can beat the next poll, so keep listening briefly before giving up.
    private func sheetClosed() {
        closeTask?.cancel()
        closeTask = Task {
            try? await Task.sleep(for: .seconds(4))
            // `cancelLinkSignIn` signs out unconditionally, so never call it once the key has arrived.
            guard !Task.isCancelled, !account.isSignedIn else { return }
            account.cancelLinkSignIn()
            wantsSheet = false
        }
    }

    private func skip() {
        closeTask?.cancel()
        web.close()
        wantsSheet = false
        if !account.isSignedIn { account.cancelLinkSignIn() }
        onFinished()
    }

    // MARK: Screens

    private var intro: some View {
        ZStack(alignment: .bottom) {
            PosterWall()
            LinearGradient(stops: [.init(color: Theme.pitch.opacity(0.15), location: 0),
                                   .init(color: Theme.pitch.opacity(0.75), location: 0.46),
                                   .init(color: Theme.pitch, location: 0.66)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 8) {
                TroveWordmark(size: 64)
                Text("Your library and watch progress,\nnow in your pocket.")
                    .font(Theme.Font.ui(16)).foregroundStyle(Theme.mist).multilineTextAlignment(.center)
                    .padding(.top, 8).padding(.bottom, 24)
                if let problem = account.lastError ?? sheetProblem {
                    Text(problem).font(Theme.Font.ui(14)).foregroundStyle(Theme.emberText)
                        .multilineTextAlignment(.center).padding(.bottom, 8)
                }
                Button(action: signIn) {
                    if isWaiting {
                        HStack(spacing: 8) { ProgressView().tint(Theme.pitch); Text("Waiting for approval") }
                    } else {
                        Text(account.lastError == nil && sheetProblem == nil ? "Sign in with Stremio" : "Try again")
                    }
                }
                .buttonStyle(CapsuleButtonStyle(accent: true))
                .disabled(web.isOpen)
                Button("Skip for now", action: skip)
                    .font(Theme.Font.ui(16, .semibold)).foregroundStyle(Theme.mist)
                    .frame(maxWidth: .infinity, minHeight: 48)
                Text("You sign in on Stremio's own page.\nTrove never sees your password.")
                    .font(Theme.Font.ui(12)).foregroundStyle(Theme.slate).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24).padding(.bottom, 8)
        }
    }

    private func progress(_ message: String) -> some View {
        VStack(spacing: 16) {
            TroveLoader(size: 72)
            Text(message).font(Theme.Font.ui(16, .semibold)).foregroundStyle(Theme.bone).multilineTextAlignment(.center)
        }
        .padding(32)
        .task {
            guard phase == .bringing else { return }
            await account.refreshUser()
            welcomeName = AccountStore.displayName(fromEmail: account.userEmail)
            phase = Features.customAddons && !Features.accountAddonSync ? .askAddons : .done
        }
    }

    private var askAddons: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "puzzlepiece.extension.fill").font(.system(size: 48)).foregroundStyle(Theme.ember)
            Text("Bring your add-ons too?").font(Theme.Font.display(28)).foregroundStyle(Theme.bone)
                .multilineTextAlignment(.center)
            Text("This copies the source list from your Stremio account to this iPhone and keeps it up to date. Only use sources you have the right to use. You can change this in Settings.")
                .font(Theme.Font.ui(14)).foregroundStyle(Theme.ash).multilineTextAlignment(.center)
            Spacer()
            Button("Bring my add-ons") { Task { await bringAddons() } }.buttonStyle(CapsuleButtonStyle(accent: true))
            Button("Not now") { phase = .done }
                .font(Theme.Font.ui(16, .semibold)).foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(.horizontal, 24).padding(.bottom, 8)
    }

    private var addonsFailed: some View {
        VStack(spacing: 16) {
            EmptyState(icon: "wifi.exclamationmark", title: "Couldn't fetch your add-ons",
                       message: "Check your connection and try again.")
            Button("Try again") { Task { await bringAddons() } }.buttonStyle(CapsuleButtonStyle(accent: true))
            Button("Carry on without them") { phase = .done }
                .font(Theme.Font.ui(16, .semibold)).foregroundStyle(Theme.mist)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(.horizontal, 24).padding(.bottom, 8)
    }

    private func bringAddons() async {
        UserDefaults.standard.set(true, forKey: Features.addonSyncKey)
        phase = .addingAddons
        await addonSync.pull()
        phase = addonSync.lastError == nil ? .done : .addonsFailed
    }

    private var done: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(Theme.ember)
            Text(welcomeName.isEmpty ? "You're in" : "Welcome, \(welcomeName)")
                .font(Theme.Font.display(32)).foregroundStyle(Theme.bone).multilineTextAlignment(.center)
        }
        .padding(32)
        .task {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }
}

/// The tilted wall of posters behind the sign-in button. Decorative.
private struct PosterWall: View {
    private static let ids = ["tt15239678", "tt11280740", "tt0816692", "tt14452776", "tt2788316",
                              "tt11126994", "tt9362722", "tt0903747", "tt3581920"]

    var body: some View {
        GeometryReader { geo in
            let width = (geo.size.width + 60 - 2 * Layout.gap) / 3
            HStack(alignment: .top, spacing: Layout.gap) {
                ForEach(0..<3, id: \.self) { column in
                    VStack(spacing: Layout.gap) {
                        ForEach(0..<3, id: \.self) { row in poster(Self.ids[row * 3 + column], width: width) }
                    }
                    .padding(.top, column == 1 ? 48 : 0)
                }
            }
            .frame(width: geo.size.width + 60)
            .rotationEffect(.degrees(-8))
            .offset(x: -30, y: -40)
            .opacity(0.75)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func poster(_ id: String, width: CGFloat) -> some View {
        CachedImage(url: URL(string: "https://images.metahub.space/poster/medium/\(id)/img"), maxPixel: 500) { Theme.surface }
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius))
    }
}
