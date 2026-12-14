# ADR 0003 — Local slim DB + GitHub-Releases OTA updates

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §2, §3

## Context
The app needs offline, provably-uniform picks and must respect Scryfall etiquette (bulk, not per-roll API
hits). Bundling the 100MB+ raw JSON or all-prints data is out of the question.

## Decision
- A **command-line preprocessor** turns Scryfall `oracle_cards` into a slim **SQLite** file (~25–35 MB,
  ~12 text fields/card, no images) plus a `manifest.json` (version, date, checksum, count).
- The app **ships a seed DB in-bundle**; on first launch it copies the seed to Application Support and runs
  from there. Updates **atomically replace** that copy after **checksum verification**; a failed/corrupt
  download keeps the old DB. The read-only bundled seed is a permanent fallback.
- **Hosting:** a scheduled **GitHub Actions** job rebuilds on Scryfall set launches and publishes
  `cards-vN.sqlite.gz` + `manifest.json` as **Release assets**. Zero external infra for v1; AWS only if it
  outgrows this.
- The DB and bulk JSON are **never committed** (`.gitignore`).

## Consequences
- Phase 1 = the preprocessor + manifest. Phase 2 = the GRDB reader, update checker, atomic swap, and schema
  migration. The slim schema is the contract between them (DESIGN.md §4).
- The preprocessor is dependency-free (system SQLite3) so CI can run it without resolving SwiftPM packages.
