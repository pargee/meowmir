# ADR 0002 — "Cast" vs "create" house rule for non-creature types

- **Status:** Accepted (experimental — tune with playtesting)
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §5, §13

## Context
Classic Momir is creatures-only because "create a token copy" only works cleanly for permanents. Darkest Ritual
allows any non-land type, so we need a defined behavior for instants/sorceries, which can't be battlefield
tokens.

## Decision
- **Permanents** (creature, artifact, enchantment, planeswalker, battle) → **create a token copy** (classic).
- **Nonpermanents** (instant, sorcery) → **cast a copy once** (resolve now).
- Stated on the in-app rules-reference screen, flagged **experimental**.
- **Raw pool, no nannying:** no power-level or token-safety auto-bans. Accepted that some pulls partly break
  (Auras with no target, cast-triggers/storm that don't fire on token creation, X→0 duds). The table
  adjudicates; the app does not pre-filter. A Custom banlist exists but ships empty/off.

## Consequences
- Phase 3 annotates each result `createToken` vs `castCopy` (drives rules text). Purely structural exclusions
  remain in the pool logic (non-castable layouts, pure-X, lands from nonland buckets).
