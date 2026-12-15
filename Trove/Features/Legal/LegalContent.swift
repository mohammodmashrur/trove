import Foundation

/// Who the legal text speaks for. Generated copy: edit Scripts/generate-legal.py, not this file's text.
enum LegalInfo {
    /// The person who publishes Trove (an individual in New South Wales).
    static let operatorName = "Golam Mashrur"
    /// An ABN, shown beside the name when set. Optional for a free app; add one if you register for it.
    static let abn = ""
    /// Where rights holders and users can write. Must be a monitored address.
    static let contactEmail = "github.com/mohammodmashrur/trove/issues"
    /// Where the policies are published, for App Store Connect and for readers outside the app.
    static let privacyURL = "https://mohammodmashrur.github.io/trove/privacy.html"
    static let termsURL = "https://mohammodmashrur.github.io/trove/terms.html"
    /// Bump when the terms change: everyone is asked to accept again.
    static let version = "2026-11-22b"
    /// Name with an ABN when there is one.
    static var operatorLine: String { abn.isEmpty ? operatorName : "\(operatorName) (ABN \(abn))" }
}

struct LegalSection: Identifiable {
    let id = UUID()
    let heading: String
    let body: String
    init(_ heading: String, _ body: String) { self.heading = heading; self.body = body }
}

/// The in-app legal text (also published on the web and in docs/legal). Drafted for review by a lawyer before public release.
enum LegalContent {
    static let terms: [LegalSection] = [
        LegalSection("About these terms", "These terms apply to your use of Trove, an app for Apple TV. By tapping \"Agree and continue\" or by using Trove you accept them. If you don't agree, please don't use Trove."),
        LegalSection("What Trove is", "Trove is a media player and library organiser. It shows information about films and series (titles, artwork, cast, ratings) taken from public catalogues, suggests titles based on what you watch and save, keeps your watchlist and watch progress, and can play video from sources. Trove does not host, store, sell or supply video. It lists and suggests titles; whether a title is available to you, and whether you may lawfully watch it, depends on the sources you use and the laws that apply to you. Trove includes no video sources of its own."),
        LegalSection("Your responsibility", "You are solely responsible for what you watch with Trove. You must only access, stream or download content that you have the legal right to access, and you must comply with copyright and other laws that apply to you. You must not use Trove to infringe anyone's intellectual property rights, to bypass access controls, or to do anything unlawful."),
        LegalSection("Sources and third-party services", "Trove can play video from sources that you choose to add (\"Add your own source\"), and it retrieves information from third-party services such as Cinemeta, a TMDB-based add-on, Metahub, Kitsu and an IMDb catalogue add-on. We do not operate, control, verify or endorse these services or any source you add, and we are not responsible for their content, availability, accuracy, legality or terms. Only add sources you have the right to use."),
        LegalSection("No affiliation", "Trove is an independent app. It is not affiliated with, endorsed by or sponsored by Stremio, TMDB, IMDb, Kitsu, Apple or any content owner. All names and trademarks belong to their owners. Signing in to a Stremio account is optional and uses Stremio's own service under Stremio's own terms."),
        LegalSection("Rights holders", "Trove does not host content and cannot remove content from third-party sources. If you believe content reachable through a source infringes your rights, please contact the operator of that source or its host. You can also contact us by opening an issue at \(LegalInfo.contactEmail) (or through GitHub's own takedown process) with the title and details. We will consider your request and respond where we reasonably can, for example in a later update of the app."),
        LegalSection("Acceptable use", "Don't misuse Trove: don't try to disrupt it or the services it relies on, reverse engineer it beyond what the law allows, use it to harass or harm others, or use it in a way that breaks the law or these terms."),
        LegalSection("Free service and no warranty", "Trove is provided free, \"as is\" and \"as available\". To the extent the law allows, we make no promise that Trove or any third-party service will work, be accurate, be uninterrupted or be suitable for your purpose."),
        LegalSection("Australian Consumer Law", "Nothing in these terms excludes, restricts or modifies any right or remedy you have under the Australian Consumer Law or any other law that cannot be excluded."),
        LegalSection("Limits on our liability", "To the extent the law allows, we are not liable for any loss or damage arising from: third-party services, sources or content; content you choose to access or how you use it; unlawful use of Trove by you or anyone else; interruption or loss of data; or any indirect or consequential loss. To the extent the law allows, you agree to compensate us for loss we suffer because you breached these terms or used Trove unlawfully."),
        LegalSection("Changes", "We may update Trove and these terms. If the terms change in a material way we will ask you to accept them again before you continue using Trove."),
        LegalSection("Governing law", "These terms are governed by the laws of New South Wales, Australia. The courts of New South Wales have non-exclusive jurisdiction."),
        LegalSection("Contact", "Questions about these terms: open an issue at \(LegalInfo.contactEmail)")
    ]

    static let privacy: [LegalSection] = [
        LegalSection("Summary", "Trove has no accounts of its own, no analytics, no advertising and no tracking, and we do not receive your library or watch history. Everything Trove keeps about you stays on your Apple TV, except what it sends to the third-party services described below. Trove is distributed as open-source software and has no crash reporting."),
        LegalSection("Who we are", "Trove is operated by \(LegalInfo.operatorLine), an individual based in New South Wales, Australia. In this policy \"we\" means the operator. Contact: \(LegalInfo.contactEmail)."),
        LegalSection("What stays on your device", "Your saved titles, watch progress, recent choices, name, avatar, preferences, any sources you add, and your Stremio sign-in key. The sign-in key and the addresses of any sources you add are kept in the Apple TV Keychain. We cannot see any of it. Use \"Sign out\" to remove the sign-in key, and remove a source to remove its address. Deleting the app removes the rest."),
        LegalSection("What your device sends to others", "To work, Trove contacts other services directly from your Apple TV: public catalogue and metadata services (Cinemeta, a TMDB-based add-on at tmdb.elfhosted.com, Metahub, Kitsu, an IMDb catalogue add-on) and the image hosts they point to; and any source you add. To suggest titles and find new episodes, Trove sends these services identifiers of titles in your library and watch history (for example to look up genres and episode lists). They receive your IP address and those identifiers, and handle them under their own policies. We do not receive them."),
        LegalSection("Stremio account (optional)", "If you sign in to Stremio, Trove reads your library and watch progress from Stremio's servers using the sign-in key, and fetches your account email address to show your name. By default Trove only reads your account. If you turn on \"Save changes to Stremio\" in Settings > Advanced, the titles you add or remove and your watch progress are written back to your Stremio account so they appear on your other Stremio apps. If you turn on \"Sync sources with Stremio\", your source list is read too (and written back when \"Save changes to Stremio\" is also on). That data is held by Stremio under Stremio's policy. Signing out deletes the key from your Apple TV. You can delete your Stremio account with Stremio."),
        LegalSection("On-device processing", "Trove analyses artwork on your device (for example to find faces so text doesn't cover them). The images and results are not uploaded."),
        LegalSection("Children", "Trove is not directed at children under 13 and does not knowingly collect information from them."),
        LegalSection("Your choices and access", "We hold no personal information about you, so there is nothing for us to access or delete. You can remove local data by deleting the app and your synced data through Stremio."),
        LegalSection("Complaints", "Contact us by opening an issue at \(LegalInfo.contactEmail). If you are in Australia and are not satisfied, you can complain to the Office of the Australian Information Commissioner (oaic.gov.au)."),
        LegalSection("Changes", "We will update this policy if the app's handling of information changes and ask you to accept new terms where required.")
    ]

    static let licences: [LegalSection] = [
        LegalSection("Trove", "Trove is © \(LegalInfo.operatorLine). It is built with the open-source software below. The full licence texts are in \"Licence texts\"."),
        LegalSection("AetherEngine (LGPL-3.0 with App Store exception)", "Video playback engine, © 2026 Vincent Herbst. Licensed under the GNU Lesser General Public License v3 with an additional permission for distribution through app stores. That additional permission applies to AetherEngine only. Source: github.com/superuser404notfound/AetherEngine"),
        LegalSection("FFmpeg (LGPL-2.1-or-later)", "Decoding libraries (libavcodec, libavformat, libavutil, libswresample, libswscale, libavfilter) from the FFmpeg project, built by FFmpegBuild without --enable-gpl and without --enable-version3, and shipped as separate dynamic frameworks. The FFmpeg sources carry a small set of local patches, published with the build scripts at github.com/superuser404notfound/FFmpegBuild, together with the exact build configuration. FFmpeg source: ffmpeg.org. Included components: dav1d (BSD-2-Clause), zimg (WTFPL), libzvbi (LGPL-2.0-or-later conveyed under LGPL-2.1, with ure.c under MIT)."),
        LegalSection("LibDovi and LibTrueHD (MIT; includes Apache-2.0 code)", "Dolby Vision metadata and TrueHD/Atmos decoding. Includes the truehdd project (Apache License 2.0), © Rainbaby and contributors. Sources: github.com/superuser404notfound/LibDovi and github.com/superuser404notfound/LibTrueHD. Their NOTICE is reproduced in the licence texts."),
        LegalSection("SMBClient (MIT)", "SMB network client, © 2024 Kishikawa Katsumi. Source: github.com/kishikawakatsumi/SMBClient"),
        LegalSection("Fonts (SIL Open Font License 1.1)", "Bricolage Grotesque, © 2022 The Bricolage Grotesque Project Authors (github.com/ateliertriay/bricolage), and Inter, © 2016 The Inter Project Authors (github.com/rsms/inter)."),
        LegalSection("TMDB", "This product uses the TMDB API but is not endorsed or certified by TMDB. Film and series information and images may come from TMDB, Cinemeta, IMDb catalogue data, Kitsu and Metahub through public add-ons."),
        LegalSection("Your rights under the LGPL", "You may replace the LGPL-licensed libraries and relink or re-sign the app in accordance with their licences. The complete corresponding source for these libraries is available at the addresses above.")
    ]

    /// Full licence texts shipped inside the app (Resources/Licenses), split into paragraphs-sized blocks so the remote can scroll them.
    static var licenceTexts: [LegalSection] {
        // The licence files are copied into the app's resources root; pick them out by name.
        let marks = ["LGPL", "MIT", "BSD", "WTFPL", "Apache", "NOTICE", "OFL", "BUILD-INFO"]
        let files = (Bundle.main.urls(forResourcesWithExtension: "txt", subdirectory: nil) ?? [])
            .filter { f in marks.contains { f.lastPathComponent.contains($0) } }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var out: [LegalSection] = []
        for f in files {
            guard let text = try? String(contentsOf: f, encoding: .utf8) else { continue }
            let name = f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ")
            var chunk = "", n = 1
            for para in text.components(separatedBy: "\n\n") {
                if chunk.count + para.count > 1800, !chunk.isEmpty { out.append(LegalSection(n == 1 ? name : "\(name) (\(n))", chunk)); chunk = ""; n += 1 }
                chunk += (chunk.isEmpty ? "" : "\n\n") + para
            }
            if !chunk.isEmpty { out.append(LegalSection(n == 1 ? name : "\(name) (\(n))", chunk)) }
        }
        return out
    }
}
