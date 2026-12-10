# MagpieKit

The Swift package a SwiftUI app adds to send shared links (TikTok, Instagram,
YouTube, pages) to a Magpie server and get structured data back. The server
is a separate, private repo (`Sam-Apostel/magpie`); its `docs/API.md` is the
contract this package follows.

Checks: `swift build && swift test`. CI runs both, plus an iOS build. The
SwiftUI views and the share-extension code only build on Apple platforms.

- **The share's JSON is a contract.** `MagpieShare` (Sources/MagpieKit/Models.swift)
  and the fixtures in Tests/MagpieKitTests mirror what the server sends.
  Change them only together with the server. Add fields; don't rename or
  remove, and keep new fields optional so older servers still decode.
- **Releases are tags.** Apps pin a version, so a change to public API gets a
  new tag (semver; breaking changes bump the minor while below 1.0).
- **No narrator copy** in the views: don't describe what the screen already
  shows. Strings go in Resources/Localizable.xcstrings, English and Dutch.
- **No dependencies.** Foundation, SwiftUI and WebKit only.
- A key never goes in a log, an error message or a test fixture.
