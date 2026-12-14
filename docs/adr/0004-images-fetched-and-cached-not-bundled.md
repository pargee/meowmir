# ADR 0004 — Images fetched-and-cached, never bundled or mirrored

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §3, §10

## Context
The app shows full card images on reveal and prints a dithered `art_crop`. Bundling ~30k images would bloat
the download to GBs; re-hosting WotC art on our own CDN increases IP exposure and adds infra.

## Decision
- **Fetch each card's art from Scryfall's CDN the first time it's needed, then cache to disk** keyed by
  `oracle_id` (one fetch per card, never re-hotlink per render). Send a descriptive `User-Agent`.
- **Deterministic art:** `oracle_cards` gives one representative printing per `oracle_id`; store that
  printing's `scryfall_id` + `art_crop_uri` / `image_uri` so the same card always shows the same art until a
  DB refresh. DFC faces carry their own image URIs.
- **Never mirror images** on our own infra. **Offline cache-miss** → print falls back to text-only and reveal
  shows a placeholder; the action never fails.

## Consequences
- Phase 1 stores `scryfall_id`, `art_crop_uri`, `image_uri` (per face for DFC) — URIs only, no image bytes.
- Random/alternate art per pull is **deferred** (needs all-prints bulk).
