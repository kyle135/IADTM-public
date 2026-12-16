# ahb_to_apb

**Unit path:** `iadtm_ip/units/ahb/ahb_to_apb`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AHB-Lite slave to APB4 master bridge: one AHB transfer becomes one APB transfer, and the
bridge holds the AHB data phase until the APB slave answers. It takes an address phase
only when the bus's `HREADY` is high, so it can share a bus with other slaves behind
[`ahb_decoder`](../ahb_decoder/README.md); it returns an APB slave's `PSLVERR` as the
two-cycle AHB ERROR; and it drives APB4's `PSTRB` and `PPROT`.

It is the library form of the IADTM_1000 catalog's `ahb/ahb_to_apb` slot (`FAB-01`).
The older `ahb_to_apb_bridge` in `units/apb/hdl`, which the ML505, QMTECH EP4CGX150 and
RZRD EP4CE6 board tops use, has no `HREADY` input (it can take an address phase while
another slave stalls the bus), drops `PSLVERR` and speaks APB3; it is left unchanged for
those boards.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052)

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/ahb_to_apb.sv` | `ahb_to_apb` | Bridge state machine |

---

## Module: `ahb_to_apb`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | Address width, both sides |
| `D` | 32 | Data width, both sides: 8, 16, 32 or 64 |
| `B` | `D/8` | Byte lanes (derived; do not set) |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `i_clk`, `i_rst_n` | input | `HCLK` = `PCLK`; active-low synchronous reset |
| `i_hsel`, `i_haddr`, `i_htrans`, `i_hwrite`, `i_hsize`, `i_hprot`, `i_hwdata` | input | AHB-Lite slave inputs |
| `i_hready` | input | The bus's `HREADY` (from the decoder) |
| `o_hreadyout`, `o_hrdata`, `o_hresp` | output | AHB-Lite slave response |
| `o_psel`, `o_penable`, `o_paddr`, `o_pwrite`, `o_pwdata`, `o_pstrb`, `o_pprot` | output | APB4 master |
| `i_prdata`, `i_pready`, `i_pslverr` | input | APB4 slave response |

### Behavior

- **Taking a transfer.** An address phase is taken when `HSEL`, `HREADY` and `HTRANS`
  = NONSEQ or SEQ are all high, in a cycle where the bridge's own `HREADYOUT` is high
  (idle, completing a transfer, or in the second ERROR cycle). IDLE and BUSY transfers
  get a zero-wait OKAY.
- **Sequence.** The first data-phase cycle captures `HWDATA`; then the APB setup phase
  (`PSEL`, with `PADDR`, `PWRITE`, `PWDATA`, `PSTRB` and `PPROT`, all registered and
  held to the end of the transfer); then the access phase (`PENABLE`) until `PREADY`.
  The cycle after `PREADY` completes the AHB data phase with `HRDATA = PRDATA` and OKAY,
  or, if `PSLVERR` was high, starts the two-cycle ERROR (`HREADYOUT` low then high,
  `HRESP` high in both). A transfer holds `HREADY` low for at least three cycles.
- **PSTRB** marks the bytes `HSIZE` and the low bits of `HADDR` name, for a write; it
  is 0 for a read, as APB4 requires.
- **PPROT** = {instruction = !`HPROT[0]`, non-secure = 0, privileged = `HPROT[1]`}.
  `HPROT[3:2]` (bufferable, cacheable) have no APB meaning and are ignored.
- **HRDATA** holds the last APB read data until the next read completes.

---

## Verification

`hvl/ahb_to_apb_tb.sv`, run with `make verilator_all`: 337,691 checks over three data
widths, all passing (Verilator 5.052, 2026-12-13).

- **System:** the bridge is slave 0 (0x0000-0x0FFF) of an
  [`ahb_decoder`](../ahb_decoder/README.md), next to an AHB-Lite memory slave with 0-3
  random wait states (0x1000-0x1FFF); 0x2000 up is unmapped. So the bridge sees its
  address phases while the other slave stalls the bus.
- **Master:** pipelined random reads and writes of every size (address aligned to the
  size), IDLE and BUSY transfers, `i_hsel` low one time in twenty, and `HWDATA` in the
  data phase held while `HREADY` is low; then a read-back of every word of the bridge's
  window.
- **APB slave model:** a byte memory with 0-3 random wait states, answering `PSLVERR` (and
  not writing) at word offset 6 of every 64-byte block.
- **Checked every clock:** the APB protocol (`PENABLE` only with `PSEL`, setup then
  access, `PADDR`/`PWRITE`/`PWDATA`/`PSTRB`/`PPROT` stable through the transfer, `PSTRB`
  0 on reads); each APB transfer against the master's bridge transfers, one for one and
  in order (address, direction, data on the strobed lanes, `PSTRB`, `PPROT`); `HRESP`
  only in an ERROR; the two-cycle ERROR exactly when the APB slave raised `PSLVERR`;
  read data on the transfer's lanes against a reference memory per slave; IDLE and BUSY
  completing at once.

| Configuration | Widths | Transfers (on APB) |
|---------------|--------|--------------------|
| E0 | A = 16, D = 32 | 21,024 (7,328) |
| E1 | A = 16, D = 64 | 20,512 (6,795) |
| E2 | A = 16, D = 8 | 24,096 (10,482) |

Four single-change mutants of the bridge were each caught: taking an address phase
without `HREADY` (33,651 failures), `PSTRB` not zeroed on reads (15,045), `PPROT` bits
swapped (9,602), and a one-cycle ERROR (1,653).

---

## Known Issues / TODO

- One clock domain: `PCLK` = `HCLK`. There is no `PCLKEN` for a slower APB.
- No write posting: every write waits for the APB slave, so an AHB write takes at least
  four cycles.
- Not yet synthesized; no board uses it yet.

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-12-16 | `06b55526` | Kyle D. Gilsdorf | New unit: AHB-Lite to APB4 bridge with an `HREADY` input, the two-cycle ERROR for `PSLVERR`, `PSTRB` and `PPROT`; self-checking bench behind `ahb_decoder` with a stalling neighbour, at D = 8, 32 and 64. |
