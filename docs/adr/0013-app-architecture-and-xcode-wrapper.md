# ADR 0013 — App architecture: testable model + thin Xcode wrapper

- **Status:** Accepted
- **Date:** 2026-06-04
- **Spec ref:** DESIGN.md §16, §15 (Phase 6)

## Context
Phase 6 is the SwiftUI app. SwiftPM can build a library of views + logic for macOS/iOS but cannot produce an
iOS `.app` bundle (Info.plist, entitlements, `@main` lifecycle) — that needs an Xcode project. We still want
the Phase-6 logic under `swift test`.

## Decision
- **`DarkestRitualApp` library target** holds everything testable: the `@Observable @MainActor` **`AppModel`**
  (single source of truth — GameConfig, Selection, Session, PrinterState, DataState), the **`CardStageModel`**
  state machine (rolling → faceDown → revealed), and the SwiftUI views (`RootView`, `PlayView`,
  `CardStageView`, `HistoryView`, `SettingsView`, `SearchView`, `RulesReferenceView` + components). Views are
  thin; all game rules stay in GameEngine (Phase-3 tests remain authoritative).
- **Model logic is unit-tested** on macOS: eligible-count/Get-Card gating, Land-chip availability, generate →
  stage, reveal-is-manual, no-repeat/New-game, and background-print-per-intent (over the BLE mock). SwiftUI
  view rendering is not headlessly testable and is exercised in Xcode previews / on device.
- **Thin Xcode wrapper** (created in Xcode, documented in `docs/app-packaging.md`): an `@main App` that builds
  the dependencies, constructs `AppModel`, shows `RootView`, sets `NSBluetoothAlwaysUsageDescription`, and
  toggles `isIdleTimerDisabled` (keep-awake while the play screen is active, §7).
- **Cross-platform compile:** the full-screen card moment uses `fullScreenCover` on iOS and a sheet on macOS
  (`fullScreenCoverCompat`) so the package builds/tests on the macOS host.
- **Art is stubbed** via an `ArtProvider` protocol (`NullArtProvider` → text-only print + placeholder reveal,
  the documented offline fallback, §3). The Scryfall fetch-and-cache implementation is a Phase-6/7 follow-up.

## Consequences
- Print/screen-only intent, status chip, auto-print-instants toggle, reveal-ungated-on-print (ADR-0008), and
  partial-print messaging all live in `AppModel`, tested without UI.
- The Xcode project references this SwiftPM package; the in-bundle seed DB + first-launch copy to Application
  Support (ADR-0003) are wired in the wrapper's launch path. Search & Print, Printers & Paper affiliate,
  credits/disclosure, and provably-fair seed are Phase-7 polish.
