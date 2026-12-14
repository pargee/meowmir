# ADR 0017 — Scryfall bulk is gzipped JSONL; drop non-gameplay filler rows

- **Status:** Accepted
- **Date:** 2026-08-12
- **Amends:** [ADR 0003](0003-local-slim-db-and-github-releases-updates.md)
- **Spec ref:** DESIGN.md §3

## Context
Two problems surfaced together while chasing "why is the newest set missing?".

1. **The preprocessor could no longer fetch anything.** Scryfall
   [announced on 2026-07-01](https://scryfall.com/blog/category/api) that bulk exports were moving from a
   plain JSON array at `download_uri` to a gzipped **JSONL** file at `jsonl_download_uri`, with both served
   until **2026-07-20**, after which the old files were retired. We were past that date, so
   `fetchOracleCards()` failed on `DecodingError.keyNotFound: download_uri` and the only way to build a
   database was to already have one. The bundled snapshot was from 2026-06-04.

   Note the failure mode: the app looked *fine*, because `cards.sqlite` is a gitignored build artifact that
   nobody had reason to rebuild. The data just quietly aged out.

2. **Non-gameplay rows were polluting Search.** Art Series cards (2,189 of them) were kept in the DB and
   merely marked `rng_eligible = 0`, so they couldn't be generated but did show up in search — rendering as
   "Card // Card", which reads like a bug. Resyncing surfaced a second, newer flavour of the same thing:
   `front_card` (291 theme cards, type line "Card"), plus ad cards and checklist halves recorded as tokens.

## Decision
- **Read `jsonl_download_uri` and gunzip it.** These are gzipped *files*, not transport-encoded responses, so
  URLSession hands them over compressed; `Gzip.swift` unwraps them using Apple's Compression framework
  (`COMPRESSION_ZLIB` is raw DEFLATE, so the gzip header/trailer are stripped by hand).
- `Pipeline.decodeCards` **sniffs the payload** and accepts gzip, JSONL, or a legacy JSON array, so `--input`
  keeps working with an older local dump and the test fixtures don't need regenerating. `download_uri` is
  still read as a fallback if it ever reappears.
- **Drop non-gameplay rows outright** rather than marking them ineligible, using a *content* rule: a card
  whose type line — across all faces — is empty or literally "Card" is not a gameplay object.

  This is deliberately not a list of layouts. `art_series` was known and handled; `front_card` then appeared
  and sailed straight through, because layout names are exactly the thing that keeps changing. "Has no type
  line" describes the whole class regardless of what Scryfall names it next. Tokens and emblems keep real
  type lines and stay — those are worth printing.
- `prepare` (an adventure-shaped creature/sorcery pair) joins `multiFaceSpellLayouts`, so both halves are
  independently rollable like `adventure`.

## Consequences
- 38,626 input rows → **35,951 emitted** (30,946 RNG-eligible). Against the June snapshot that's ~2,675 filler
  rows removed and ~1,000 genuinely new cards added.
- Search stops showing "Card // Card" entries. One row survives on purpose: `City's Blessing // Elemental`, a
  real two-faced token where only one side is a marker.
- The unknown-layout warning earned its keep — it's what flagged `prepare` and `front_card`. Worth reading on
  every resync rather than ignoring.
- **The staleness problem itself is unfixed.** There's still no scheduled rebuild: `UpdateChecker` and the
  OTA path from ADR 0003 exist in code, but the GitHub Releases pipeline that would feed them was never set
  up, so a self-deployer's data is only as fresh as the last time someone ran the preprocessor by hand.
  Scryfall's new `/cards/manifest` endpoint (same announcement) is the natural basis for incremental sync if
  that gets built.
