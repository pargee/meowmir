# ADR 0014 — Search ranking & Phase-7 polish decisions

- **Status:** Accepted
- **Date:** 2026-06-04
- **Spec ref:** DESIGN.md §5, §8, §10, §14, §15 (Phase 7)

## Context
Phase 7 is the final polish: Search & Print, the Custom axes UI, provably-fair seed, named presets, art
fetch/cache, credits/disclosure, and accessibility. Two points needed a recorded decision.

## Decision
- **Search typeahead = ranked prefix + substring on the card name** (`SearchRanker`): exact > prefix >
  word-start > substring, tie-broken by shorter name then alphabetical; instant, debounced (150ms), top-N
  dropdown, tap → CardStage. **No fuzzy/typo tolerance and no FTS5/trigram index in v1** — chosen explicitly
  over heavier options as the best fit for the ManaBox/TCGplayer feel at this scale (30k cards, in-memory
  rank over a `LIKE %q%` prefilter on a name index). FTS5/fuzzy can layer on later without changing the API.
  Search includes tokens/emblems (ignores `rng_eligible`).
- **Provably-fair** (`ProvablyFair`) derives the per-pull RNG seed from the first 8 bytes of
  `SHA-256(serverSeed:clientSeed:nonce)` and composes with the existing seeded `generate(using:)` — the
  engine needs no special path. The server seed rerolls on New game; the reveal string lets the table verify.
- **Named presets** (`GamePreset` + `PresetStore`) persist Custom configs as JSON (UserDefaults-backed in the
  app, injectable for tests). Required making `GameConfig`/`ColorPool`/`Color`/`ColorlessMode`/`FormatLegality`
  `Codable`.
- **Art pipeline** (`ScryfallArtProvider`) fetches each card's art **once** and caches it to disk keyed by
  `oracleID-face-kind`; offline cache-miss → nil (text-only print / placeholder reveal). The network fetch is
  injected so the cache behavior is tested without the network. `ArtKind` distinguishes `art_crop` (print)
  from `full` (reveal). Print currently wires `.artCrop`; loading the full image into the reveal view is the
  one remaining UI hookup.
- **Accessibility**: reduce-motion (reel → instant face-down) is honored; color pips carry VoiceOver
  labels/selected traits (shape + letter + name = colorblind-safe); the CMC stepper is an adjustable element.
  Dynamic Type / VoiceOver across all views is exercised on device.

## Consequences
- Image sizes stay at `art_crop` + `normal` (the `small` thumbnail tier is deferred, per project memory).
- The credits/attribution, personal-use disclosure, and Printers & Paper affiliate screens are present;
  affiliate URLs and the privacy-policy URL are placeholders to fill at launch. The printer **pairing**
  scan/connect/reconnect UI is stubbed in the view and wired to `PrinterService` in the Xcode wrapper.
