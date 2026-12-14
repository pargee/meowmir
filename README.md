# Meowmir

A Momir generator for Bluetooth thermal "cat printers."

Pick a mana value, tap **Generate**, and the app draws a uniformly random Magic card at that cost. The card
stays face-down until you tap to reveal it; if a thermal printer is connected, it prints a compact paper
token you can actually put on the battlefield.

iOS 17+, SwiftUI. No accounts, no analytics, no ads, no third-party SDKs. Self-deploy it — see
[Building](#building).

> Unofficial Fan Content permitted under the [Wizards of the Coast Fan Content Policy](https://company.wizards.com/en/legal/fancontentpolicy).
> Not affiliated with, endorsed, or sponsored by Wizards of the Coast or Hasbro. Card data and images are
> provided by [Scryfall](https://scryfall.com); card text, mana symbols, and artwork are property of Wizards
> of the Coast LLC.
>
> Prints are personal novelty copies for cards you own. Thermal slips are not reproductions or reprints, are
> not for sale, and are not for sanctioned tournament play.

## Screenshots

| Generate (Light) | Generate (Dark) | Face-down | Revealed |
| :---: | :---: | :---: | :---: |
| ![Generate screen in light mode](docs/screenshots/generate-light.png) | ![Generate screen in dark mode](docs/screenshots/generate-dark.png) | ![Face-down card before reveal](docs/screenshots/face-down.png) | ![Revealed card with controls](docs/screenshots/revealed.png) |

## What you need

| | |
| --- | --- |
| **iPhone** | iOS 17 or later |
| **Printer** | A HUIJUTCHEN MX06 or other GB01/GT01-family Bluetooth thermal printer — [the one this was built against](https://amzn.to/3ROxcym) |
| **Paper** | 57 mm thermal rolls — [these work](https://amzn.to/4b6Mg0N) |

The printer is optional. Without one the app runs screen-only: you still generate, reveal, and flip cards.

<sub>The hardware links above are Amazon affiliate links — they cost you nothing extra and send a small cut
this way.</sub>

## Building

The logic lives in a SwiftPM package and is built and tested headlessly on macOS; the iOS `.app` is a thin
Xcode wrapper around it (see [`docs/adr/0013`](docs/adr/0013-app-architecture-and-xcode-wrapper.md)).

```sh
swift build
swift test                          # 183 tests

xcodegen generate                   # writes Meowmir.xcodeproj (gitignored)
open Meowmir.xcodeproj
```

Set your own Apple Developer Team in Xcode under **Signing & Capabilities** before running on a device —
`DEVELOPMENT_TEAM` is deliberately empty in `project.yml`. Full notes in
[`docs/app-packaging.md`](docs/app-packaging.md).

### Card data

The app ships a slim `cards.sqlite` built from Scryfall's `oracle_cards` bulk export. **No card data, bulk
JSON, or card images are committed to this repo** — `.gitignore` excludes all of it. Build the database
yourself:

```sh
swift run -c release preprocess --out ./dist                                 # download + build
swift run -c release preprocess --input ./oracle-cards.jsonl.gz --out ./dist # from a local bulk file
swift run -c release preprocess --out ./dist --prev-manifest ./dist/manifest.json  # anomaly guard
```

The app can also refresh its own card data from **Settings → Data**, which runs this same pipeline
on-device — no need to rebuild and reinstall just to pick up a new set.

It emits `cards.sqlite` plus a `manifest.json` (version, date, SHA-256). Copy both into `app/Resources/`.
Card images are fetched from Scryfall's CDN at runtime and cached on-device, never bundled.

## Architecture

Swift / SwiftUI, iOS 17+ (`@Observable`), GRDB.swift, CoreBluetooth, Core Graphics. The authoritative spec
is [`docs/DESIGN.md`](docs/DESIGN.md); resolved decisions live in [`docs/adr/`](docs/adr/).

- **`CardDB`** — GRDB models for the slim schema, filtered `count`/`fetchAll` across every axis (mana value,
  match-any types, color subset, rarity, format legality, banlist), ranked free-text search including
  tokens and emblems, and an `UpdateChecker` (compare manifest → download → verify SHA-256 → atomic swap →
  migrate, keeping the old DB on any failure).

- **`GameEngine`** — the pure rules engine: uniform RNG pick over per-face, layout-aware buckets (front face
  for transform/flip/saga; back faces of modal_dfc/adventure/split indexed independently), land gating,
  no-repeat sessions, a history ring buffer, and the create-token vs cast-copy annotation. Deterministic via
  an injectable RNG.

- **`Rendering`** — token layout → width-parameterized 1-bit raster with a mixed pipeline (art **dithered**
  via Atkinson/Floyd–Steinberg, text and line art **thresholded**), mana-symbol parsing
  (numerals/WUBRG/{C}/{X}/hybrid/twobrid/Phyrexian/snow), oracle templating with reminder-text stripping,
  overflow shrink-then-truncate, and DFC fold mode. Geometry is deterministic via an injectable
  `TextMeasurer`, so the golden tests are machine-independent.

- **`Printer`** — the MX06 BLE protocol commander (packet framing, CRC8, lattice, bit-reversed 48-byte rows)
  as a golden-byte-stream-tested `PrintSequence`, plus an actor `PrinterService` driving the flow over a
  `PrinterTransport`: pre-print connectivity and auto-reconnect, ae02 flow-control gating, partial-print
  recovery, and out-of-paper / low-battery surfacing. Width-parameterized via `PrinterModel`.

- **`MeowmirApp`** — the SwiftUI layer: `AppModel` (`@Observable`, single source of truth), the `CardStage`
  state machine (generate → face-down → manual reveal → flip, reduce-motion aware), and the Generate /
  Search / History / Settings screens.

The UI deliberately has no custom design system: semantic colors, system controls, light and dark. See
[`docs/adr/0016`](docs/adr/0016-rename-meowmir-and-destylize.md) for why.

## Credits

Card data and images powered by [Scryfall](https://scryfall.com).

- Mana symbols: Andrew Gioia's [Mana](https://github.com/andrewgioia/mana) font (SIL OFL 1.1)
- [GRDB.swift](https://github.com/groue/GRDB.swift) (MIT)
- Printer protocol ported from [rbaron/catprinter](https://github.com/rbaron/catprinter) and
  [NaitLee/Cat-Printer](https://github.com/NaitLee/Cat-Printer)

## Support

Like this project? [Toss me a tip over at Ko-fi](https://ko-fi.com/pargee) — any support is appreciated! ☕

## License

Source code: [AGPL-3.0](LICENSE). © 2026 Pargee.

Card data and images © Wizards of the Coast, used under the Fan Content Policy via Scryfall — **not** covered
by that license. See [NOTICE](NOTICE) for the card-data terms and third-party component licenses.
