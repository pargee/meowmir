# ADR 0006 — App name "Vigorish"

- **Status:** Superseded by [ADR 0015](0015-rename-darkest-ritual.md) (2026-07-30)
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md (header), §13, §14

## Context
Need an App-Store- and trademark-clear name. "Topdeck" was taken. "Momir" is WotC IP and cannot be in the
title.

## Decision
- **Name = Vigorish** (App-Store + trademark checked clear as of Aug 2025). Store title "Vigorish"; "plays
  the Momir Basic format" lives in the **description**, not the title.
- Bundle ID placeholder `com.<you>.vigorish`. Do a final USPTO TESS + App Store glance before public launch.
- "Vigorish" is a gambling term and the app has a slot-reel roll animation → expect Apple's
  **simulated-gambling** age-rating question. Keep the roll clearly non-wagering (no currency, no stakes).

## Consequences
- Reel animation must stay "honest juice" (no fake near-misses, no paid pulls).
- TestFlight / personal distribution is the accepted fallback if the public Store objects to the
  proxy-printer posture (§13).
