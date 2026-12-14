# ADR 0015 — Rename to "Darkest Ritual"

- **Status:** Accepted
- **Date:** 2026-07-30
- **Supersedes:** [ADR 0006](0006-name-vigorish.md)
- **Spec ref:** DESIGN.md (header), §8, §13, §14

## Context
"Vigorish" was chosen for App-Store clearance, not for fit. Two problems emerged in use:

1. **It described the wrong thing.** Vigorish is a gambling term, which pushed the whole product toward a
   slot-machine metaphor — the reel roll, the "juice" framing — and invited Apple's simulated-gambling
   age-rating question (ADR 0006, *Consequences*). The app is not a wagering product and gained nothing
   from looking like one.
2. **The UI had drifted to a second, unrelated metaphor.** The visual theme had become a beer/tavern
   one ("Tapped.", "Vig's Draught", amber-on-graphite, a pour animation), so the name, the theme, and the
   actual interaction — paying a mana cost to summon a creature — were three different ideas.

## Decision
- **Name = Darkest Ritual.** Store title "Darkest Ritual"; "plays the Momir Basic format" stays in the
  **description**, not the title (unchanged from ADR 0006 — "Momir" is still WotC IP).
- Clearance re-checked: no App Store collision, no obvious trademark conflict, and it is **not** the name of
  a Magic card printed by WotC ("Dark Ritual" is; "Darkest Ritual" is not).
- Bundle ID `com.pargee.darkestritual`; SwiftPM package `DarkestRitual`, app module `DarkestRitualApp`;
  repo and folder `darkest-ritual`.
- The UI is themed to match: a dark-fantasy conjuration aesthetic drawn from the *Dark Ritual* card's
  palette, replacing the beer/tavern metaphor wholesale. Design tokens live in `Theme.swift`.

## Consequences
- The simulated-gambling rating risk from ADR 0006 is **retired** — no gambling term, no reel metaphor.
- Name, theme, and the core interaction (pay a cost → something answers) now describe the same thing.
- Persisted keys moved with the bundle ID (`darkestritual.presets`); no installed base existed, so nothing
  needed migrating.
- **Fan-content posture is unchanged and still required**: the name evokes a WotC card, so the Fan Content
  Policy disclaimer and Scryfall attribution stay in the README and app credits, and no WotC artwork,
  logos, or card frames ship in the app's own chrome.
