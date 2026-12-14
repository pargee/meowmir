# ADR 0016 — Rename to "Meowmir" and drop the bespoke theme

- **Status:** Accepted
- **Date:** 2026-08-12
- **Supersedes:** [ADR 0015](0015-rename-darkest-ritual.md) (which superseded [ADR 0006](0006-name-vigorish.md))
- **Spec ref:** DESIGN.md (header), §8, §9, §14

## Context
The project is being published on GitHub for other people to self-deploy. Two things got in the way.

1. **The name described a mood, not the product.** "Darkest Ritual" is a fantasy brand. The thing is a Momir
   generator that prints to Bluetooth thermal "cat printers." Someone searching for that will never find
   "Darkest Ritual," and the name set an expectation the app doesn't need to meet.
2. **The UI had drifted off spec — again.** ADR 0015 replaced the beer/tavern metaphor with a dark-fantasy
   conjuration one, and that theme then grew: a 434-line `Theme.swift`, an animated background (twinkling
   stars, a flickering brazier, rising embers, film grain), a mana dial made of hand-wobbled fire rings and
   counter-rotating runic glyph bands, three "engraved plate" `ButtonStyle`s, a molten summoning-energy
   reveal animation with a rotating sigil, a CC BY-ND display font, and a private vocabulary
   (Conjure / Codex / Ledger / Wild Summon / Bound Rite / rites / brews).

   This was **always** off-spec. DESIGN.md §8 "Visual design (v1 — clean dark, no flavor)" specifies a
   neutral palette and says thematic theming is **deferred** (§9). The theme was never a decision; it was
   accretion. This ADR is a revert, not a redesign.

Note the pattern across 0006 → 0015 → 0016: each name pulled the UI toward its own metaphor (slot machine,
then summoning chamber). A descriptive name is partly a defense against that.

## Decision
- **Name = Meowmir** (meow + Momir). Descriptive of both halves, keeps "momir" as a search term, and is
  self-evidently not self-serious — which suits a project about printing Magic cards on a cat printer.
- Bundle ID `com.pargee.meowmir`; SwiftPM package `Meowmir`; app module `MeowmirApp`; repo `meowmir`.
- **No bespoke theming.** `Theme.swift` holds exactly two tokens — one accent (DESIGN.md §8's `#6E7BF2`)
  and the reveal scrim. Everything else uses semantic styles (`.primary`, `.secondary`, `.quaternary`,
  `.background`, `.separator`), system text styles, and stock SwiftUI controls.
- **Light and dark**, following the system. `.preferredColorScheme(.dark)` is gone. The one exception is
  the full-screen card reveal, which keeps a dark scrim in both appearances — a revealed card is
  photographic content and wants a dark surround, like a photo viewer.
- **Plain vocabulary.** Generate / Search / History; Classic / Custom (matching `GameConfig.mode`, so the
  code and the UI finally use the same words); presets, not rites.
- Animation is kept only where it carries meaning: the two-sided DFC flip, and tap feedback. The reveal is
  a card back, a caption, and a progress indicator while printing.

## Consequences
- **Reveal is now genuinely manual.** The screen-only path used to auto-reveal after 2.1s, a timer that
  existed only to match the conjuring animation's length. Removing it restores what `CardStageModel` and
  DESIGN.md §8 always documented: reveal is a deliberate tap. An auto-print still reveals on completion, so
  the slip and the screen land together.
- **One attribution obligation retired.** The Yataghan wordmark font was CC BY-ND, which required a credit
  line wherever the face appeared. It's gone, so that line is gone.
- Net −768 lines across the UI layer, and `Rendering/CardView.swift` (dead, unreferenced) deleted with it.
- Persisted keys moved with the bundle ID (`meowmir.presets`); still no installed base, so still nothing to
  migrate.
- A shared Xcode scheme is now committed via `project.yml`, so contributors can build from the CLI without
  opening Xcode first.
- **Fan-content posture is unchanged and still required.** "Momir" remains WotC IP: the Fan Content Policy
  disclaimer and Scryfall attribution stay in the README and the in-app credits, and no WotC artwork,
  logos, or card frames ship in the app's own chrome. Unlike ADR 0015's name, "Meowmir" is not evocative of
  a printed Magic card — but the Momir reference alone is enough to keep the posture.
- ADRs 0006 and 0015 stay as written. They're the record of how the naming got here, including the two
  metaphor drifts, and that record is the argument for this decision.
