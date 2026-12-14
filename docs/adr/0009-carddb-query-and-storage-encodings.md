# ADR 0009 — CardDB query & storage encodings

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §4, §5, §15 (Phase 2)

## Context
Phase 2 must filter the slim DB by every §5 axis (mana value, match-any types, color subset, rarity,
format-legality, banlist) and support free-text search. The spec fixes the data model (§4) but leaves the
SQL-level encodings to the builder.

## Decision
- **Match-any types** → a `card_type_map(oracle_id, card_type)` join table (front-face types), queried with
  `oracle_id IN (SELECT … WHERE card_type IN (…))`. An Artifact Creature is in both buckets.
- **Color subset** ("colors ⊆ pool", §5) → `instr(colors,'X') = 0` for each off-color `X`. The `colors`
  column stores WUBRG-ordered letters ("" = colorless), so colorless passes by default; `ColorlessMode`
  adds exclude/only refinements.
- **Format-legality** → `legalities` is a compact JSON map (statuses `!= not_legal`, sorted keys) and is
  queried with `json_extract(legalities, '$.<format>') IN ('legal','restricted'[, 'banned'])`. Absent key =
  not legal. The preprocessor and reader agree on this encoding.
- **Banlist** → a runtime `NOT IN (oracle_ids…)` filter, **not** the `banned` column: the seed DB is opened
  read-only, so a user's local Custom banlist lives in app state and is passed per query.
- **Schema versioning** → carried on SQLite `PRAGMA user_version`, stamped by the preprocessor and read by
  `CardSchema.migrate`. A DB stamped newer than the app supports is a hard error (prompt app update); older
  is migrated up on the writable copy. This is the cross-tool contract between `tools/preprocess` and CardDB.
- **GRDB 6.x**, opened read-only for the seed; `DatabaseQueue` (single-file, simple) over `DatabasePool` for
  v1 (read-mostly, low concurrency).
- **Search** ignores `rng_eligible` and matches name/type-line/oracle-text with `LIKE … ESCAPE '\'` (user
  wildcards escaped).

## Consequences
- `CardSchema.createV1` duplicates the preprocessor's DDL; the two **must stay in sync** (noted in both
  files). A future shared schema module could remove the duplication.
- Per-face *bucketing* (e.g. a creature//land MDFC excluded from the land bucket) is satisfied because
  `card_type_map` and the card row use front-face types; deeper per-face selection is GameEngine's job
  (Phase 3) using the `card_face` rows.
