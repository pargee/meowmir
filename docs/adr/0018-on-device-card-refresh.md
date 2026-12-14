# ADR 0018 — Refresh card data on device, on request

- **Status:** Accepted
- **Date:** 2026-08-12
- **Amends:** [ADR 0003](0003-local-slim-db-and-github-releases-updates.md), [ADR 0007](0007-preprocessor-swift-cli.md)
- **Spec ref:** DESIGN.md §3, §9

## Context
Card data went stale silently. `cards.sqlite` is a gitignored build artifact, so nothing prompts a rebuild;
the bundled snapshot sat at 2026-06-04 while sets kept shipping, and the only fix was for someone to run the
CLI and reinstall the app. [ADR 0017](0017-scryfall-jsonl-and-filler-policy.md) fixed the fetch but not the
staleness.

ADR 0003 anticipated this and specified OTA updates from GitHub Releases: `UpdateChecker` was written and
tested against a mock transport. But the publishing half was never built, so it has never had a real
transport and has never been called. It also assumes a release exists, which does nothing for someone
mid-game whose data is three months old.

The failure case that decides it: you're at a table with friends, a set dropped last week, and you'd like the
new cards *now*. Waiting on a release pipeline — or a reinstall — is the wrong answer.

## Decision
- **Check on launch, download only when asked.** Two operations, deliberately separate:
  - The check fetches Scryfall's bulk-data index (a couple of KB) and compares `updated_at` against the local
    manifest's `source_updated_at`. It sets a flag and nothing more.
  - The rebuild runs only from **Settings → Data → Fetch latest cards**.
- **Signal the check with a badge**, not an interruption: an `!` on the Settings tab. Nothing modal, nothing
  auto-downloading on a cellular connection.
- **Timestamps, not card counts.** A count can be unchanged while cards are added and removed in the same
  update, or while errata rewrites oracle text, so it answers the wrong question. `updated_at` answers "has
  the source moved since we built?", which is the one being asked.
- **The app runs the same pipeline as the CLI.** `PreprocessCore` moves into the root package as a library;
  `tools/preprocess` becomes an executable target of that package rather than its own. Two copies of the
  transform would drift, and the CLI can't be a package that depends back on this one — a path dependency is
  identified by its *directory* name, which breaks when the repo folder is renamed.
- **Stream the export.** It inflates to ~193 MB. `Gzip.decompress(_:onChunk:)` yields a megabyte at a time and
  `Pipeline.forEachCard` reassembles JSONL lines across chunk seams, so only the slim results are retained.
- **Never leave the app without a database.** The rebuild writes to a scratch directory, opens the result to
  prove it's valid, and only then replaces the live file. The CLI's shrink guard still applies, so a rebuild
  that loses more than 10% of the collection is refused. Any failure keeps the existing database.

## Consequences
- Peak memory for a rebuild is ~330 MB, measured. It was 523 MB until a slice-retention bug was found: a
  `Data` slice keeps its *entire* backing buffer alive, so re-slicing the consumed prefix off the pending
  line buffer grew the retained allocation to the size of the whole export. Copying the remainder into fresh
  storage each chunk fixed it. Still worth reducing — the accumulator holds all 36k transformed rows before
  writing so it can dedupe and sort deterministically, and pushing that into SQLite would cut it further.
- Streaming produces byte-identical output to the batch path (same SHA-256), so the golden tests still hold.
- Reopening the database after the swap made `AppModel.db`/`engine` mutable, and a refresh now implies a new
  game: history and the no-repeat set point at rows that may no longer exist.
- **`UpdateChecker` is now unused.** It's kept, with its tests, because a hosted prebuilt DB is still the
  better answer for slow connections and older devices — this decision doesn't retire it, it routes around
  the fact that nothing publishes one yet.
- The CLI stays the way to build the *bundled* seed; this only refreshes an installed app's copy.
- Not yet verified on real hardware: the simulator has no jetsam limit and desktop-class CPU and network, so
  the ~5 s rebuild there says nothing about an older phone. Time and memory on device are unknown.
