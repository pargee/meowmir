# ADR 0008 — iOS 17 minimum; reveal is ungated on print

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §1, §2, §8, §11, §16

## Context
Two places in the spec carry small internal tensions that need a single resolved position before the relevant
phases.

## Decision
1. **Minimum iOS = 17.** §2 says "iOS 16+", but §16 specifies the `@Observable` macro (iOS 17+) for
   `AppModel`, and the kickoff brief states iOS 17+. We target **iOS 17** so `@Observable` is available
   without back-porting. Revisit only if a hard reason to support iOS 16 appears.
2. **Reveal is NOT gated on print completion.** §11's older "Resolved" bullet says "reveal locked until the
   printer confirms done," but the more detailed §1/§8/§16 resolution states the reveal tap is available
   immediately and printing proceeds in the background (explicitly "to avoid the added complexity of waiting
   on print-done callbacks"). The **ungated** behavior wins; the §11 bullet is treated as stale.

## Consequences
- Affects Phase 6 (the CardStage state machine never blocks `faceDown → revealed` on the printer). No Phase 1
  impact; recorded now so the decision isn't re-litigated later.
