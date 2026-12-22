# Changelog

## 1.4.0

**iPhone**
- Trove now runs on iPhone (iOS 18 or later): home, search, library, title pages, a touch player, and Stremio sign-in on Stremio's own web page with no QR code. Install it from the unsigned IPA or build it in Xcode.

**Profiles**
- Up to five profiles per device, each with its own history, library and recommendations, with a "Who's watching?" screen.
- Only the primary profile syncs library and history with Stremio, so profiles sharing one account don't mix. This choice is kept per device: make just one person primary. Profiles don't sync between devices and have no passcode.

**Look and navigation**
- Title pages and the player take their colours from the artwork, on darker pages.
- Apple TV: the sidebar pops up the selected item with its name, and there is a search bar at the top of Home.

**Recommendations**
- Suggestions and popular rows follow your taste more closely.

## 1.3.0

**Home**
- A new left navigation rail — Home, Search, Movies, TV Shows, Library, Settings and Profile — reachable with Left from anywhere on the home screen. It expands to labels on focus and sits flush to the leading edge as a translucent band over the hero, replacing the old top-right icon cluster.

**Player**
- Left and right now seek repeatedly with the controls hidden; each press compounds, so three presses is +30 seconds, and a light position readout flashes while you scan. The full transport still appears on Up/Down.

**Stremio account**
- Optional write-back. By default Trove still only reads your account. A new **Settings > Advanced** switch, **Save changes to Stremio** (off by default), writes the titles you add or remove and your watch progress back to your account so they show up in your other Stremio apps. Fields Trove doesn't model are carried through untouched, and a title you remove locally is no longer resurrected by a sync.

**Recommendations**
- Sharper suggestions: genres common to almost every title are down-weighted so "Because you watched…" follows the genres that actually distinguish your taste; a finished title no longer reappears under a different id; and each top title's own genres widen the personal pool.

## 1.2.0

**Remote and transport**
- The remote can always move through the video: left/right seeks 10 seconds with the controls hidden
  (revealing them so the time readout shows the new position), and the scrub bar is a focus target:
  left/right steps through the file, holding a direction scans, and Select plays/pauses.
- Reliable presses. tvOS 18 and later drops the first directional press routed through SwiftUI's
  focus-move handling after a view loads and whenever the direction changes; seeking and
  control-reveal now go straight through UIKit instead, so no press is lost.
- No more focus dead-ends in the transport: Down from the top buttons always reaches the scrub row,
  the 4-second auto-hide re-seats focus on the hidden-state catcher (the remote used to go dead),
  focus is never pulled off the control you are on, and repeated seeks compound from the live
  position instead of replaying a stale one.

**Home and series pages**
- The selected shelf tile is no longer cropped at the top when it lifts.
- Rows no longer lurch to the start on every focus change when moving sideways.
- A series page opens on the season you are watching, not always Season 1.

## 1.1.0

**Player**
- Back now hides the transport controls and only leaves the player on a second press. It was the other way round.
- The next episode no longer starts early. The Up next card used to appear 40 s before the end and hand over after a fixed 8 s countdown, cutting every episode about 30 s short. The card now shows the real time remaining and the change happens when playback actually ends; pausing freezes it, and "Play now" is there to skip the credits.
- Skip intro and Skip recap, read from the chapters the file itself carries. No network call and nothing is sent anywhere. Files without named chapters simply don't show the button.
- The next episode's sources and subtitles are fetched, and the file's opening bytes prewarmed, while the card is on screen, so the change is instant.
- Resuming an episode past the one-minute mark used to stop resume saves and the Up next card for the rest of that episode.
- Faster starts: Matroska font attachments are skipped (Trove draws subtitles itself and never uses them, and they are tens of megabytes on anime releases), no scrub-preview ladder is built, and segments are served while they are still being written.

**Catalogue**
- One copy of each title. The same film arrives as `tt0133093` from one catalogue and `tmdb:603` from another, and the See all grids and search weren't deduplicated at all. Catalogues also disagree about release years, so years within one of each other now count as the same title while genuine remakes stay separate.
- Row order is deterministic and moves once a day, instead of being reshuffled on every rebuild. "Popular" asked for a random page, so it was rarely the popular one.
- Trending uses the trending catalogues only; it used to merge the generic top lists and look like Popular.
- New movies and New series sit directly after Trending now.
- Critically acclaimed is ranked by rating, and unrated titles are left out of it.
- Titles with no artwork, rating, description or year are kept out of rows.

**Home and library**
- New Recently watched row, excluding anything still in Continue watching.
- The library sorts by recently added, A-Z or newest first, and remembers the choice.

**Interface**
- One set of focus timings across the app; it ran at five different durations and four springs, and the library cards visibly lagged the press.
- Reduce Motion is respected by the hero and the shelf.
- The hero no longer jolts between slides: the incoming picture used to zoom out, stop, and zoom back in against the picture underneath it.

## 1.0.0
First public release.
- Home with Tonight, Movies, Series and Anime tabs; hero carousel; Continue watching; New episodes.
- Search, library, title pages with seasons and episodes.
- Sign in to a Stremio account by QR code (read-only).
- Add-on support; Cinemeta is included, no video sources are.
- Native player on AetherEngine with HDR, Dolby Vision, object audio and subtitle support.
