# Third-party notices

Trove's own source code is MIT-licensed (see `LICENSE`). It links third-party libraries under their own licences:

| Component | Licence | Notes |
|---|---|---|
| [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.70.0 | LGPL-3.0 with an additional permission | Playback engine. Fetched as a Swift package at the exact version pinned in `Vendor/AetherEngineKit/Package.swift`. |
| FFmpeg (via FFmpegBuild) | LGPL-2.1 | Shipped as dynamic frameworks, built without GPL or version3 options. |
| dav1d, zimg, libzvbi, LibDovi, LibTrueHD, SMBClient | BSD / MIT / LGPL / Apache-2.0 | See the licence texts bundled in the app (Settings > Legal, privacy & licences) and in `Trove/Resources/Licenses/`. |
| Fonts | SIL OFL 1.1 | `Trove/Resources/Licenses/Fonts-SIL-OFL-1.1.txt` |

**LGPL and relinking.** The LGPL libraries are separate packages and frameworks. You can rebuild Trove against a modified copy of any of them: change the package version or point `Vendor/AetherEngineKit/Package.swift` at your own checkout, regenerate the project with `xcodegen generate`, and build. The complete corresponding source of each library is at the upstream links above.

Trove is not affiliated with Stremio, TMDB, IMDb, Kitsu, Apple or any content owner. All names and trademarks belong to their owners.
