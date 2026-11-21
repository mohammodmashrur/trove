# Changelog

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
