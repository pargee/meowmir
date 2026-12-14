# ADR 0010 — GameEngine bucketing, RNG, and session semantics

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §5, §6, §15 (Phase 3)

## Context
Phase 3 builds the pure rules engine on top of CardDB: uniform picks, per-face/layout-aware bucketing,
land gating, no-repeat, history, and the create-token/cast-copy annotation — all testable without UI or
printer.

## Decision
- **Uniform pick** over `[PickCandidate]` (an `(oracle_id, face_index)` pair) using an injectable
  `RandomNumberGenerator` (`SeededGenerator`/SplitMix64 for deterministic tests; `SystemRandomNumberGenerator`
  in production). Oracle-dedup guarantees equal probability per distinct card.
- **Per-face bucketing without a preprocessor schema change.** Front faces come from CardDB's existing
  front-face SQL (the `card` table + `card_type_map`). The independently-chooseable **back faces** of
  `modal_dfc` / `adventure` / `split` are indexed in the engine: it reads those cards' `card_face` rows,
  computes each face's MV in-engine (`ManaValue`, mirroring the preprocessor), matches face type + MV, and
  applies the card-level axes (color/rarity/format/banlist/rng) in Swift (`CardMatch`) — cheap because the
  multi-face spell set is small. `transform`/`flip`/`saga` bucket by the front face only. Land faces of MDFCs
  never join a spell or land bucket.
- **Land bucket** = all nonbasic lands (`landOnly` + new `excludeBasic` CardQuery flag), uniform, color/rarity
  ignored (§6), reachable only when `selection.manaValue == config.landCost` and `landBucketEnabled`. "All"
  is always nonland; basics are never generated.
- **CMC 0 / pure-X** falls out of `rng_eligible` (the preprocessor already excludes pure-`{X}` cards), so the
  engine needs no special case.
- **No-repeat** is keyed by `oracle_id` (a card isn't repeated even via a different face). Exhaustion returns
  a defined `.noMoreUnique`; a genuinely empty bucket returns `.empty` — never a dead-end.
- **No free reroll:** the only entry point is `generate`, which always logs one `HistoryEntry`. History is a
  ring buffer (capacity-capped); `purge()` is New game. `playerNo` is carried but unused (v1).
- **Annotation:** a face whose types include instant/sorcery → `castCopy`; otherwise `createToken` (§5).

## Consequences
- Two small **additive** CardDB changes: `CardQuery.excludeBasic` and `CardDatabase.cards(layouts:)` — both
  backward-compatible (existing tests unchanged).
- `ManaValue` duplicates the preprocessor's mana-value logic in miniature; acceptable since the engine is the
  rules home. If a third consumer needs it, extract a shared module.
- `eligibleCount` counts front via SQL `COUNT(*)` + back via enumeration; `generate` builds the full
  candidate list. For very large buckets a future optimization is count-then-random-offset instead of
  materializing all front rows.
