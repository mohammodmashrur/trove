import SwiftUI

/// First run, on one screen: brand and three steps on the left, a live QR on the right. Pairing starts
/// as soon as the screen appears, so signing in is: scan, approve. After approval the add-ons, library
/// and progress come across and Home opens by itself. "Skip for now" starts with Cinemeta instead.
struct SetupView: View {
    let account: AccountStore
    let addonStore: AddonStore
    let onFinished: () -> Void

    private enum Phase { case pairing, syncing, done }
    @State private var phase: Phase = .pairing
    @State private var syncedCount = 0
    @State private var welcomeName = ""
    @State private var pop = false

    var body: some View {
        ZStack {
            Theme.pitch.ignoresSafeArea()
            TreasureGlow(intensity: 0.24).ignoresSafeArea()
            switch phase {
            case .pairing: pairing
            case .syncing: syncing
            case .done: done
            }
        }
        .foregroundStyle(Theme.bone)
        .animation(.easeInOut(duration: 0.4), value: phase)
        .task {
            // Show the code immediately (the launch animation is still playing over this screen).
            if case .signedOut = account.status { account.beginLinkSignIn() }
        }
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn { phase = .syncing }
        }
    }

    // MARK: Pairing

    private var pairing: some View {
        HStack(alignment: .center, spacing: 130) {
            VStack(alignment: .leading, spacing: 36) {
                TroveWordmark(size: 132)
                Text("Your watchlist and progress, on Apple TV.")
                    .font(Theme.Font.ui(34, .medium)).foregroundStyle(Theme.mist)
                VStack(alignment: .leading, spacing: 22) {
                    step(1, "Scan the code with your phone")
                    step(2, "Approve this Apple TV in Stremio")
                    step(3, "Your library and watch progress come along")
                }
                .padding(.top, 6)
            }
            .frame(width: 760, alignment: .leading)

            VStack(spacing: 28) {
                qrCard
                statusLine
                Button("Skip for now", action: onFinished)
                    .buttonStyle(GlassPill()).focusEffectDisabled()
            }
            .frame(width: 480)
        }
        .padding(.horizontal, Theme.Spacing.edgePadding)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(spacing: 20) {
            Text("\(n)").font(Theme.Font.display(26)).foregroundStyle(Theme.pitch)
                .frame(width: 48, height: 48).background(Circle().fill(Theme.ember))
            Text(text).font(Theme.Font.ui(29)).foregroundStyle(Theme.bone)
        }
    }

    @ViewBuilder private var qrCard: some View {
        switch account.status {
        case .linking(let code, let url):
            VStack(spacing: 22) {
                QRCodeView(content: url)
                    .frame(width: 330, height: 330)
                    .padding(22).background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 30))
                    .shadow(color: .black.opacity(0.45), radius: 40, y: 18)
                VStack(spacing: 6) {
                    Text(url.replacingOccurrences(of: "https://", with: "")).font(Theme.Font.ui(26, .semibold)).foregroundStyle(Theme.emberText)
                    Text(code).font(Theme.Font.display(54)).tracking(14).monospacedDigit().foregroundStyle(Theme.bone)
                }
            }
        default:
            // Waiting for the code to be created, or it failed (offline, expired).
            VStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 30).fill(Theme.glass.opacity(0.6))
                    .frame(width: 374, height: 374)
                    .overlay {
                        if account.lastError == nil { ProgressView().scaleEffect(1.6).tint(Theme.ember) }
                        else { Image(systemName: "wifi.exclamationmark").font(.system(size: 70, weight: .light)).foregroundStyle(Theme.slate) }
                    }
                if let e = account.lastError {
                    Text(e).font(Theme.Font.ui(23)).foregroundStyle(Theme.emberText).multilineTextAlignment(.center)
                    Button("Try again") { account.beginLinkSignIn() }.buttonStyle(EmberPill()).focusEffectDisabled()
                }
            }
        }
    }

    @ViewBuilder private var statusLine: some View {
        if case .linking = account.status {
            HStack(spacing: 14) {
                ProgressView().tint(Theme.ember)
                Text("Waiting for approval").font(Theme.Font.ui(25)).foregroundStyle(Theme.ash)
            }
        }
    }

    // MARK: Syncing and done

    private var syncing: some View {
        VStack(spacing: 26) {
            TroveLoader(size: 96)
            Text("Signed in. Bringing your things over…").font(Theme.Font.ui(32, .semibold))
            Text("Library and watch progress").font(Theme.Font.ui(24)).foregroundStyle(Theme.ash)
        }
        .task {
            await account.refreshUser()
            welcomeName = AccountStore.displayName(fromEmail: account.userEmail)
            if Features.accountAddonSync, let synced = try? await account.syncAddons() {
                addonStore.mergeSynced(synced)
                syncedCount = synced.count
            }
            phase = .done
        }
    }

    private var done: some View {
        VStack(spacing: 22) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 84)).foregroundStyle(Theme.ember)
                .scaleEffect(pop ? 1 : 0.2).rotationEffect(.degrees(pop ? 0 : -25))
                .symbolEffect(.bounce, value: pop)
                .onAppear { withAnimation(.spring(response: 0.55, dampingFraction: 0.45)) { pop = true } }
            Text(welcomeName.isEmpty ? "You're in" : "Welcome, \(welcomeName)").font(Theme.Font.display(68))
            Text(syncedCount > 0 ? "Brought over \(syncedCount) add-ons from your account." : "Your library and watch progress are in sync.")
                .font(Theme.Font.ui(28)).foregroundStyle(Theme.mist).multilineTextAlignment(.center).frame(maxWidth: 900)
        }
        .task {
            try? await Task.sleep(for: .seconds(2.2))   // long enough to read, then Home opens by itself
            onFinished()
        }
    }
}
