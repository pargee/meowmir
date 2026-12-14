# App packaging (Xcode wrapper)

The `MeowmirApp` SwiftPM library holds the `AppModel`, the `CardStage` state machine, and all SwiftUI views
(tested headlessly on macOS). The iOS `.app` is a **thin Xcode wrapper** around it (`app/Sources/MeowmirMain.swift`
= the `@main` entry). The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
See ADR-0013.

## Quick start (verified: builds for iOS, `BUILD SUCCEEDED`)

```sh
# 1. Build the seed card DB from Scryfall (≈38 MB; needs network). Never committed.
swift run -c release preprocess --out ./dist
cp dist/cards.sqlite dist/manifest.json app/Resources/

# 2. Generate the Xcode project from project.yml.
xcodegen generate            # → Meowmir.xcodeproj

# 3. Open it, set your signing team, pick your device, Run.
open Meowmir.xcodeproj
```

In Xcode: select the **Meowmir** target → **Signing & Capabilities** → choose your Team (or set
`DEVELOPMENT_TEAM` in `project.yml` and regenerate). Plug in your iPhone, select it as the run destination,
and press Run. First launch lands on the Play screen, screen-only; pair an MX06 to print.

> Sanity check without a device: `xcodebuild -project Meowmir.xcodeproj -scheme Meowmir -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build`

## Manual Xcode steps (equivalent, if not using XcodeGen)

1. **Create an iOS App target** in Xcode (App lifecycle, SwiftUI), bundle id `com.<you>.meowmir`,
   minimum deployment **iOS 17** (ADR-0008).
2. **Add this repo's SwiftPM package** as a local package dependency and link the `MeowmirApp` product.
3. **Bundle the seed DB**: add the preprocessor's `cards.sqlite` and `manifest.json` to the app target as
   resources (built locally via `swift run -c release preprocess --out ./dist`; gitignored, ADR-0003). On
   first launch, copy them to Application Support and open the writable copy (read-only bundle copy stays as
   fallback).
4. **Info.plist**: add `NSBluetoothAlwaysUsageDescription` (e.g. "Meowmir connects to your thermal printer
   to print card tokens."). Privacy label = "No data collected"; host a privacy-policy URL (§10).
5. **Entry point** (`@main`) — see [`app/Sources/MeowmirMain.swift`](../app/Sources/MeowmirMain.swift) for the
   full entry point that copies the bundled seed DB to Application Support, wires `AppModel` (including
   `ScryfallArtProvider` and `CardDataSync`), and keeps the screen awake while playing (§7).
