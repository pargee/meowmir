# ADR 0007 — Preprocessor built as a dependency-free Swift CLI

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §3, §12, §15 (Phase 1)

## Context
Phase 1 needs a CLI that downloads Scryfall `oracle_cards`, parses it into the §4 schema, and emits a slim
`cards.sqlite` + `manifest.json`. The spec leaves the tool's language to the builder. The rest of the project
is Swift; the slim DB is read by GRDB in Phase 2.

## Decision
- **Swift Package executable** at `tools/preprocess` (keeps the project single-language; the schema stays
  consistent with the GRDB reader). Min toolchain: the repo's Swift 6.x.
- **Zero external SwiftPM dependencies** — write SQLite via the **system `SQLite3`** C module. This lets CI
  run the tool without resolving/fetching packages, and the output is plain SQLite that GRDB reads natively.
- **Layered for testability:**
  - `ScryfallCard` (Decodable) ⟶ pure `CardTransformer` ⟶ `[SlimCard]` / `[SlimFace]`. The transformer is
    **pure** (no I/O) so golden tests feed JSON fixtures and assert records — this is where §15's named-card
    examples are tested, independent of network and SQLite.
  - `Downloader` (network, isolated), `SQLiteWriter`, `ManifestWriter`, `main` driver.
- **Deterministic:** rows processed sorted by `oracle_id`, single transaction, no embedded timestamps in the
  DB. The build `date` lives only in the manifest (overridable via `--date`) so it never perturbs the DB
  checksum.
- **Defensive:** unknown `layout` values are logged and treated as normal single-faced castable cards (never
  crash); a tally of unknown layouts is reported.
- **Anomaly guard:** `--prev-manifest` compares card counts; a drop beyond a threshold (default 10%) is an
  ALERT and non-zero exit unless `--allow-shrink`.

## Consequences
- The tool ships no card data; `.gitignore` excludes its output. `swift test` covers every Phase-1 §15
  bullet via fixtures.
- If a future contributor prefers Python, the pure transformer's behavior is the spec-of-record (golden
  fixtures), so a reimplementation can be checked against the same expectations.
