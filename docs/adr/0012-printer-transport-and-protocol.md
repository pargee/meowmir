# ADR 0012 — Printer: transport abstraction, protocol ports, flow control

- **Status:** Accepted
- **Date:** 2026-06-04
- **Spec ref:** DESIGN.md §7, §15 (Phase 5), ADR-0005

## Context
Phase 5 implements the MX06 BLE protocol and print flow, which must be fully testable without hardware
(§15: "BLE mock lets the entire print flow run in tests").

## Decision
- **Pure `Commander` + `PrintSequence`** build the byte stream (framing, CRC8, lattice magics, bit-reversal,
  48-byte rows). These are deterministic and **golden byte-stream tested**; the full init→rows→finalize
  sequence is frozen as a committed hex golden ("recorded reference stream").
- **CRC8 = poly 0x07, init 0x00, no reflection**, validated against the spec's own flow-control packets
  (`crc8([0x10]) == 0x70` from the pause packet; `crc8([0x00]) == 0x00`). This anchors the otherwise
  reverse-engineered protocol to a known-good vector.
- **`PrinterTransport` protocol** abstracts the BLE link. `CoreBluetoothTransport` is the device-only
  implementation (scan by name prefix → connect → discover ae01/ae02 → subscribe); `MockTransport` (in tests)
  captures the concatenated write stream and simulates connect failure + mid-job drops. The whole flow is
  asserted over the mock.
- **`PrinterService` actor** orchestrates: pre-print connectivity check with one auto-reconnect, MTU-chunked
  writes, **flow-control-gated rows** (a `FlowGate` actor toggled by ae02 pause/resume), partial-print
  detection (`.partialPrint(rowsSent:)` → caller offers reprint), and device-status surfacing
  (out-of-paper / low-battery / overheated).
- **Width-parameterized** via the Rendering `PrinterModel` (MX06 = 384px/48-byte rows); other widths drop in.

## Consequences
- Payload magic numbers (lattice sequences, DPI/speed/energy/apply/update payloads, device-state flag bits)
  are best-effort ports from `rbaron/catprinter` / `NaitLee/Cat-Printer` and **must be validated against real
  MX06 hardware**; the golden stream catches accidental regressions in the meantime. The framing, CRC, and
  bit-reversal are verified.
- Mid-job drops surface `.partialPrint` rather than attempting to resume a half-finished lattice (reprint is
  safer than guessing printer state). Pre-print auto-reconnect + manual `reconnect()` cover the §7 recovery.
- App-side concerns (keep-awake `isIdleTimerDisabled`, clean cancel on backgrounding) live in the SwiftUI
  layer (Phase 6); the service's `actor` cancellation + `disconnect()` support them.
