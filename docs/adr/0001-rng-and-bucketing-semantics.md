# ADR 0001 — RNG fairness & per-face bucketing semantics

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §3, §5, §15 (Phase 1, Phase 3)

## Context
Momir picks a "random card at mana value X." Players need to trust the draw is uniform, and Magic's
multi-face cards (MDFC, transform, split, adventure) make "the card's mana value" ambiguous.

## Decision
- **Oracle-deduped pool:** one row per `oracle_id` (Scryfall `oracle_cards`). Every distinct card has equal
  probability regardless of how many times it was printed — picking is uniform over the bucket.
- **Per-face, layout-aware bucketing:**
  - `modal_dfc`, `adventure`, `split` → each chooseable face/mode is indexed independently by its own
    (type, face mana value). A creature // land MDFC is in the creature bucket at the front-face cost and is
    **not** in the land bucket.
  - `transform`, `flip`, transforming `saga` → always cast the front; bucket by **front face only**.
- **Card-level `mana_value` = front face** (MDFC billed at the front face). `card_faces` rows carry each
  face's own fields so the engine can index per face.
- **X-spell rule:** strip `{X}` from `mana_cost`. Pure `{X}`/`{X}{X}` (Endless One, Walking Ballista) →
  `rng_eligible = false` (degenerate as an X=0 token). `{X}{G}`, Fireball `{X}{R}` → kept, bucketed by the
  non-X mana value (Fireball = 1), token resolves with X = 0.
- **No-cost rule (structural):** a **non-land card with no mana cost** is not castable — it's created/summoned
  (meld results like Hanweir / Titania / Mishra, suspend- or cascade-only cards). Set `rng_eligible = false`
  so it never pollutes the (especially MV-0) pool, but keep it present (searchable/printable). Genuine `{0}`
  cards (Ornithopter, Rograkh) have an explicit cost and stay eligible; lands keep their land-bucket
  eligibility.
- **Provably-fair (optional, later):** RNG may be seeded from `hash(serverSeed + clientSeed + nonce)` and
  revealed afterward.

## Consequences
- Phase 1 stores `mana_value` (front face), `card_types` (a match-any **set**), and per-face `CardFace` rows.
  Phase 3 builds buckets keyed by `(mana_value, type)` over `(oracle_id, face_index)`.
- The preprocessor decides `rng_eligible`; the engine never re-derives the X rule.
- Pure-X cards stay **present** in the DB (searchable/printable) but never rolled.
