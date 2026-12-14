# Meowmir — Momir-format card generator + cat printer (iOS) — Design & Build Spec

> **Naming note (2026-08-12):** this spec was written when the app was called *Vigorish*, and later renamed
> *Darkest Ritual*. It is now **Meowmir** ([ADR 0016](adr/0016-rename-meowmir-and-destylize.md), superseding
> ADR 0015, which superseded ADR 0006). Read the old names as historical.
>
> **§8's palette is authoritative.** An earlier revision of this note said the §8 palette had been
> superseded by a dark-fantasy theme in `Theme.swift`. That theme is gone (ADR 0016) — §8 was right the
> first time, and thematic styling is deferred as §9 always said. The app now follows the system in light
> and dark. Everything else in this document still stands.

**Meowmir** is a SwiftUI iOS app that runs a Momir-style Magic: The Gathering format and prints the
randomly generated card as a physical token on a HUIJUTCHEN MX06 (GB01/GT01-family)
Bluetooth thermal "cat printer." (The "plays the Momir Basic format" reference lives in the description,
not the title — §14.)

> **v1 scope (decided):** build the **full spec — Classic + Custom (all axes), Search & Print, all print
> options, DFC handling, reveal/flip/roll, history — EXCEPT everything in the §9 "Deferred" list** (no
> multiplayer/player-numbering, life tracker, thematic theming, graveyard tracking, shareable config codes,
> localization). v1 ships a neutral palette with **no thematic flavor** — focus on getting the layouts
> right. Taste defaults are the builder's call (locked values listed in §9/§8). **Name: Meowmir** —
> descriptive of what the app is (a Momir generator for cat printers) rather than evocative; "plays the
> Momir Basic format" goes in the description, not the title. (Earlier names: "Vigorish", a gambling term
> that invited Apple's simulated-gambling age-rating question; then "Darkest Ritual", which kept pulling
> the UI toward a theme the spec had deferred — see ADRs 0006, 0015, 0016.)

---

## 1. Concept & turn loop

The app replaces the Momir Vig die-roll + lookup with a real RNG plus a physical printout.


A single generation does this:
1. Player chooses a **cost X** (the mana value they're "paying", **0 … max-MV cap**) and a **type** (single / multi / All), then taps **Get Card**.
2. App picks a **uniformly random unique card** whose mana value == X (and matches the type), from a deduplicated pool. The card is held **face-down** (card-back / pack graphic).
3. **If a printer is connected,** the app starts printing a compact token in the background. Either way the card stays face-down.
4. The player **taps to reveal** (deliberate flip — never automatic, printer or not), showing the full official card; the flip icon is then available for the card's other side.
5. The pick is pushed onto a **history** list (last X shown).

Key rule departures from classic Momir Basic (creatures only):
- **Any non-land card type** is eligible (artifact, creature, enchantment, instant, sorcery,
  planeswalker, battle, etc.). Standard rules are the focus but the pool is configurable.
- **Lands are gated to one configurable CMC.** Lands have no real mana value, so generating a random
  (nonbasic) land is only available **when the selected CMC equals the configured land cost** (default 4;
  settable to 0/1/2/etc.). At any other CMC, land isn't selectable (§6).
- **CMC floors at 0** — you still "discard a card" to generate a random 0-cost card (Moxen, Ornithopter,
  Lotus Petal, etc.). The discard cost applies at every X, including 0.
- **Basic lands are the shared draw/resource library** — the thing you discard (see §6).

---

## 2. Architecture overview

- **Language/UI:** Swift + SwiftUI, iOS 16+ (CoreBluetooth, Core Graphics, Swift Concurrency).
- **Persistence:** SQLite via **GRDB.swift** (fast indexed queries by mana value/type; easy bundling
  and OTA replacement of the DB file).
- **Modules (suggested Swift packages/targets):**
  - `CardDB` — schema, ingestion, queries, update checker.
  - `GameEngine` — RNG, buckets, rules/filters, banlist, history.
  - `Printer` — BLE transport, protocol commander, render pipeline, dithering.
  - `Rendering` — token layout → 1-bit bitmap (Core Graphics).
  - `App` — SwiftUI views, settings, state.
- **No runtime backend required.** The only thing to host is the **slim DB + a small version manifest** for
  OTA card updates (images aren't mirrored — clients fetch from Scryfall's CDN, §3). Recommended default,
  simplest + cheapest, all on GitHub:
  - **GitHub Actions + Releases (recommended — zero external infra):** a **scheduled Actions job** runs the
    preprocessor against Scryfall **on set launches** (e.g. a periodic check that rebuilds when Scryfall's
    `updated_at` advances after a new set), builds `cards-vN.sqlite.gz`, and publishes it as a **Release
    asset** alongside a `manifest.json` (version, date, URL, checksum). The app fetches the manifest, compares
    versions, and downloads + verifies if newer. Free at this scale, versioned, lives with the repo — the
    whole update pipeline is on GitHub, no AWS needed for v1.
  - **AWS (only if you outgrow the above):** `manifest.json` + `cards-vN.sqlite.gz` in **S3** behind
    **CloudFront**, rebuilt by a scheduled **EventBridge → Lambda**. Reach for this only if you later want
    light telemetry, your own CDN, or higher scale. Source code lives on GitHub regardless; this is purely
    optional supporting infra.
  - Either way the **app ships a seed DB in-bundle** so first launch works offline with no download. On
    first launch, **copy the bundled seed into a writable location** (Application Support) and run from there;
    updates atomically replace that copy, with the read-only bundled seed kept as a permanent fallback.

- **Repository & documentation (private now, public-ready):**
  - Keep this spec in the repo at `/docs/DESIGN.md`; add a top-level `README.md` (what it is, build/run,
    screenshots), `/docs/adr/` for short Architecture Decision Records (one per resolved call here — RNG
    fairness, local-DB choice, reveal-vs-flip, etc.), and inline doc comments on public APIs.
  - **License:** **AGPL-3.0** for *your code* (resolved 2026-07-30; this spec originally said "MIT or
    similar") — but note in the README that **card data is Scryfall's under WotC's Fan Content Policy and
    card text/images/symbols are WotC's**; you're not licensing those. Those terms, plus the third-party
    component licenses, live in `NOTICE`. Include the standard "unofficial — not affiliated with
    Wizards/Hasbro" disclaimer.
  - **Secrets/safety for going public:** no API keys or affiliate tokens in the repo; `.gitignore` build
    artifacts, the large bulk JSON, generated DBs, and any signing/config; if you add AWS automation, keep
    credentials in GitHub Actions secrets / OIDC, never committed.

---

## 3. Card database & ingestion

### Source
- Scryfall **bulk-data** endpoint: `GET https://api.scryfall.com/bulk-data`.
- Use the **`oracle_cards`** entry. Read its `download_uri` and `updated_at`. The file is
  "one Scryfall card per Oracle ID" — this is your built-in dedup (one Lightning Bolt, not every print).
- Respect Scryfall etiquette: set a descriptive `User-Agent` and `Accept` header, never hammer the
  API, and **refresh on each set release** (gameplay text changes rarely; pull when a new set launches, plus
  a manual "check for updates").

### Recommended pipeline: pre-built slim DB (do NOT ship the raw 100MB+ JSON)
Build a **command-line preprocessor** (run locally on macOS or in CI):
1. Download `oracle_cards` JSON.
2. **Flag RNG-eligibility instead of deleting rows.** Set `rng_eligible = false` for non-castable/irrelevant
   layouts (`token`, `emblem`, `planar`, `scheme`, `vanguard`, `art_series`, `double_faced_token`) and
   `set_type` in {funny, memorabilia} unless enabled. **Also exclude digital-only cards** — `digital == true`
   and Arena rebalanced cards (`set_type == alchemy`, or names prefixed `A-`) — since this is a *physical*
   card format and Alchemy/Arena-only cards aren't real paper Magic and would pollute the pool. (Sensible
   default; could become a "digital cards" toggle later, like the un-set toggle.) **Keep these rows in the
   DB** — they stay searchable and printable via **Search & Print** (§8), especially **tokens and emblems**
   (you'll want to print a "2/2 with prowess" token a generated card makes). They're simply excluded from the
   random pool.
3. Strip to needed fields only (see §4) → write a compact **SQLite file** with indexes on
   `mana_value` and a `type_primary` column.
4. Ship that `.sqlite` in the app bundle as the seed DB.
- **Updates:** host the slim DB (or a diff) somewhere you control; app checks a version manifest and
  swaps the file. This decouples the running app from Scryfall and keeps app size small and launches fast.
- **Images — used everywhere, just not pre-packed into the binary.** The app **does** use card images: the
  reveal shows the full card (`normal`/`png`) and the print includes the dithered `art_crop` (default on,
  §8). What we avoid is *embedding all ~30k images in the app download*. Instead **fetch each card's art from
  Scryfall the first time it's needed and cache it to disk** (`URLCache` or a file cache keyed by
  oracle_id). Result: images in-app and on print, app stays ~30 MB, and seen cards work offline from cache.
  - **Fetch once, not per render.** Hit Scryfall's image CDN **one time per card**, then serve from the
    local cache for all later displays/prints. Re-fetching the same image on every render is hotlinking
    abuse and will get rate-limited/blocked. Send a descriptive `User-Agent`.
  - **Do NOT mirror images on your own server.** Re-hosting WotC's copyrighted images on your own
    infra/CDN adds storage + bandwidth + a sync pipeline *and* makes you the distributor at scale — more IP
    exposure, not less. The per-user device cache is the only "own copy" you want; point clients at
    Scryfall's CDN as intended.
  - **Which printing's art? — deterministic, not random.** `oracle_cards` already contains exactly one card
    object per Oracle ID, using Scryfall's **"most up-to-date recognizable version"** of the card — so we
    inherit a single representative printing (clean/modern art, not the original scan, not random). Store that
    printing's **Scryfall card `id`** (alongside `image_uri`/`art_crop_uri`) so the image is fetchable by id;
    the **same card always shows the same art** until a DB refresh swaps in a newer representative printing on
    a future set launch. DFC faces each carry their own representative-printing `image_uris`, so front/back
    stay consistent. *(Random/alternate art per pull would be a fun but real feature — it needs every
    printing's image, i.e. each card's `prints_search_uri` or the larger `default_cards` bulk — so it's a
    **deferred** nice-to-have, not v1.)*
  - **Offline cache-miss fallback:** a card never viewed before, while offline, has no cached art yet → the
    **print falls back to text-only** and the **reveal shows a placeholder** until back online; don't fail
    the action. (This is the only situation where art is briefly unavailable.)
  - **Optional "pre-cache all art for full offline"** can be offered as an explicit opt-in, but warn it
    re-introduces a large (~GB) download/footprint — so it's off by default; on-demand + cache is the norm.

### Dataset size & why local, not live queries (resolved — kills the "5 GB app" fear)
| Data | What it is | Size | Use it? |
| --- | --- | --- | --- |
| **Oracle Cards** JSON | one card per oracle_id (the deduped set) | ~100–180 MB raw, ~30k+ cards | as *input* to the preprocessor only — never shipped |
| Default Cards / All Cards | every print / every language | hundreds of MB – multiple GB | **no** |
| **Your slim SQLite** | ~12 text fields per card (§4), no images | **~25–35 MB** (~5–8 MB gzipped) | **yes — bundle it** |
| Card images | art crops / full cards | ~50–100 KB each | fetch on demand, cache; **never bundle** |

Realistic footprint: **~30 MB bundled DB + code**, images cached only as seen. Nowhere near 5 GB — that only
happens if you bundle images or grab the all-prints/all-languages files, which this design avoids.

**Local bulk beats live single-queries** for this app, decisively:
- **Offline/table play** must work; live queries die without signal.
- **Etiquette/limits:** Scryfall wants bulk use, not per-roll API hits; a fast-rolling table brushes limits.
- **Fairness:** `/cards/random?q=…` exists but can't guarantee one-per-oracle selection, so "one Lightning
  Bolt, not 50" isn't assured; and you can't show the "N eligible at this MV" odds without the full local
  set. A ~30 MB local DB gives instant, offline, provably-uniform picks.

### Ingestion rules (resolved)
- **Mana value semantics:** per-face, layout-aware (§5). Bill by the chosen face's MV.
- **X spells:** parse `mana_cost` and **strip `{X}` symbols**. If nothing remains (cost was *only* X,
  e.g. Endless One `{X}`, Walking Ballista `{X}{X}`) → **exclude** (degenerate as an X=0 token). If other
  pips remain (e.g. `{X}{G}`, Fireball `{X}{R}`, `{2}{X}{R}`) → **keep**, bucket by `cmc` (which already
  treats X as 0), and the generated token resolves with **X = 0** — "a single {G} cast with nothing for X."
  Apply this per face.
- **0-MV bucket:** include genuine 0-cost cards (Ornithopter, `{0}` artifacts), but NOT the pure-X cards
  excluded above.
- **Flavor text:** not stored for the print (oracle text only). Optionally keep `flavor_text` for the
  on-screen reveal if you want it there.

---

## 4. Data model (slim card record)

```
Card
  oracle_id        TEXT  PRIMARY KEY     // dedup key
  scryfall_id      TEXT                  // id of the representative printing (Scryfall's "most recognizable"
                                         //   version chosen in oracle_cards); fetch art by this id
  name             TEXT
  mana_value       INT                   // bucketed MV (front-face for MDFC)
  mana_cost        TEXT                  // "{1}{U}{U}" for pip-rendering
  type_line        TEXT
  card_types       TEXT                  // SET of card types, e.g. "artifact,creature" — match-ANY for
                                         //   filters; an Artifact Creature is in BOTH buckets. Parsed from
                                         //   type_line: strip supertypes (Legendary/Snow/Basic/World) and
                                         //   the subtypes after the em-dash; keep the actual card types.
  oracle_text      TEXT
  power            TEXT  NULL            // may be non-numeric: "*", "1+*", "X"
  toughness        TEXT  NULL            // (store as text; don't assume integers)
  loyalty          TEXT  NULL
  colors           TEXT                  // CSV WUBRG
  color_identity   TEXT
  rarity           TEXT                  // for the rarity axis
  legalities       TEXT                  // compact map for the format-legality axis
  layout           TEXT                  // normal/transform/modal_dfc/saga/adventure/split/meld...
  art_crop_uri     TEXT
  image_uri        TEXT                  // full card for reveal
  is_land          BOOL
  is_basic_land    BOOL
  is_token         BOOL                  // token/emblem etc.
  rng_eligible     BOOL                  // false for tokens/emblems/non-real layouts (searchable, not rolled)
  banned           BOOL  DEFAULT 0        // local Custom banlist

CardFace (for DFC/MDFC/transform/saga-transform)
  oracle_id        TEXT  FK
  face_index       INT                   // 0 front, 1 back
  name, mana_cost, type_line, card_types, oracle_text, power, toughness, loyalty, art_crop_uri, image_uri
```

Indexes: `(mana_value)`, `(rng_eligible, mana_value)`, `(banned)`; a type-membership index/join table for
match-any type filtering. Card types are a **set** (match-any), not one primary type — this is load-bearing
for correct filtering.

---

## 5. Game engine (RNG + rules)

- **Buckets:** precompute, per mana value, the list of eligible `(oracle_id, face_index)`s given the
  active filters. Picking = uniform random over that bucket. Because the pool is oracle-deduped, every
  distinct card has equal probability regardless of how many times it was printed. ✅ requirement met.
- **Per-face bucketing (layout-aware):** a card is bucketed by the face the player can actually *choose*.
  - `modal_dfc`, `adventure`, `split` → **each chooseable face/mode is indexed independently** by its own
    (type, face MV). So a creature // land MDFC appears in the creature bucket at the front-face cost and
    is NOT in the land bucket. If a player selects "instant" and the pick is an instant // land MDFC, it's
    bucketed/billed at the instant face's MV.
  - `transform`, `flip`, transforming `saga` → always cast the front; bucket by **front face only**.
  - On a pick, the **selected face is the primary** (shown/printed). The *other* face is only also printed
    when the card physically flips in play (`transform` layout) — for `modal_dfc`/`adventure`/`split` just
    the chosen face prints. See §8 "Double-faced printing."
- **Generation semantics — "cast" vs "create" (house rule, resolved-for-now, experimental):**
  - **Permanents** (creature, artifact, enchantment, planeswalker, battle) → **create a token copy** (as in
    classic Momir).
  - **Nonpermanents** (instant, sorcery) → **cast a copy once** (resolve it now), since they can't be
    battlefield tokens.
  - This is a **house rule stated on the rules-reference screen** (§8), flagged as experimental — expected
    to be tuned with playtesting. **Accepted limitation:** many cards are conditional and will partly "break"
    on a blind pull (Auras with no target, cast-triggers/storm that don't fire on token creation, X→0 duds,
    etc.). Consistent with the raw-pool, no-nanny stance — the table adjudicates oddities; the app doesn't
    try to pre-filter them.
- **Land bucket:** uniform random over **nonbasic lands only**, reachable via the configurable land cost
  (default 4). Basic lands are never generated — they're the physical resource deck (§6).
- **Game modes (resolved):**
  - **Momir Basic — Classic:** the traditional format. Creatures only, MV = X, lands not generated (you
    just use your basic-land deck), format-legal **raw pool — no power-level or token-safety auto-bans**
    (you get what you get). The land-generation button is hidden in this mode. Default/headline mode.
  - **Custom:** everything configurable — allowed types, MV cap, land bucket on/off + cost, optional
    banlist, the **color selector** (below), a **rarity** axis (e.g. commons only → *Pauper Momir*), and a
    **format-legality axis**: restrict the pool to cards legal in a chosen format (Standard / Pioneer /
    Modern / Pauper / Legacy / Vintage / Commander / …) or "all cards," with an optional **include-banned**
    toggle. All these axes are data-cheap — `legalities`, `rarity`, `colors` are already in the DB.
- **Color selection (Custom, resolved — a per-generation axis alongside CMC and type):** the player chooses a
  **color pool of one or more of W U B R G (and C / colorless)**; default = all colors (no restriction),
  adjustable per pull. Semantics:
  - **"Castable within your colors" (subset):** return cards whose **color ⊆ the selected pool** — so R+G
    gives mono-R, mono-G, and R/G gold, but nothing with an off-color pip (matches the Momir mana model:
    selected colors = the mana you can make).
  - **Colorless** cards are castable with any mana, so they're **included by default**, with an optional
    *exclude-colorless* / *colorless-only* refinement.
  - Uses the card's **color** (cost colors), not color-identity, by default; identity is an optional toggle
    for Commander-flavored variants.
  - **Lands** are mostly colorless cards, so the color filter would pass any land — for the land button,
    **ignore color by default** (any nonbasic land); optional "filter by produced colors" is a later
    sub-decision.
  - A Custom game may **lock a default pool** (e.g. "this whole game is R/G") or leave it adjustable per pull.
- **Type selection (resolved):** within a generation the player picks a **single** type, a **multi-select**
  of types (union of those buckets at MV X), or **All** (any *allowed* nonland type at that MV). **Land** is
  a separate, opt-in choice that appears as a type chip **only when CMC == the configured land cost** (§6);
  "All" never pulls a land.
- **CMC selector range:** **0 … max-MV cap** (default cap **16** — covers the biggest real creatures like
  Emrakul; settable in Custom). CMC 0 is valid (real 0-cost cards exist after the pure-`{X}`
  exclusion); the "discard a card" cost still applies at 0 (§6).
- **Allowed types & screen clutter (resolved):**
  - **Classic** hides the type control entirely (creatures only) — no clutter there.
  - **Custom** has an **"allowed types" set** (default: *all* standard types — creature, artifact,
    enchantment, instant, sorcery, planeswalker, battle; kindred/other niche types selectable too). It is
    both a **game rule** (restricts the generatable pool — enables variants like "creatures + enchantments
    only") *and* what populates the type control, so "All" = any *allowed* type. Default = everything, so out
    of the box "All" really is all.
  - **Generate-screen UI (calm regardless of type count):** when the allowed set is small, show types as
    inline multi-select chips; when there are many, collapse to a compact **"Type: Any ▾" pill** opening a
    multi-select sheet (with All). The **Land chip joins this control only at CMC == landCost.** In Custom, a
    compact row of the **actual W U B R G and {C} colorless mana symbols** (multi-select, default all = no
    restriction; shape-distinct so it's colorblind-safe by design) sits beside the type control for the color
    pool. Either way the screen shows just **CMC · Type · Colors · Get Card** — never a wall of buttons.
    Classic shows only CMC + Get Card (no type/color controls).
  - (Alternative if preferred: make the allowed-types toggle purely cosmetic — hides the chip but keeps the
    type in "All." Tying it to the pool, as above, is the recommended default.)
- **No rerolls (resolved):** a generated pick is **locked** — no reroll/mulligan. You get what you get.
- **Pool philosophy (resolved): raw pool, no nannying.** No power-level bans (Emrakul/Griselbrand/etc. can
  come up) and no token-safety auto-filter by default. The only exclusions are *structural*: non-castable
  layouts (token/emblem/scheme/plane/vanguard/art_series/double_faced_token), pure-`{X}` cards (§3), and
  lands from nonland buckets. An **editable banlist mechanism still exists in Custom** for anyone who wants
  to curate, but it ships empty/off.
- **Filters / settings that reshape buckets:** Max generatable MV (cap); optional Custom banlist (empty by
  default).
- **Odds transparency:** show "N eligible cards at MV X" so opponents trust the RNG.
- **Provably-fair (optional, nice for trust):** seed RNG from `hash(serverSeed + clientSeed + nonce)`
  and let players reveal the seed afterward. Cheap to add, big credibility win.
- **History:** ring buffer persisted to DB; store oracle_id, MV, timestamp, and an **optional `player_no`**
  (unused in v1 UI but in the schema for the future per-player feature). Setting controls how many are
  shown. **Purge/"New game"** action clears history so a fresh game starts clean (§9).

---

## 6. The basic-land "draw" / shared library

Resolved: **basics are the physical resource deck** you actually play with (the only thing drawn), and
they are **never generated by the app**. The app's **land bucket pulls only NONBASIC lands**, uniformly at
random.

- **Land generation is gated to one configurable CMC.** Because lands have no real mana value, the **Land
  option is selectable only when the chosen CMC equals the configured land cost** (default 4; settable to
  0/1/2/etc. — a low value lets you fetch a land cheaply on an early turn while still discarding a card). At
  every other CMC, Land is not offered. In the UI it surfaces as a **"Land" chip in the type control that
  appears only at CMC == landCost** (Custom only; Classic never generates lands). "All" stays **nonland** —
  Land is always an explicit, opt-in choice, so you never get a surprise land when you wanted a spell.
- **The "discard a card" cost is constant** across all X, including **X = 0** (you still discard a basic to
  generate a random 0-cost card — Moxen, Ornithopter, Lotus Petal, etc.). The app doesn't enforce the
  physical discard (your basic-land deck handles it); the rules-reference screen states it (§8).
- Generated cards arrive as tokens (free, like real Momir), so the basic-land base only matters for
  **paying activated abilities and in-play mana costs**. A balanced WUBRG basic pool is the sensible
  default; ratios are a game setting. **Colorless note:** *generic* costs (`{1}`, `{2}`…) are payable by any
  mana, so the usual colorless card (artifacts, most Eldrazi) casts fine off any basics — no special source
  needed. Only cards with the explicit **`{C}` colorless symbol** in their cost (e.g. Thought-Knot Seer
  `{3}{C}`) require actual colorless mana; if one comes up, a Wastes (or other colorless source) covers it —
  otherwise unnecessary. Edge case; the table handles it.
- **Nonbasic land pool (resolved):** **all nonbasic lands, uniform random**. No curation or weighting —
  same raw-pool philosophy as §5. (Structural exclusions only: basics, and non-real layouts.)

---

## 7. Printer integration (MX06)

### Transport (CoreBluetooth)
- MX06 advertises as a BLE device named `MX06` (family also: `GB01/GB02/GB03/GT01/MX05/MX08/MX10`).
- Service is the "AE" family; the two characteristics you need:
  - **TX / write:** `0000ae01-0000-1000-8000-00805f9b34fb` (write-without-response).
  - **RX / notify:** `0000ae02-0000-1000-8000-00805f9b34fb` (flow-control + status).
- iOS gives peripherals a UUID (not a MAC). Flow: `CBCentralManager` scan → match name prefix →
  connect → discover services/characteristics → subscribe to `ae02` → write to `ae01` in MTU-sized
  chunks (~180 bytes; query `maximumWriteValueLength`).
- **Info.plist:** `NSBluetoothAlwaysUsageDescription`.

### Protocol (verified against the cat-printer reverse-engineering projects)
Packet structure:
```
0x51 0x78  [cmd]  0x00  [len_lo] [len_hi]  [payload...]  [crc8(payload)]  0xFF
```
Command bytes:
```
0xA3 start_printing / get_device_state    0xA4 set_dpi_200
0xA6 start_lattice / end_lattice          0xA1 feed_paper   0xA0 retract_paper
0xBD set_speed      0xAF set_energy        0xBE apply_energy
0xA2 draw_bitmap    0xA8 get_device_info   0xA9 update_device
```
Print sequence:
1. **Init:** get device state → start printing → set DPI 200 → set speed + energy → update device →
   start lattice.
2. **Data:** send bitmap rows (one `draw_bitmap` per 384px line = 48 bytes) honoring flow control.
3. **Finalize:** end lattice → feed paper → get device state.

Important rendering/transport details:
- **384 px wide** = **48 bytes/row**; bit `1` = black.
- **Bit-reverse every byte** before sending (MSB/LSB order quirk of this family).
- **Flow control:** the printer sends pause/resume notifications on `ae02`; buffer and wait.
  Pause = `51 78 AE 01 01 00 10 70 FF`, Resume = `51 78 AE 01 01 00 00 00 FF`.
- **Energy/darkness** is configurable (`0x0000` light … `0xFFFF` dark). Small text needs higher energy
  to stay legible — expose this in settings.

**Port from, don't reinvent:** `rbaron/catprinter` (clean, single-file, reverse-engineered from the
Android app, GT01/GB02/GB03 family) and `NaitLee/Cat-Printer` are the best references for exact start/end
lattice byte sequences and CRC8 table. Build a **PrinterModel abstraction** so you can add other widths/
models later (important if you sell it — users own many variants).

**Pairing & connection handling:**
- **Pair once:** scan → match name (`MX06`/family) → connect → discover the AE characteristics. Persist the
  peripheral UUID for quick reconnect.
- **No dedicated calibration screen** — users dial in **darkness/energy** (a normal setting) by printing real
  cards as they play. Keep darkness adjustable in settings; surface **out-of-paper / low-battery** state
  (the printer reports it) with clear prompts.
- **Keep the app awake during a session:** set `isIdleTimerDisabled = true` while the play screen is active
  (re-enable on background) so the screen doesn't sleep mid-game at the table.
- **Verify connectivity before every print:** right before sending a job, confirm the BLE link is live (e.g.
  read device-state on `ae02`). If it's dropped, **attempt an automatic reconnect**; if that fails, surface a
  clear "printer disconnected — reconnect?" with a **manual Reconnect** control rather than silently failing
  or wasting paper on a half-print. A persistent printer-status chip (§8) reflects live state.

---

## 8. Token layout (configurable) + reveal

58mm paper = **fixed 384px width** (~48mm), unlimited vertical length. Render with **Core Graphics** to a
384-wide 1-bit bitmap. The layout is configurable via the print options below (art on/off, symbols vs. text,
height mode).

**Token layout (top→bottom):**
1. **Name** *(its own line(s))*: full 384px width, bold, **wraps to a second line rather than truncating** —
   identifying the card is the one thing that must always be legible. Then **mana cost on the next line**
   (symbol glyphs or text per the toggle). *Why separate lines:* at 384px/203 DPI horizontal space is the hard
   constraint (~28–40 chars/line, less once a wide symbol cost is added), so name + cost on one line collides
   or truncates for many cards; vertical space on a scrolling strip is essentially free, so a dedicated cost
   line is the robust, consistent default (keeps golden tests stable, lets the symbols be a touch larger).
2. **Art** *(only if "card art" is on)*: `art_crop` scaled to 384px, **dithered** (Atkinson/Floyd–Steinberg).
   Region height adapts to the height mode (taller in Card-height, ~140–180px in Condensed).
3. **Type line** (small).
4. **Oracle text** (compact font, wrapped, **hard threshold, NOT dithered** so it stays crisp; only the art
   region is dithered — the key legibility trick on thermal). **No flavor text / quotes / lore.** Inline mana
   symbols in oracle text render as glyphs or text per the symbols toggle.
   - **Overflow:** auto-shrink the oracle font to a floor size; if it still overflows, truncate with
     "… (full text in app)" (the screen is the source of truth).
   - **Printer-safe text normalization:** keep a small **character-replacement map** as a fallback for glyphs
     the embedded thermal font lacks (curly quotes/dashes, accented names like *Lim-Dûl* / *Æther*, the
     `∞`/`½`/`•` symbols, and mana pips in *text* mode). Normalize before rendering so a missing glyph never
     prints as a blank box. (The reference Pi build does this via a `text_replacements` map.)
5. **P/T or loyalty** — a **right-aligned badge on its own line** below the oracle text (mirrors the card's
   bottom-right P/T). It's a stacked region, **not** floated over the art corner (a scrolling strip has no
   fixed "corner"); right-alignment gives the same card-like read. Shown in text-only mode too. Omitted when
   absent (non-creatures/non-PWs). Non-numeric P/T renders as text ("*", "1+*").
6. **Footer — optional, off by default.** A thin divider + a small line is available but **not** on by
   default (keeps the slip clean and saves paper). Two independent toggles: **set code / rarity** (e.g.
   "NPH · Mythic" — handy for finding the card later, though the in-app QR already covers that), and an
   optional **"proxy / personal copy" stamp** for anyone who wants the extra non-counterfeit signal on the
   paper. Note the **personal-use disclosure lives in-app** (first-run + a settings footer, §10) — it is *not*
   stamped on every token.

The whole token is a single **fixed-width column** (default 384 px): each region is measured and **stacked
top→bottom**, so total height = sum of regions + padding (that's why length is flexible). Horizontal
alignment within a region (name left / cost right / P/T right) does the card-like placement; there is no
absolute x/y positioning. **Golden-image render tests (§15 Phase 4) freeze this layout** so tweaks don't
silently regress.

**Print layout options (resolved — Settings → Device):**
- **Mana symbols vs. text:** render the cost (and inline ability costs in oracle text) as **symbol glyphs**
  (default, card-like) or **plain text** (`{1}{U}{U}` → `1UU`; `{T}, {2}{R}:` → `T, 2R:`). Text prints
  faster, costs less, and can read cleaner at tiny thermal sizes.
- **Card art on/off:** include the dithered `art_crop` (default) or **text-only** (skip the art region —
  name/cost header, type line, oracle text, P/T). Text-only is the most paper-thrifty and fastest.
- **Text size / legibility (resolved — tune via testing):** a **text-size setting** (e.g. S / M / L)
  driving the oracle + type-line font. **The ticket length grows to fit** — bigger text ⇒ longer strip — so
  legibility wins over brevity when the user wants it. This means proxy **length is flexible**, not capped at
  card height; a wordy card at size L can run longer than 88mm rather than truncating. Exact defaults
  (font px floor, when to wrap vs. shrink) are **TBD after printing real cards on the MX06**.
- **Proxy length mode** (works with text size):
  - **Condensed** (default): tightest legible layout, minimal whitespace — the original "max space
    efficiency" goal; saves paper and time.
  - **Card height** (~88mm ≈ **700px @ 203 DPI**): pad to roughly a real card's height so the strip can sit
    **in a sleeve in front of a real card** as backing (the strip is ~48mm wide vs. a card's 63mm, so a real
    card behind it fills the sleeve). Feels card-like.
  - **Fit-to-text / extended:** let the strip run as long as needed for the chosen text size — best legibility
    for complex cards, at the cost of paper.
- **Fixed:** width is always 384px (~48mm) — only **length** is adjustable. These toggles compose freely
  (text-only + condensed + text-symbols = most paper-thrifty; art + larger text + fit-to-text = most legible).

**Mana-symbol rendering (when symbols are on):**
- **Parse `mana_cost`** into tokens: numerals, WUBRG, `{C}`, `{X}`, hybrid `{G/W}`, twobrid `{2/U}`,
  Phyrexian `{U/P}`, snow `{S}`, etc. (The text mode uses the same parse, just emits shorthand.)
- **Symbol source:** either Andrew Gioia's **"Mana" font** (SIL OFL, easy to draw at any size) or
  **Scryfall's `/symbology`** SVGs (cache them). Vector either way.
- **On screen:** draw as vector (font/SVG) — scales freely with Dynamic Type.
- **On print:** rasterize each glyph to the target pixel height, render **1-bit with threshold** (symbols
  are solid/line art — never dither them), composite into the header/oracle text. Symbol height is a
  setting (e.g. ~22–30px on the 384px strip) and scales with the chosen font size.
- IP note: the symbols are WotC marks; the Mana font is a community OFL asset (same fan-content posture
  as everything else — see §10).

**Double-faced printing — print both sides only when the object physically flips in play (resolved):**
Key off `layout`, not just "has two faces":
- **Print BOTH sides (fold mode)** for `transform` cards — the object genuinely changes face during play:
  werewolves, **transforming sagas (creature on the back)**, **battles / Sieges** (transform when defeated),
  transform planeswalkers, etc. Both faces are needed physically.
- **Print ONE side** for everything else:
  - `modal_dfc` (MDFC) → you commit to one mode when you play it and never flip, so print **only the
    generated/selected face**. The back is irrelevant to that permanent/spell.
  - `adventure`, `split`, `flip` → these are **single physical faces** already (both halves are on one face),
    so print normally — no second side, no fold.
  - `reversible_card` → gameplay-identical both sides; print front only.
  - `meld` → edge case; print the generated card's front only.
- Implementation: a card needs the fold/both-sides treatment iff `layout == "transform"` (and it has 2
  `card_faces`). Everything else prints as a single face. Confirm `transform` covers Sieges in your data
  snapshot at build time; if any battle uses a different layout value, route it to the both-sides branch.

**Fold mode (for the both-sides cards):** prints face A upright, a **dashed fold line**, then **face B
rotated 180°**, so folding the strip in half back-to-back leaves both faces upright on opposite sides — the
on-screen flip's physical analog. (Non-fold fallback: stack both faces with a divider.) The protocol's
vertical flip + a CG 180° transform handles the rotation.

### Generate interaction — CMC picker, roll, no dead ends (resolved)
- **CMC picker:** a simple **− / value / +** stepper (value in the middle), range **0…cap**. Players inc/dec
  as needed; no fancier control required (a table mostly keeps pace together).
- **No dead ends:** for the chosen CMC + type, **show the eligible count** and **disable Get Card when it's
  0** (e.g. 1-CMC Battle). If you'd rather not pre-disable, allow the tap but **notify gracefully** ("no
  cards match — adjust CMC or type") instead of failing. Recommended: show count + disable at 0.
- **The roll (make it satisfying):** on Get Card, play a short **reel of Momir card-backs scrolling and
  decelerating to a stop** on the face-down card — borrow the *feel* of loot-box case-opening / slot-reel
  ease-out / gacha build-up (anticipation → deceleration → a clean landing, with haptics + a tick/whoosh).
  Keep it **honest juice**: the RNG result is already decided, the animation just dramatizes it (no fake
  near-misses, no paid pulls).
  - **Interaction (resolved):** the reel **auto-decelerates and lands on its own** in ~1–1.5s. A **tap during
    the roll skips/settles it immediately** (shortens — *not* slows), so fast tables aren't waiting. Roll
    length is a setting, and it's **reduce-motion aware** (opt-outs get an instant face-down). The separate
    deliberate **reveal tap** then flips the landed card.
  - **Optional variant to playtest:** **tap-to-stop** — the reel spins until tapped, and the tap *triggers*
    the deceleration (slot-machine feel, more agency). Caveat: the landed card is pre-decided by the RNG, so
    keep it clearly luck-framed — tap timing must not appear to determine the result.
- **No repeats per session (option):** a toggle for **sampling without replacement within a session** —
  generated `oracle_id`s are excluded from future pulls until **New game / Purge** resets the session. If a
  bucket exhausts (small MV+type set), notify ("no more unique cards here") rather than dead-end. Default
  off (repeats allowed, true to Momir); on for groups who want variety.

**On-screen "Reveal" vs. "Flip" — two distinct interactions (resolved):**
- **Reveal** = the *first* turn-over, face-down → card face. **Always a deliberate manual tap; the app never
  auto-reveals**, with or without a printer.
- **Flip** = the ongoing two-sided toggle (back ⟷ face, or front ⟷ back face for DFCs), available only
  *after* reveal. See "Two-sided card flip" below.

Flow:
1. Player picks **CMC (+ type selection)** and taps **Get Card**.
2. A **face-down graphic** appears — our **original** card back / pack-style placeholder (*not* the real MTG
   back or booster, which are WotC IP with no clean source; see the back-asset note below).
   The card face is never shown yet. **If a printer is connected, the print starts immediately at this
   point.**
3. The player **taps to reveal** — a deliberate turn-over (3D flip animation), never a passive/accidental
   trigger. Required in *every* path; the app never reveals on its own. **The reveal tap is available
   immediately and is NOT gated on print completion** — printing proceeds in the background (resolved:
   ungated, to avoid the added complexity of waiting on print-done callbacks).
4. Reveal shows the **full official Scryfall card image** (`normal`/`png`), full oracle + flavor text, and
   the **"Rulings" quick-access** (fetch `https://api.scryfall.com/cards/:scryfall_id/rulings`, cache by
   oracle_id). A small **on-screen QR code** (built from the card's Scryfall page URI) lets someone else at
   the table scan it to pull up the full card/rulings on their own phone — **on-screen only; never printed on
   the token** (saves paper, keeps the slip clean). The pick is pushed to history.
5. After reveal, the **flip icon** is available to toggle the two-sided object.

This is also the IP-clean way to *display* a card (§10): the printed token is your compact derivative; the
reveal is the unmodified real card.

### Printer-optional play (screen-only vs. print) — UX

**Principle: the printer is additive, never a prerequisite.** The core loop (Get Card → tap to reveal) works
with zero hardware on first launch. Don't force a mode choice or pairing before play. The **face-down →
reveal → flip card is the shared primitive** — screen-only is simply the same flow minus the printer calls,
so it's nearly free to build.

**Auto-adaptive Get Card (recommended over a hard mode toggle):** the *only* difference between the two paths
is whether a print job also fires — **the manual reveal tap is identical in both**.
- **No printer connected:** Get Card rolls the card and shows the **face-down graphic**; the reveal tap is
  available immediately (but still manual — never auto). Tap to reveal, then flip. The on-screen card *is*
  the artifact. No print step, no error, no nag.
- **Printer connected:** Get Card rolls, shows the face-down graphic, and **starts printing immediately**.
  The reveal tap is available right away (printing continues in the background); tap to reveal, then flip.

Key off connection state so users never *have* to configure anything — but keep it visible and overridable
(two orthogonal things, no "modes" to learn: *is a printer connected* × *print this roll?*):
- **Printer status chip** on the play screen: "🖨 MX06 connected" / "🖨 Screen-only" — tap to manage/pair.
- **Per-generation toggle** next to it: **Print + reveal** ↔ **Screen only**. Defaults to Print+reveal when
  connected, Screen-only when not. Lets a connected user do a paper-saving screen-only roll and makes the
  current behavior explicit. Persisted.

**Onboarding:** land directly on the play screen, screen-only, ready to generate immediately. Surface a
dismissible "Have a thermal printer? Connect one to print tokens" affordance (also in Settings) — optional,
never blocking.

**Never trap the user behind hardware:**
- Print fails / printer drops mid-job → don't block the reveal; fall back to screen-only reveal with a small
  "print failed — reprint from history" note.
- Printer goes out of range → status chip flips to Screen-only; next Generate just works on screen. No modal
  interruptions.
- "Print + reveal" selected but no printer when Generate is tapped → go screen-only with a gentle inline
  hint, not a blocking pairing wall.

**Shared card model:** the token-bitmap renderer (§8) and the on-screen flip-card draw from the same card
object. The only printer-path branch is "also fire the print job in the background" — the manual reveal tap
and flip behave identically whether or not a printer is involved.

### Two-sided card flip (on-screen)

Treat the on-screen card as a **physical two-sided object** with a **global flip icon** (and tap-on-card)
that flips it with a 3D animation. What "side 2" is depends on the card:
- **Single-faced cards** → side 2 is **our original card back**. Flip = face ⟷ back (lets you set it
  face-down again; mostly ritual/cosmetic).
- **Double-faced cards** (`transform`, `modal_dfc`) → side 2 is the **other face**. Flip = front ⟷ back
  face — the functional transform action (werewolves, MDFCs, transforming sagas), mirroring the physical
  flip on the table.

This composes with the reveal flow: the pre-reveal **face-down** state already shows a back, the first flip
*is* the reveal, and the flip icon stays available afterward for ongoing flipping. The same control appears
in **history detail**, so any past card can be re-flipped. It's also the on-screen analog of the printed
**fold-in-half DFC** (§8) — flip on screen ↔ fold on paper.

**Card-back asset / IP note:** the real Magic back (and the distinct transform/MDFC backs) are WotC assets,
are **not** part of Scryfall's per-card face images, and have **no clean licensed source** — using one means
extracting WotC's copyrighted art. So **ship an original back we design** (single static image, used for the
face-down state and the reel), not the official one. This is both IP-clean and on-brand for the v1 clean-dark
look. Note DFC "backs" aren't an issue — those are the *other face*, fetched from Scryfall, so only the
single-faced "ritual" flip needs this original back image. (If someone really wanted the authentic back, it'd
be the same fan-tolerance posture as showing card faces — but there's no legit source to pull it from, so
original is the recommended and practical default.)

### Rules reference ("How Momir works") — mode-aware

A lightweight **info button** on the generate screen opens a reference card explaining the format in the
**current mode's terms** — useful for teaching and for confirming a Custom variant's rules at the table.
- Content is **generated from the active config**, paraphrasing the Momir avatar's activated ability (don't
  reproduce the card text verbatim — paraphrase, per §10):
  - *Classic:* "{X}, discard a card: create a token copy of a random **creature** with mana value X. Once
    per turn, at sorcery speed (your main phase, empty stack)."
  - *Custom:* swaps "creature" for the **allowed types** (e.g. "a random **creature, instant, or
    enchantment**"), and appends the **land rule** when land generation is on: "or, for X = {landCost},
    a random nonbasic land." Reflects the MV cap and any banlist if set.
- State the constants explicitly: **once per turn, sorcery speed**, **discard a card every activation
  (including X = 0)**, **tokens are copies** (so they cease to exist on leaving play).
- *Classic* may also show the official **Momir Vig, Simic Visionary Avatar** card image (via Scryfall) for
  flavor — compliant display, same as any card image (§10).
- This is reference only; the app doesn't enforce the once-per-turn / discard rules (physical play + your
  basic-land deck handle them).

### Search & Print (permanent companion feature, resolved)
Beyond the random generator, a **search/browse mode to find any card and print/reveal it** — not random.
- **Scope:** searches the **whole DB**, including `rng_eligible = false` rows — i.e. **tokens and emblems**
  too (for the common case where a generated card makes a "2/2 with prowess" or similar and you need the
  physical token). Same compact-token render + flip + print pipeline as a generated card.
- Search by name/type/text; tap a result to reveal/print. Useful as a companion utility during play.
- **IP posture note:** this makes the app **explicitly a general proxy printer**, not just a format
  companion — the higher-exposure path (§10/§13). Accepted as a deliberate choice, with **TestFlight /
  personal distribution** as the fallback if the public Store objects.

### Printing any card type — non-permanents are a toggle, never required (resolved)
Print is **available** for every card type, but **never forced**. Instants/sorceries — which the house rule
"casts" rather than tokens — are governed by a **"Auto-print instants & sorceries" toggle (default off)** so
they don't silently eat paper on ephemeral spells. Independent of that toggle, **every revealed card has a
manual Print action**, so you can always print one on demand (or skip it). So: permanents auto-print as
usual; non-permanents auto-print only if you opt in; and anything is one tap to print or not. No type is ever
print-blocked or print-required.

### Printers & Paper (in-app hardware + affiliate section)
A dedicated **"Printers & Paper"** screen (reachable from settings / the pairing nudge) that lists
**compatible hardware** — the MX06 and known-good GB01/GT01-family models — and **thermal paper/consumables**,
with **affiliate links** to both (§10). Doubles as genuinely useful guidance ("what works / where to buy
more rolls") and the app's monetization vector. Optional, never gates anything.

### Visual design (v1 — neutral, no flavor)
No thematic styling in v1; the goal is **correct, legible layouts**. Guiding principle: **keep the chrome
neutral/achromatic so the mana symbols and card art are the only color** — that makes the WUBRG symbols pop
and reads as intentional rather than busy.

**As built (ADR 0016):** the app follows the system in light and dark rather than shipping its own palette.
Semantic styles (`.primary`, `.secondary`, `.quaternary`, `.background`, `.separator`) and stock SwiftUI
controls do the work; `Theme.swift` holds only the accent and the reveal scrim.
- One restrained accent (buttons/selection) — a desaturated indigo `#6E7BF2` (neutral, premium); WUBRG come
  from the mana symbols, not the chrome.
- The full-screen reveal keeps a dark scrim in **both** appearances — a revealed card is photographic
  content and wants a dark surround.
- Honor Dynamic Type, generous tap targets, high contrast (WCAG AA), full-bleed card on reveal.

Thematic/flavor theming is **deferred** (§9). It has now been tried and reverted twice (ADRs 0015, 0016);
if it comes back, it should be a decision with an ADR behind it, not accretion.

---

## 8b. Engineering best-practice defaults
Standard defaults chosen for a clean, minimal fan-app footprint: **privacy** = no accounts, "no data collected" App Store privacy label, disclose Scryfall/image fetches; **background/BLE** = correct CoreBluetooth lifecycle + clean cancel on backgrounding; **testing** = the strategy in §12 (engine unit tests, golden-image render tests, BLE mock); **no third-party SDKs/accounts/ads.**

---

## 9. Settings (game + device)

Game: **game mode** (Classic Momir / Custom) · **allowed types set (Custom)** · **color pool (Custom:
W U B R G C, subset/"castable" semantics; default all)** · **rarity filter (Custom)** · **land cost** (the
single CMC at which a random nonbasic land is offered; default 4) + land bucket on/off (Custom) · **CMC range
0…max-MV cap** · type selection (single / multi / All) · **format-legality (Custom: Standard/Pioneer/Modern/
Pauper/Legacy/Vintage/Commander/all + include-banned)** · optional banlist (Custom, empty by default) ·
history length. (No reroll setting — picks are locked.)
A **"How Momir works" reference** (mode-aware, §8) is reachable from the generate screen.
History: review last N generated, with a **Purge / "New game"** action to clear it for a fresh game.
Device: printer darkness/energy · **mana cost as symbols or text** · **include card art (on) or text-only
(= art-stripped mode)** · **auto-print instants & sorceries (default off; manual print always available)** ·
**text size S/M/L (ticket length grows to fit)** · **proxy length (Condensed / Card-height / Fit-to-text)**
· fold mode for DFCs · mana-symbol height · paper feed length · model.
Data: DB version / "check for card updates" · re-download.
Support: **affiliate links** to compatible printers and paper (§10) — optional, gates no functionality.
(Tip jar deferred — not in v1.)

**Deferred (designed-for, not built in v1):** number of players + "which player # is generating"
(history schema already carries optional `player_no`) — **top fast-follow** for screen-only board tracking;
a super-basic life tracker; UI theming; **shareable game-config codes/QR** (sync a Custom variant across a
playgroup — planned, not v1); **localization** (note: non-English printed cards would change the DB source
from oracle_cards toward larger multilingual bulk files);
**graveyard / recursion tracking** — when playing screen-only (no paper pile), there's no physical
graveyard, so cards with flashback/escape/disturb/jump-start/etc. are easy to lose track of; a per-game
"graveyard" list of used cards (with a recast affordance) would help. Note a rules nuance to settle for the
variant first: real Momir tokens *cease to exist* when they leave play, so graveyard recursion only matters
if you house-rule generated cards as real cards rather than token copies. (No end-game stats screen — players
just scroll history to confirm before New game.) Keep these out of v1 but don't architect anything that
blocks them.

---

## 10. Monetization & IP (resolved: free app, affiliate only)

The app is **free**, monetized only by **affiliate links to compatible printers and thermal paper/
consumables**, surfaced via the in-app **"Printers & Paper" section** (§8) — paper is the recurring purchase,
so it's the better long-tail than a one-time printer link. (**No tip jar in v1** — deferred; see note below.)
This is the cleanest posture and clears the main constraints:
- **Scryfall:** their terms forbid *requiring* payment/subscription/account in exchange for access to their
  data. Outbound affiliate links gate nothing, so you're inside the rule. Also: don't imply
  Scryfall/WotC endorsement, and don't crop/distort/recolor/watermark the official card images you display.
- **WotC Fan Content Policy:** non-commercial fan tools are tolerated; a free app fits the posture. Keep the
  prominent "unofficial — not affiliated with / endorsed by Wizards of the Coast or Hasbro" disclaimer that
  every companion app (ManaBox, etc.) carries.
- **App Store:** include the disclaimer; outbound affiliate links are fine. Don't market it as official.

Guardrails to stay clean:
- Affiliate links must **never unlock functionality** — everything works without anyone clicking them.
- The on-screen **reveal uses the unmodified official image** (compliant display); the printed token is a
  personal compact derivative (oracle text retyped, art cropped) — fine for a free fan tool.
- Affiliate disclosure where the platform/law requires it (e.g., Amazon Associates terms, FTC).

**Concrete compliance to-dos (easy to forget):**
- **Host a privacy policy URL.** App Store Connect requires one for every app even when the privacy label is
  "no data collected." A one-page GitHub Pages doc stating no collection/no tracking satisfies it.
- **Fan Content Policy — honest framing:** a free tool with hardware affiliate links is *tolerated* the way
  other companion apps operate, but affiliate revenue isn't strictly "non-commercial," so treat this as a
  tolerated gray area, not an explicit blessing. The art-strip (text-only) toggle and TestFlight remain the
  levers if WotC/Apple ever object (§13).
- **If a tip jar is added later (deferred):** it must use **StoreKit In-App Purchase** (consumable), not an
  external payment link — Apple only allows external donation links for registered nonprofits. (Affiliate
  links to *physical goods* stay fine as outbound web links.)

This is not legal advice, but free + hardware affiliate is the same model comparable MTG companion apps use,
and it removes the data-access and paid-reproduction problems entirely.

### Personal-use disclosure (Search & Print posture)
Show a brief **disclosure** (first run + an About/Printers & Paper footer): *prints are **personal novelty
copies** for cards you **own**; thermal slips are **not reproductions/reprints**, not for sale, and not for
sanctioned tournament play.* This is a standard proxy/playtest-tool posture and meaningfully strengthens the
personal-use framing. Two genuine risk-reducers beyond the words:
- **Thermal ≠ counterfeiting.** Counterfeiting (deceptive reproductions meant to pass as genuine) is the
  serious concern; a curly thermal slip can't pass as a real card, so the residual issue is just ordinary
  copyright on **art/text** — the milder, tolerated-fan-tool zone.
- **Art-strip lever already exists.** The copyrighted *artwork* is the sensitive part; the existing
  **text-only print toggle (§8) IS the art-stripped mode** — no new feature needed if you ever want to dial
  risk down. Art-on is fine for personal/friends use; the lever's just there.

---

## 11. Open questions / decisions

**Resolved**
- ~~MDFC MV bucketing~~ → per-face, layout-aware (§5). Bill by the selected face's MV.
- ~~Land library~~ → basics = physical deck (never generated); app land bucket = nonbasic lands only,
  uniform random, gated by configurable cost.
- ~~App role~~ → screen is source of truth/reference; print is a secondary token. Reveal adds a
  Scryfall rulings quick-access (§8).
- ~~X spells~~ → exclude pure-X costs; keep X-plus-pips, bucket by non-X cost, generate at X=0 (§3).
- ~~Game modes / card pool~~ → **Classic Momir** + **Custom**; Custom pool scope = Standard or
  Banned-inclusive (§5).
- ~~Type selection~~ → single / multi-select / **All** (any legal nonland card at that MV) (§5).
- ~~Mana symbols~~ → real symbol glyphs, scaled; vector on screen, rasterize+threshold on print (§8).
- ~~Oracle overflow~~ → auto-shrink then truncate with "full text in app."
- ~~Flavor text~~ → excluded from the print; optional on the reveal.
- ~~Multiplayer~~ → **none in v1**; single shared device, anyone generates. History schema keeps optional
  `player_no` for the future per-player feature.
- ~~Monetization~~ → **free**, printer/paper affiliate links only; tip jar deferred; nothing gated (§10).
- ~~History~~ → review last N + **Purge/"New game"** to reset for a fresh game (§9).
- ~~Reveal timing~~ → **print first**, reveal locked until the printer confirms done, then a deliberate
  flip/swipe gesture reveals the real card (§8).
- ~~Printer scope~~ → **build the PrinterModel abstraction now**; MX06 is the only tested profile in v1
  (cheap insurance for the GB01/GT01 family later).
- ~~History interaction~~ → **tap a history entry to re-print** (no new roll) and **save/share the token as
  an image**; both cheap and clearly useful.

- ~~Reveal timing~~ → **print first**, reveal locked until the printer confirms done, then a deliberate
  flip/swipe gesture reveals the real card (§8).
- ~~Printer scope~~ → **build the PrinterModel abstraction now**; MX06 is the only tested profile in v1.
- ~~History interaction~~ → **tap a history entry to re-print** (no new roll) and **save/share the token as
  an image**.
- ~~Rerolls~~ → **none; picks are locked.** You get what you get.
- ~~Default banlist~~ → **none; raw pool.** No power-level or token-safety auto-bans (only structural
  exclusions). Editable banlist mechanism exists in Custom but ships empty.
- ~~Nonbasic land scope~~ → **all nonbasics, uniform random.**

**All design questions resolved.** Remaining items are deferred features below; the spec is build-ready.

**Deferred (architected-for, not in v1):** player count + "which player # is generating"; super-basic life
tracker; dark/clean Magic-themed UI polish (v1 ships clean dark, theming experiments later); **tip jar**
(affiliate-only in v1; if added, StoreKit IAP per §10); **random/alternate art** per pull (needs all-prints
data per §3); graveyard/recursion tracking, shareable config codes/QR, and localization.

---

## 12. Build order

1. **DB preprocessor CLI** (download bulk → filter → slim SQLite) + schema.
2. **CardDB package** (GRDB models, queries by MV/type, update checker).
3. **GameEngine** (buckets, RNG, filters, history) — testable without UI or printer.
4. **Rendering** (token layout → 384px 1-bit bitmap; mixed dither/threshold; DFC fold).
5. **Printer** (CoreBluetooth transport + protocol commander; port lattice/CRC8 from rbaron/catprinter).
6. **SwiftUI app** (generate flow, reveal, history, settings, printer pairing).
7. Polish: odds display, banlist editor, provably-fair seed, accessibility (VoiceOver/Dynamic Type).

### Things people forget (worth front-loading)
- Print **preview** before committing paper.
- **Re-print last** / save token as image / share sheet.
- **Offline-first** (DB + cached art) so it works at a table with no signal.
- Printer **reconnect / low-battery / out-of-paper** handling.
- Mixed **threshold-text + dithered-art** pipeline (don't dither text — it turns to mush).
- A **"feel-bad" banlist** seeded with known token-hostile cards.
- **Testing:** engine unit tests (X-rule, per-face bucketing, no-repeat, land-CMC gating, empty buckets);
  **golden-image tests** for the 1-bit render pipeline so layout tweaks don't silently regress; a **BLE mock**
  so the printer layer is buildable/testable without hardware.

---

## 13. Known risks & weak points (be clear-eyed)

- **"Token copy of any type" isn't well-defined by MTG rules — the core conceptual crack (resolved via house
  rule, experimental).** Classic Momir is creatures-only because "create a token copy" works cleanly only for
  permanents. House rule (§5, stated on the rules-reference screen §8): **permanents → create a token copy;
  instants/sorceries → cast a copy once.** Accepted limitations under the raw-pool stance — the table
  adjudicates, the app doesn't pre-filter:
  - **Auras** with no legal target die on arrival (frequent dead pull).
  - **"When you cast"/storm/magecraft/cast-triggers** never fire on token *creation*.
  - **Battles/Sieges** drag in the protector/defeat subsystem — heavy to adjudicate off a random pull.
  - **X→0** permanents (e.g. an `{X}{G}` hydra) often arrive as duds.
  - Groups who dislike this can narrow the Custom **allowed-types** set. Treat the whole any-type layer as
    experimental and tune with playtesting.
- **Thermal legibility of text-heavy cards.** ~48 mm @ 203 DPI struggles to print wordy planeswalkers / long
  creatures readably. Mitigation: the **text-size + fit-to-text length** settings (§8) let wordy cards run
  longer for legibility; tune real defaults after MX06 testing. Simple cards print great regardless; the
  screen remains source of truth.
- **Printer friction is real.** Cheap BLE printers drop/sleep/re-pair awkwardly; prints are slow; paper
  curls and **thermal fades over weeks**. Novelty can wear off in a long, high-volume game. Condensed mode +
  graceful fallbacks help; set expectations.
- **Distribution risk is concentrated in the printing feature — and is now higher by choice.** Adding
  **Search & Print** makes the app explicitly a general proxy printer (find any card/token and print it), not
  just a format companion — the closest fan category to the proxy line both Apple's IP review and WotC care
  about. **Accepted deliberately**, with **TestFlight / personal distribution** as the fallback (the user is
  fine with this), so the app can ship and be used regardless of public-Store outcome.
- **Variance/balance.** Raw pool + any-type + any-CMC is far swingier than classic Momir's symmetric creature
  pool (one player rolls a bomb, another a dead Aura). A deliberate "no-nanny" trade, not a bug — but name it.
- **Companion must be first-class, not an afterthought.** Printing is the ideal experience, but the on-screen
  companion is **critical**: in screen-only play the app is the *only* record of what's been generated, so
  history must be polished, persistent, and clear. **Implication:** per-player "who controls what"
  tracking — currently deferred — is the **highest-value fast-follow** precisely because screen-only play
  needs it to track board state; consider promoting it to v1.1 ahead of other deferred items.
- **Simulated-gambling age rating.** Apple's age-rating questionnaire asks about *simulated gambling*; a
  slot-reel roll could flag it and raise your rating. Keep the roll clearly non-wagering (no currency, no
  stakes) and answer the questionnaire carefully at submission (verify current wording then).
- **Background-BLE / mid-print interruption.** iOS suspends backgrounded apps + BLE; backgrounding mid-card
  or a printer drop yields a partial/stalled print. Define recovery (clean cancel, reprint-from-history) and
  declare appropriate CoreBluetooth background behavior.
- **DB-update edge cases.** History references `oracle_id` → handle errata'd/removed cards gracefully; do
  schema migrations when the slim-DB format changes between app versions; prompt update if the bundled seed
  DB is stale at install; a failed/corrupt download must **keep the old DB**, never brick the app
  (checksum-verify before swapping).
- **Preprocessor must fail safe on new sets.** New layouts/card types (the next "battle") shouldn't silently
  mis-bucket or drop cards — log unknown layouts, default safely, and have the scheduled CI job **alert on
  anomalies** (e.g. a sharp card-count drop).

### Resolved this round
- **Search / "print any card" mode** → **added as a permanent feature** (incl. tokens/emblems); proxy-printer
  IP posture accepted with TestFlight fallback (§8/§10).
- **Format-legality axis in Custom** (Standard/Pioneer/Modern/Pauper/Legacy/Vintage/Commander/all) → added (§5).
- **Print any type incl. non-permanents** → allowed (paper-suck, user's choice) (§8).
- **Calibration** → no dedicated flow; tune darkness by normal use (§7).
- **Connectivity** → keep app awake; verify BLE before every print + auto/manual reconnect (§7).
- **DB updates** → pull on set launch + manual check (§3).
- **No end-game summary** → history scroll + New game/Purge is enough.
- **Privacy/testing/no-SDKs** → standard best-practice defaults (§8b, §12).

### Cheap wins captured in spec
- Rarity axis (**Pauper Momir**), color axis, and **format-legality axis** in Custom (§5); **Search & Print**
  incl. tokens/emblems (§8); paper + printer affiliate via the in-app **Printers & Paper** section (§8/§10);
  shareable game-config codes/QR (deferred — planned, not v1, §9).

### Experience/design questions — resolved this round
1. **Per-type semantics** → house rule: permanents create a token copy, instants/sorceries cast a copy once
   (experimental; §5).
2. **CMC picker** → simple **−/value/+ stepper**, range 0…cap (§8).
3. **The "roll"** → reel of Momir card-backs decelerating to a stop (loot-box/slot/gacha feel), skippable +
   reduce-motion aware, honest juice (§8).
4. **Repeats** → **"no repeats per session" is an option** (sampling without replacement until New game);
   default off (§8).
5. **First-run teaching** → keep the mode-aware "How Momir works" reference, reachable from generate (§8).
6. **No dead ends** → show eligible count + disable Get Card at 0 (or notify on attempt) (§8).
7. **Legibility / ticket length** → text-size S/M/L with ticket length growing to fit; tune defaults after
   MX06 testing (§8).
8. **Distribution** → TestFlight / personal use accepted as fallback if the public Store balks (§13).

---

## 14. Build details still to nail (data fidelity, rendering, assets, naming)

**Data fidelity (correctness):**
- **Card types are a set, match-any** (§4) — an Artifact Creature is in both buckets. Parse `type_line`
  correctly: strip supertypes (Legendary/Snow/Basic/World) and post-em-dash subtypes; keep card types.
- **Non-numeric P/T & loyalty** — handle `*`, `1+*`, `X` etc. as text, not integers (Tarmogoyf-likes).
- **Mana-cost edge tokens** — hybrid `{G/W}`, twobrid `{2/U}`, Phyrexian `{U/P}`, snow `{S}`, `{C}`; both
  symbol and text modes must render them.

**Print rendering quality:**
- **Oracle text is templated, not a string dump** — line breaks between abilities, loyalty abilities
  (`[+1]`/`[−3]`), saga chapters. Add a **"strip reminder text" toggle** (the italic parentheticals) — a big
  space/paper saver experienced players don't miss.
- **Pick & embed a condensed, highly-legible font** tuned for 203 DPI small text (not the system default) —
  materially changes whether wordy cards print readably.
- **Parameterize the renderer by width** (don't hardcode 384px) so a future 576px/80mm printer "just works"
  via the PrinterModel abstraction.
- **Print preview** before sending (a setting) — avoids wasting paper on a bad render.

**Assets & where each comes from:**
- **Mana symbols** (WUBRG, {C}, generic numerals, {X}, hybrid/twobrid/Phyrexian/snow) → **Andrew Gioia's
  "Mana" font, SIL OFL 1.1** — bundle it; render as **vector glyphs on screen** and **rasterize for print**
  (§8). The symbols are WotC *marks*; the font is the community OFL asset (standard fan-app posture). Its
  companion **Keyrune** font (also OFL) covers **set symbols** if ever wanted — *not needed for v1*.
- **Card back / reel graphic** → **original art we design** (the official back has no clean source and is
  WotC IP — see §8). One static back covers the face-down state, the flip "side 2" of single-faced cards, and
  the roll reel.
- **Thermal print body font** → an **open-licensed (OFL/Apache) condensed** font chosen for 203 DPI
  legibility (e.g. a condensed grotesque or a purpose-built bitmap font); bundle it. Final pick after test
  prints on the MX06 (§8). On-screen text uses the **system font (SF Pro)**.
- **UI iconography** (flip, print, search, settings, +/− stepper, status chips) → Apple **SF Symbols**
  (system, free — no asset work).
- **App icon + (optional) wordmark** → original design; the wordmark must be non-infringing.
- **Sound + haptics** → short original **tick/whoosh** files for the roll (mute toggle, respect the silent
  switch) and haptics (respect system settings).
- **Card art & the Momir Vig avatar image** → fetched from **Scryfall** at runtime and cached (§3) — not a
  bundled asset.

**Naming & compliance:**
- **App name = Meowmir** (ADR 0016, superseding ADR 0015 "Darkest Ritual" and ADR 0006 "Vigorish"). Bundle
  ID `com.pargee.meowmir`. The name is descriptive — meow + Momir — rather than evocative of a card, which
  is a deliberate correction: both earlier names dragged the UI toward a theme the spec had deferred.
  The Fan Content disclaimer below stays load-bearing regardless, because "Momir" is WotC IP. Do a final
  USPTO TESS + live App Store glance before any public launch.
- The project ships as **source on GitHub for self-deployment**, not as a store listing, so App Store
  title/rating constraints are advisory here rather than binding.
- **Attribution is required, not optional:** a **Credits/Acknowledgments screen** with "powered by Scryfall"
  (their terms), the OFL mana-font credit, and OSS licenses (GRDB, the catprinter port, etc.).

**Smaller polish:**
- **Named local Custom presets** ("R/G Momir," "Pauper Momir") for one-tap variant switching (the in-v1
  cousin of the deferred shareable config codes).
- **Define "session" precisely** = since the last New game / Purge — anchors both no-repeats and history.
- **Color selector uses the real mana symbols** — the W U B R G **and {C} colorless** glyphs (already
  rendered for costs, §8). Their distinct *shapes* (sun / water-drop / skull / fireball / tree / diamond) make
  them legible without relying on hue, so the symbols themselves *are* the colorblind solution — no flat color
  swatches or bare letters needed. Colorless ({C}, the Wastes color) is a first-class option.
- **Printer auto-power-off** is expected (its own idle timer, independent of keep-app-awake); the pre-print
  connectivity check + reconnect (§7) already covers it.
- **iCloud/standard backup** preserves history/settings across devices for free (no accounts); fine for v1.

---

## 15. Acceptance criteria per build phase

Testable "definition of done" for each §12 phase. Phrasing is given/expect; each bullet should become a unit
or golden test where possible. Build in this order; don't advance until a phase's criteria pass.

### Phase 1 — Preprocessor CLI (Scryfall bulk → slim SQLite)
- Downloads `oracle_cards`, emits the §4 schema; **one row per `oracle_id`** (e.g. exactly one "Lightning Bolt").
- **`card_types` is a parsed set:** "Legendary Creature — Goblin" → {creature}; "Artifact Creature — Golem"
  → {artifact, creature}; "Tribal Instant — Arcane" → {kindred, instant}. Supertypes (Legendary/Snow/Basic/
  World) and post-em-dash subtypes are stripped.
- **X-spell rule:** mana_cost of only `{X}`/`{X}{X}` (Endless One, Walking Ballista) → **excluded from RNG**;
  `{X}{G}` / `{X}{R}` (Fireball) → kept, `mana_value` computed from non-X pips (Fireball = 1).
- **MDFC mana_value = front face;** `card_faces` rows exist (face_index 0/1) for transform/modal_dfc.
- **`rng_eligible = false`** for layouts {token, emblem, planar, scheme, vanguard, art_series,
  double_faced_token}, set_type {funny, memorabilia}, and **digital-only cards** (`digital==true`,
  set_type `alchemy`, `A-` names); rows **remain present** (searchable). (Assert: an Alchemy rebalanced card
  is searchable but never rolled.)
- Non-numeric P/T stored as text ("*", "1+*", "X"); `rarity`, `legalities`, `colors`, `color_identity`
  populated.
- Output **~25–35 MB**, gzips to ~5–8 MB; emits `manifest.json` (version, date, checksum).
- **Deterministic** given the same input (enables golden tests); **defensive** on unknown layouts (logs,
  doesn't crash) and **alerts if card count drops sharply** vs the prior build.

### Phase 2 — CardDB (GRDB)
- Opens the bundled seed DB read-only; cold query latency negligible (<~50 ms typical).
- **Filtered count + fetch** by: mana_value, card_types (match-ANY), color pool (subset), rarity,
  format-legality, banlist; `rng_eligible` honored for generation, **ignored for Search**.
- **Color subset correctness:** pool {R,G} returns colors ⊆ {R,G} (mono-R, mono-G, R/G), excludes any card
  with an off-color pip; colorless included when colorless is selected/allowed. (Assert with named cards.)
- `eligibleCount(filters)` returns the exact bucket size (drives odds display + empty-bucket disable).
- **Update checker:** compares local vs remote manifest; downloads, **verifies checksum**, atomic swap;
  on corrupt/failed download **keeps the old DB**; handles schema-version mismatch via migration.
- **Search** by name substring / type / oracle text; returns tokens & emblems too.

### Phase 3 — GameEngine (no UI, no printer)
- **Uniform selection:** over many draws from a bucket, per-`oracle_id` frequency is ~uniform (statistical
  test) — independent of print count.
- **Per-face, layout-aware:** a creature//land MDFC appears in the **creature** bucket at front-face MV and
  **not** in the land bucket; selecting "instant" can return an instant//land MDFC billed at the instant
  face's MV; transform/flip/saga-transform bucket by **front face only**.
- **Land:** offered **only when CMC == landCost**; uniform over nonbasic lands; "All" never returns a land;
  basics never generated.
- **CMC 0** returns real 0-cost cards (Ornithopter/Moxen), never the excluded pure-`{X}` cards.
- **No-repeats-per-session:** when on, a session never repeats an `oracle_id` until reset; on bucket
  exhaustion returns a defined "no more unique" result (not a crash/dead-end).
- **No reroll path** that re-draws "for free" — each generate is an independent, logged event.
- Result is **annotated** "create token" (permanent) vs "cast a copy" (instant/sorcery) for the rules text.
- Banlist and format-legality filters provably exclude the right cards; history append/cap/purge works;
  `player_no` field present but unused.

### Phase 4 — Rendering (card → 1-bit raster; on-screen card)
- Produces a **width-parameterized** 1-bit raster (default 384px); **golden-image tests** on sample cards.
- **Mixed pipeline:** art region dithered (Atkinson/FS), text region **threshold** (crisp) — verified by
  golden image (text never dithered).
- **Mana parsing** covers numerals, WUBRG, {C}, {X}, hybrid {G/W}, twobrid {2/U}, Phyrexian {U/P}, snow {S};
  renders as **glyphs** (symbol mode) or **text** (text mode), including **inline** symbols in oracle text.
- Honors toggles: **art on/off**, **symbols vs text**, **text size S/M/L** (raster grows in length),
  **proxy length** Condensed/Card-height(~700px@203dpi)/Fit-to-text, **strip-reminder-text**.
- **DFC:** transform → both faces with **fold mode** (face B rotated 180° + fold line); modal_dfc/adventure/
  split → selected/single face only.
- Oracle text **templated** (ability line breaks, loyalty `[+1]`/`[−3]`, saga chapters); **no flavor text**;
  overflow auto-shrinks to a floor then truncates "… (full text in app)"; non-numeric P/T renders.
- On-screen card view uses the **same model**, vector symbols, supports the **flip** (back / other face).

### Phase 5 — Printer (CoreBluetooth + protocol)
- Scans/finds `MX06` (and family) by name; connects; discovers `ae01` (write) / `ae02` (notify).
- **Commander golden bytes:** packet = `0x51 0x78 cmd len … crc8 0xFF`; CRC8 matches reference vectors;
  full **print sequence** (init → bit-reversed 48-byte rows honoring `ae02` pause/resume → finalize) matches
  a recorded reference stream.
- **BLE mock** lets the entire print flow run in tests (capture byte stream, assert order/contents) — no
  hardware needed.
- **Pre-print connectivity check**; auto-reconnect on drop; manual Reconnect; partial-print → offer reprint.
- Energy/darkness applied; out-of-paper/low-battery surfaced; **PrinterModel abstraction** (width param;
  MX06 profile; unknown-device test path); clean cancel on backgrounding; keep-awake while active.

### Phase 6 — SwiftUI app (core loop)
- **Generate screen:** CMC −/+ stepper (0…cap), type control (single/multi/All, Custom), color pips (Custom),
  **Land chip appears only at CMC==landCost**, eligible count shown, **Get Card disabled at 0**.
- **Get Card →** reel roll (~1–1.5 s, **tap-to-skip**, reduce-motion instant) → **face-down** → **manual tap
  to reveal** (never auto) → full image + oracle/flavor + **Rulings** → **flip** available. Print fires in
  **background** when a printer's connected; **print/screen-only** toggle + status chip behave per §8.
- **History:** last N; tap → detail (reveal/flip/**reprint**/save-share image); **Purge / New game** resets
  session (and no-repeat set).
- **Settings** wired for all game/device/data/support options; **Rules reference** (mode-aware) reachable;
  Classic↔Custom switch works; onboarding lands on Play screen screen-only with a dismissible printer nudge.

### Phase 7 — Full-feature / polish
- **Search & Print** (whole DB incl. tokens/emblems → reveal/print); **Printers & Paper** affiliate section.
- Custom axes UI complete (allowed types, color, rarity, format-legality, MV cap, land cost, banlist editor,
  **named presets**); odds/eligible-count display; provably-fair seed reveal.
- **Credits/attribution** (Scryfall + OFL font + OSS) and **personal-use disclosure** (first run + footer).
- Accessibility: VoiceOver labels, Dynamic Type, reduce-motion, mana-symbol shapes, color-chip symbols;
  privacy label "no data collected."

---

## 16. SwiftUI screen flow

### Navigation map
Root **TabView**: **Play** · **Search** · **History** · **Settings**. The card moment (roll → reveal → flip)
is a **full-screen `CardStage`** presented over Play (and reused from History/Search detail). Pairing,
Printers & Paper, Rules reference, Credits, and the disclosure are pushed views or sheets.

```
TabView
├─ Play  ──(Get Card)──▶ CardStage (fullScreenCover)   ← reused by Search/History detail
│    └─ toolbar: Rules reference (info), Printer status chip
├─ Search ──(tap result)──▶ CardStage
├─ History ──(tap row)──▶ CardStage (with Reprint/Save)
└─ Settings
     ├─ Game (mode + Custom axes, banlist editor, presets)
     ├─ Printer (pair, darkness, art/symbols/text-size/length/fold, model, reconnect)
     ├─ Data (DB version / check for updates)
     └─ Support (Printers & Paper) · About/Credits · Disclosure
```

### Screen-by-screen
- **Play (root).** Mode pill (Classic/Custom) · printer-status chip · **CMC stepper** · **Type control**
  (Custom: chips or "Type ▾" sheet) · **Color pips** (Custom) · conditional **Land** chip · **eligible
  count** · **Get Card** (disabled at 0) · **Print/Screen-only** toggle. Toolbar: info (Rules reference).
  Classic hides type/color controls.
- **CardStage (full-screen).** State machine: `rolling` (reel decel; tap = skip) → `faceDown` (back/pack
  graphic; print fires here if connected) → `revealed` (full card image, oracle/flavor, Rulings link,
  on-screen **QR** to the Scryfall page, **flip**
  icon, Reprint, Save/Share, Done). Never auto-advances past `faceDown` — reveal is a manual tap. Honors
  reduce-motion (skip `rolling`).
- **Search.** Search field → results (name/type/text, incl. tokens/emblems) → tap → CardStage (reveal/print).
- **History.** List of last N (mini card, MV, time) → tap → CardStage with **Reprint**/**Save**. **Purge /
  New game** button (confirms) clears history + no-repeat set.
- **Settings.** Grouped forms as in the nav map; Custom-only rows hidden in Classic; **named presets**
  picker; **Printers & Paper** (affiliate links); **About/Credits** (Scryfall + OFL + OSS) and the
  **personal-use disclosure**.
- **Printer pairing (sheet).** Scan list → connect → status; manual **Reconnect**.

### App state (single source of truth)
`@Observable AppModel` holding: **GameConfig** (mode + Custom axes), **Selection** (cmc, types, colors),
**Session** (history ring buffer, drawn-`oracle_id` set for no-repeat, started-at), **PrinterState**
(connection, model, print settings, print/screen-only intent), **DataState** (DB version, update status).
`GameEngine`, `CardDB`, `PrinterService`, `Renderer` injected as dependencies. Views are thin; all rules live
in `GameEngine` (keeps Phase-3 tests authoritative). Persist GameConfig/Session/PrinterState locally (and via
standard iOS backup); nothing leaves the device.

### Key reusable components
`CMCStepper` · `TypeControl` (adaptive chips/sheet) · `ColorPips` (real mana symbols incl. {C}) ·
`EligibleCountLabel` · `GetCardButton` · `ReelView` (decelerating card-back reel, skippable, reduce-motion) ·
`CardStageView` (the state machine above) · `CardView` (on-screen render, vector symbols, flip) ·
`PrinterStatusChip` · `HistoryRow` · `RulesReferenceView` (mode-aware). The on-screen `CardView` and the
print `Renderer` share one **CardModel** so screen and paper never diverge.
