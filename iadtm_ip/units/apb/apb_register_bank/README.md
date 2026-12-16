# apb_register_bank

**Unit path:** `iadtm_ip/units/apb/apb_register_bank`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Generic APB4 register bank for peripherals and accelerators: an identification word, a
capabilities word, an interrupt block (status, enable, raw) and `NREG` general 32-bit
registers, with byte strobes, zero wait states and `PSLVERR` for an unmapped address.
Each bit of a general register is either software-owned (a register the hardware reads)
or hardware-owned (a status bit software reads), chosen by the `WMASK` parameter.

It is the library form of the IADTM_1000 catalog's `apb/apb_register_bank` slot
(`FAB-02`).

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052)

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/apb_register_bank.sv` | `apb_register_bank` | Map decode, registers, interrupt block |

---

## Module: `apb_register_bank`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 12 | `PADDR` width in bits (8 or more) |
| `NREG` | 4 | General registers, 1 or more |
| `NIRQ` | 1 | Interrupt events, 1-32 |
| `ID` | 0 | Read at 0x00 |
| `CAP` | 0 | Read at 0x04 |
| `RESET` | 0 | `REG[i]` reset value: `RESET[i*32 +: 32]` |
| `WMASK` | all ones | `REG[i]` software-owned bits |

### Register map

Byte offsets; `PADDR[1:0]` is ignored.

| Offset | Name | Access | Description |
|--------|------|--------|-------------|
| 0x00 | `ID` | RO | `ID` parameter |
| 0x04 | `CAP` | RO | `CAP` parameter |
| 0x08 | `IRQ_STATUS` | W1C | Latched events: `i_irq_event[k]` sets bit k; writing 1 clears it |
| 0x0C | `IRQ_ENABLE` | RW | Events that drive `o_irq` |
| 0x10 | `IRQ_RAW` | RO | `i_irq_event` as it is now |
| 0x14-0x1C | reserved | - | Read 0, writes ignored, no error |
| 0x20 + 4i | `REG[i]` | per bit | i < `NREG` |

Any other address is unmapped: `PSLVERR` in the access phase, a read returns 0 and a
write changes nothing.

### Behaviour

- **`REG[i]` bit b, software-owned** (`WMASK[i][b]` = 1): resets to `RESET[i][b]`, a
  write with that byte's `PSTRB` bit set loads it, and `o_reg` shows it.
- **Hardware-owned** (`WMASK[i][b]` = 0): reads `i_hw[i][b]`; writes do not touch it, and
  `o_reg` is 0 there.
- **`o_wr[i]`** pulses for one clock after an access phase writes `REG[i]`, whatever its
  strobes, so a register can act as a command.
- **Interrupts:** `i_irq_event` is a level (a status bit is set every clock its event is
  high); a set in the same clock as a clear wins. `o_irq = |(IRQ_STATUS & IRQ_ENABLE)`,
  registered.
- `PREADY` is always 1.

---

## Verification

`hvl/apb_register_bank_tb.sv`, run with `make verilator_all`: 1,764,986 checks over three
configurations, 20,000 accesses each, all passing (Verilator 5.052, 2026-12-16).

Each environment runs one configuration against a cycle-accurate reference model written
from the map above. An APB master issues random reads and writes (random strobes, random
address low bits, random idle gaps) to the header registers, the reserved words, every
`REG[i]`, the first words past the register block and fully random addresses; `i_hw` and
`i_irq_event` take random values every clock (events are rare, so `IRQ_STATUS` is seen
both set and cleared). Checked every clock: `o_reg`, `o_wr` and `o_irq`; in every access
phase `PREADY`, `PSLVERR` and, for a read, `PRDATA`.

| Configuration | Parameters |
|---------------|------------|
| E0 | `A` = 12, `NREG` = 4, `NIRQ` = 8, mixed write masks and reset values |
| E1 | `A` = 8, `NREG` = 1, `NIRQ` = 1, every bit software-owned |
| E2 | `A` = 12, `NREG` = 16, `NIRQ` = 32, every other register read-only |

---

## Known Issues / TODO

- Not yet synthesized, and not yet used by a peripheral.
- No mutation run yet: the bench has not been shown to catch a planted RTL fault.

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-12-16 | `06b55526` | Kyle D. Gilsdorf | New unit (written 2026-12-13): APB4 register bank with ID, CAP, an interrupt block and `NREG` general registers with per-bit software/hardware ownership; self-checking bench over three configurations. |
