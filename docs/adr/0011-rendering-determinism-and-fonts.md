# ADR 0011 — Rendering: deterministic golden tests, placeholder fonts

- **Status:** Accepted
- **Date:** 2026-06-04
- **Spec ref:** DESIGN.md §8, §14, §15 (Phase 4)

## Context
Phase 4 renders a token to a 384px 1-bit raster and wants **golden-image tests** to freeze the layout. Pure
CoreText pixel goldens are brittle across OS/font versions, and the production assets (the OFL "Mana" font
and a condensed print body font) are explicitly "TBD after MX06 test prints" (§8/§14).

## Decision
- **Separate layout geometry from rasterization.** Text measurement goes through a `TextMeasurer` protocol.
  Tests use a fixed-advance `MonospaceMeasurer` (`GridMetrics`), so **layout geometry is deterministic and
  machine-independent** — committed as a textual geometry golden. The CoreText/CoreGraphics `TokenRenderer`
  is smoke-tested (dimensions, mixed-pipeline structure, has-ink), not pixel-golden.
- **Pixel-exact PBM goldens only for font-independent algorithms:** Atkinson / Floyd–Steinberg dithering and
  the threshold path. These prove the mixed pipeline ("art dithered, text/line-art thresholded — text never
  dithered") deterministically.
- **Golden format = binary PBM (P4)** for images, plain text for geometry — tiny, diffable, dependency-free.
  Goldens are committed (not in `.gitignore`); the helper self-bootstraps (writes + fails on first run).
- **Placeholder fonts/glyphs for v1:** the print body uses a monospaced system font (Menlo) on a fixed grid
  matching `GridMetrics`; mana symbols render as placeholder disc pips with the shorthand label. Both are
  isolated behind `GridMetrics` / `ManaToken`, so swapping in the **OFL "Mana" font** and a real condensed
  print font later is a localized change with the layout already frozen.
- **One shared model:** the on-screen SwiftUI `CardView` and the print `TokenRenderer` both build from
  `TokenContent` (from a CardDB `Card`), so screen and paper never diverge (§8). DFC fold = `transform` only
  (both faces, back rotated 180°); modal_dfc/adventure/split print the single selected face.

## Consequences
- Geometry goldens are stable on a given toolchain; a deliberate layout change regenerates them (delete +
  re-run). Cross-toolchain metric drift is avoided because tests never use system-font metrics.
- The real fonts are a tracked follow-up; `GridMetrics` values will be retuned after MX06 test prints.
