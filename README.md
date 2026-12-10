# MagpieKit

Share a link from any SwiftUI app into [Magpie](#the-server) and get
structured data back: the recipe in a TikTok, the places in a travel reel, the
product in a gift video.

iOS 17, macOS 14, tvOS 17, watchOS 10, visionOS 1. No dependencies.

## Add it

In Xcode: File → Add Package Dependencies, and paste

```
https://github.com/apostel-sam/MagpieKit
```

Or in a `Package.swift`:

```swift
.package(url: "https://github.com/apostel-sam/MagpieKit", from: "0.1.0")
```

## Set it up

Make a `client` key for the app's project on your Magpie server, and:

```swift
import MagpieKit

let magpie = MagpieClient(
    baseURL: URL(string: "https://<mac>.<tailnet>.ts.net")!,
    apiKey: "mgp_client_…",
    owner: MagpieOwner.deviceID(appGroup: "group.app.example")  // or your user's id
)
let outbox = MagpieOutbox(appGroup: "group.app.example")
```

## Share extension

Add a Share Extension target in the same app group, and in its view
controller:

```swift
guard let submission = await MagpieSharedContent.submission(from: extensionContext) else { return }
try await outbox.send(submission, with: magpie)   // nil when Magpie is asleep: it waits
extensionContext?.completeRequest(returningItems: nil)
```

## In the app

```swift
struct Recipe: Decodable { var dish: String?; var ingredients: [Ingredient]; var steps: [String] }

await outbox.flush(with: magpie)                      // when the app opens
let shares = try await magpie.shares()                // this owner's, newest first

for try await share in magpie.updates(of: id) { … }   // until it's read
let recipe = try share.decode(Recipe.self)            // `data`, as your own type

MagpieEmbedView(share: share)                         // thumbnail, then the platform's player
```

`MagpieShareModel` wraps send-then-follow for a view. `share.data` is also
readable without a type: `share.data?["places"]?[0]?["name"]?.string`.

## Keys

A client key ships inside the app, so it can only send shares in and read or
remove the ones whose id or owner it knows. An app with its own backend can
skip the key in the app altogether: the backend holds a `server` key, sends
the links on, and is told by webhook when one is read. Then the app only needs
`MagpieEmbedView` and the models.

## The server

Magpie is a small service that downloads the video behind a link, transcribes
it, reads the text on screen and fills in the fields a project asks for, with
local models. A laptop sleeps: shares sent while it does wait in the outbox
and go out later.

## Working on it

```sh
swift build && swift test
```

The SwiftUI views and the share-extension code build on Apple platforms only.
