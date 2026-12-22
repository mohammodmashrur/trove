<div align="center">

# Trove

**A native library and player for Apple TV and iPhone.**
Your watchlist and progress, a fast cinematic home screen, and a playback engine built for home-theatre formats.

![tvOS 18+](https://img.shields.io/badge/tvOS-18%2B-black) ![iOS 18+](https://img.shields.io/badge/iOS-18%2B-black) ![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![Licence MIT](https://img.shields.io/badge/licence-MIT-blue)

<img src="docs/images/02-signin.png" width="820" alt="Trove sign-in screen with a QR code">

</div>

> [!IMPORTANT]
> **Trove includes no video sources and no content.** It is a player and library organiser. Out of the box it shows catalogue information (titles, artwork, ratings) and plays nothing. You are solely responsible for what you add to it and for complying with the law where you live. See [Disclaimer](#disclaimer).

## Features

- **Home built for the couch.** Tonight, Movies, Series and Anime tabs, a hero carousel with artwork-aware colour, Continue watching, and a New episodes row.
- **Search, library and title pages** with seasons, episodes and per-title progress. The library sorts by recently added, A-Z or newest first.
- **Stremio account sign-in by QR code**, no typing on the remote. By default Trove only **reads** your library, progress and add-on list; writing changes back to your account is opt-in (Settings > Advanced).
- **Add-on support.** Cinemeta is built in for catalogue data. Anything else is added by you.
- **Profiles.** Separate history, library and recommendations for each person on a device. One primary profile syncs with Stremio.
- **Native player** powered by [AetherEngine](https://github.com/superuser404notfound/AetherEngine): HDR and Dolby Vision, plus TrueHD/Atmos and DTS:X audio where your hardware supports them, subtitles, and an audio and subtitle track picker.
- **Skip intro and skip recap**, read from the chapters a file already carries. No network call, and nothing about what you watch leaves the device. Files without named chapters show no button.
- **Binge-ready.** The Up next card rides out the credits showing the real time left, hands over when the episode actually ends, and has the following episode's sources ready before it does.
- **Private by design.** No accounts of its own, no analytics, no ads, no tracking. Your sign-in key lives in the Apple Keychain.

<div align="center">
<img src="docs/images/03-settings.png" width="400" alt="Add-ons and account screen"> <img src="docs/images/04-legal.png" width="400" alt="Legal, privacy and licences screen">
</div>

## Install

Trove is not on the App Store, so you install it on your own Apple TV yourself. Pick one route. You need an Apple TV 4K or HD running **tvOS 18 or later**, and it must be on the **same Wi-Fi network** as your computer.

### Step 0: pair your Apple TV with your computer (both routes)

1. On the Apple TV: **Settings > Remotes and Devices > Remote App and Devices** and leave it open.
2. On a **Mac**: open Xcode, then **Window > Devices and Simulators > Devices**. Your Apple TV appears under *Discovered*; click **Pair** and enter the 6-digit code shown on the TV.
   On **Windows / Linux**: use the pairing steps of your sideloading tool (see Route B).

### Route A: build it yourself in Xcode (most reliable)

Needs a Mac with Xcode 16+ and any Apple ID. With a free Apple ID the app **expires after 7 days** and you reinstall it the same way.

```bash
brew install xcodegen
git clone https://github.com/mohammodmashrur/trove.git
cd trove
xcodegen generate
open Trove.xcodeproj
```

1. In Xcode, select the **Trove** project > **Trove** target > **Signing & Capabilities**.
2. Tick **Automatically manage signing**, pick your Apple ID as **Team** (add it under Xcode > Settings > Accounts if needed) and change the **Bundle Identifier** to something unique, for example `com.yourname.trove`.
3. Choose your Apple TV as the run destination (top bar) and press **Run**. Accept the developer prompt on the TV if asked (Settings > General > Device Management).

### Route B: sideload the unsigned IPA

1. Download `Trove-<version>-unsigned.ipa` and the `.sha256` file from the [latest release](../../releases/latest) and check it:
   ```bash
   shasum -a 256 -c Trove-*-unsigned.ipa.sha256
   ```
2. Open a sideloading tool that supports Apple TV (for example **Sideloadly** on Mac/Windows, or **atvloadly** on a home server). Sign in with your own Apple ID inside that tool. The tool, not Trove, handles your Apple ID.
3. Choose your paired Apple TV as the target, drag in the IPA and press **Start**. The tool re-signs the app with your certificate and installs it.
4. On the Apple TV, if prompted, trust your developer profile under **Settings > General > Device Management**.
5. Re-sign every 7 days with a free Apple ID (a paid Apple Developer account lasts a year). Free Apple IDs allow three active sideloaded apps.

> [!NOTE]
> Tool support for Apple TV changes between versions, and the author has **not verified** Route B with every tool. If it fails, use Route A.

### Updating and uninstalling

Install the new release the same way over the old one; your data stays. To remove: highlight Trove on the Apple TV Home Screen, press and hold the touchpad, and choose **Delete App**.

## Install on iPhone

You need **iOS 18 or later**. There is no tap-to-install: the IPA has to be signed with your own Apple ID.

- **Sideloading tool:** download `Trove-<version>-iOS-unsigned.ipa` from the [latest release](../../releases/latest), then install it with AltStore, SideStore or Sideloadly using your Apple ID.
- **Xcode:** follow Route A, choosing the **TroveMobile** target and your iPhone.

On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**. With a free Apple ID the app must be re-signed every 7 days.

## Using it

1. Launch Trove and agree to the Terms and Privacy Policy.
2. Optional: scan the QR code to sign in to your Stremio account, or choose **Skip for now**.
3. Sources are yours to add under **Add-ons > Add your own source**, or by turning on **Sync sources with Stremio** in Settings so your account's add-ons are copied in (and written back only if you also turn on **Save changes to Stremio**).

## Disclaimer

Trove is a general-purpose media player and library tool. It does not host, store, index, distribute or link to copyrighted content, and it is not affiliated with, endorsed by or sponsored by Stremio, Apple, TMDB, IMDb, Kitsu or any content owner or add-on author. All trademarks belong to their owners.

What you add to Trove, and what you watch with it, is your responsibility. Do not use it to access content you have no right to access. The author does not operate any add-on or source, cannot control what third-party services provide, and accepts no responsibility for how anyone uses the software.

The software is provided **"as is", without warranty of any kind** (see [LICENSE](LICENSE)). Nothing here is legal advice. Rights holders: Trove cannot remove content from third-party services; please contact the operator of the service in question. You can also write to the contact address in the [Terms](docs/legal/TERMS.md).

## Legal

- [Terms of Use](docs/legal/TERMS.md) · [Privacy Policy](docs/legal/PRIVACY.md) · [Open-source licences and credits](docs/legal/LICENCES.md)
- Trove's code is [MIT](LICENSE). Third-party components keep their own licences, including LGPL libraries; see [NOTICE.md](NOTICE.md).

## Project layout

| Path | What's there |
|---|---|
| `Trove/` | The Apple TV app, plus the models, persistence and playback code both apps share |
| `TroveMobile/` | The iPhone screens |
| `Vendor/AetherEngineKit/` | Local Swift package that pins AetherEngine (exact version) and its feature traits |
| `Scripts/generate-legal.py` | Single source for the in-app legal text and `docs/legal` |
| `project.yml` | XcodeGen project definition (the `.xcodeproj` is generated) |

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md). Security: see [SECURITY.md](SECURITY.md).
