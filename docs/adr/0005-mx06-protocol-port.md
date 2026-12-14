# ADR 0005 — MX06 printer protocol port + PrinterModel abstraction

- **Status:** Accepted
- **Date:** 2026-06-03
- **Spec ref:** DESIGN.md §7, §8, §15 (Phase 5)

## Context
The MX06 is a GB01/GT01-family BLE thermal "cat printer." Its protocol is undocumented but well
reverse-engineered by community projects. We must not reinvent the lattice/CRC8 sequences.

## Decision
- **Port from** `rbaron/catprinter` and `NaitLee/Cat-Printer` for exact start/end-lattice byte sequences and
  the CRC8 table. Packet form: `0x51 0x78 [cmd] 0x00 [len_lo][len_hi] [payload] [crc8(payload)] 0xFF`.
- **Transport:** CoreBluetooth, service "AE" family; write to `ae01` (write-without-response, MTU-sized
  chunks), notify on `ae02` (flow control + status). Match peripheral by name prefix (`MX06`/family),
  persist the peripheral UUID.
- **Rendering quirks:** 384 px wide = 48 bytes/row, bit 1 = black, **bit-reverse every byte**, honor
  `ae02` pause/resume flow control.
- **PrinterModel abstraction now:** width is a parameter (MX06 is the only tested v1 profile) so 576px/80mm
  models drop in later. A **BLE mock** runs the entire print flow in tests without hardware.

## Consequences
- Phase 5 work. Renderer (Phase 4) is **width-parameterized** (never hardcode 384) to honor this.
- Commander emits **golden byte streams** verified against reference vectors.
