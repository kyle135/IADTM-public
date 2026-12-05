# watchdog

**Unit path:** `iadtm_ip/units/system/watchdog`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

System watchdog for the IADTM_1000 roadmap (`REL-02`). It runs on the always-on reference
clock, so it keeps counting when the system clock, the bus or the CPU hangs. Escalation
has two stages:

1. **Bark.** Not serviced within `TIMEOUT` ticks: an interrupt (`o_irq`), giving software a
   chance to log state or recover.
2. **Bite.** Still not serviced within `BITE` further ticks: a reset request (`o_rst_req`,
   `RST_PULSE` cycles). Connect it to [`clock_reset_controller`](../clock_reset_controller/README.md)'s
   `i_wdt_rst_req`, which resets the system and records cause `WDT`.

Servicing takes two keyed writes. A wrong key, or (in window mode) a service that comes
too early, bites at once, so runaway code that writes the register at random can't keep
the system alive. A lock bit freezes the configuration until reset. Sticky status bits
record why the watchdog bit, and a saturating counter records how often.

| Field | Value |
|-------|-------|
| Roadmap IDs | REL-02 |
| Priority / inclusion | P1 |
| Issue / owner | TBD / TBD |
| Implementation source | New RTL; reuses `two_stage_synchronizer` |
| Maturity | **Simulation Verified** (Verilator 5.052, 2026-12-05). Synthesizes with Vivado 2024.2 (xc7a35t, `CW` = 32: 170 LUTs, 152 registers). Not run on hardware |

## Module: `watchdog`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CW` | 32 | Counter and timeout width, 8..32 |
| `PS` | 0 | Prescaler: one tick every 2**`PS` reference cycles |
| `RST_PULSE` | 4 | Length of `o_rst_req`, reference cycles, at least 2 |
| `EN_AT_RESET` | 0 | 1: running out of reset, so boot code must service it |
| `TIMEOUT_DEFAULT` | 2**20 | Bark timeout after reset, ticks |
| `BITE_DEFAULT` | 2**16 | Bite timeout after reset, ticks |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `i_clk` | input | Always-on reference clock |
| `i_rst_n` | input | Reset, active low, synchronous. Drive it from the power-on reset (a `reset_synchronizer` on `i_por_n`), not from a system reset domain, so status and configuration survive the reset the watchdog requests |
| `i_dbg_halt` | input | CPU halted by the debugger; asynchronous, synchronised inside. Freezes the count when `CTRL.FREEZE` is set |
| `i_psel`, `i_penable`, `i_pwrite`, `i_paddr[7:0]`, `i_pwdata[31:0]` | input | APB slave on `i_clk` |
| `o_pready`, `o_prdata[31:0]`, `o_pslverr` | output | APB response, no wait states |
| `o_irq` | output | Bark interrupt, level, while `STATUS.BARK` and `CTRL.IRQ_EN` are set |
| `o_rst_req` | output | Reset request, `RST_PULSE` cycles per bite |

### Register map

Byte addresses, 32-bit registers. An unmapped address, a write to a read-only register,
or a configuration write while locked completes with `PSLVERR` and changes nothing.

| Offset | Name | Access | Fields |
|--------|------|--------|--------|
| 0x00 | `ID` | RO | [31:16] `0x5744`, [15:8] `PS`, [7:0] `CW` |
| 0x04 | `CTRL` | RW (locked) | [0] `EN`, [1] `WIN` window mode, [2] `FREEZE` while `i_dbg_halt`, [3] `IRQ_EN`, [31] `LOCK` |
| 0x08 | `TIMEOUT` | RW (locked) | Bark timeout, ticks (0 acts as 1) |
| 0x0C | `BITE` | RW (locked) | Bite timeout after the bark, ticks (0 acts as 1) |
| 0x10 | `WINDOW` | RW (locked) | In window mode, a service before this many ticks of the first stage bites |
| 0x14 | `SERVICE` | WO | Write `0xA5`, then `0x5A` |
| 0x18 | `COUNT` | RO | Ticks in the current stage |
| 0x1C | `STATUS` | W1C | [0] `BARK` pending, [1] bit on timeout, [2] bit on a wrong key, [3] bit on an early service, [4] stage (RO: 1 after the bark), [15:8] bites (RO, saturates at 255; write 1 to bit 16 to clear) |

### Behavior

- **Counting.** While `EN` is set, the count advances once per tick. It stops while
  `o_rst_req` is high, and while `i_dbg_halt` is high if `FREEZE` is set. Clearing `EN`
  (only possible while unlocked) stops the watchdog and clears the count, the stage and
  the armed key.
- **Service.** `0xA5` arms the watchdog; `0x5A` while armed services it. Servicing clears
  the count, returns to the first stage and clears `BARK` and the interrupt. Any other
  value, `0x5A` before `0xA5`, or `0xA5` twice bites at once. Writes to `SERVICE` while
  disabled, or during a reset request, are ignored.
- **Window.** With `WIN` set, a correct service in the first stage before `WINDOW` ticks
  bites, with cause *early*. The window does not apply after the bark: a late service is
  always accepted.
- **Bite.** It sets the cause bit, counts the bite, clears `BARK`, raises `o_rst_req` for
  `RST_PULSE` cycles and then starts a fresh first stage. If `EN` is still set (always so
  when locked), the restarted software must service the watchdog within `TIMEOUT`.
- **Lock.** Writing `CTRL` with `LOCK` set makes `CTRL`, `TIMEOUT`, `BITE` and `WINDOW`
  read-only until `i_rst_n`. In particular, the watchdog can then no longer be disabled.

## Verification

Run `make verilator_all`. `hvl/watchdog_tb.sv` is a directed, self-checking bench with
injected failures: 33 checks, `ALL 33 CHECKS PASSED` under Verilator 5.052 (2026-12-05).

| Part | Checks |
|------|--------|
| A: watchdog alone (`CW` 16, `TIMEOUT` 100, `BITE` 50) | Defaults; disabled does nothing; bark exactly 100 cycles after a service; bite `BITE` later; one 4-cycle reset request; status and bite count; servicing every ~70 cycles keeps it quiet; service during bark clears the interrupt and prevents the bite; wrong first key, second key alone and first key twice each bite (cause *wrong key*); early service in window mode bites (cause *early*), a later one is accepted; frozen while halted, then counts again; W1C and bite-count clear; lock refuses configuration writes and disabling; `PSLVERR` on unmapped and read-only addresses |
| B: `PS` = 2 | Bark after 20 ticks = about 80 reference cycles |
| C: with `clock_reset_controller` | A hung system (never serviced after power-on) is reset; the controller records cause `WDT`; the watchdog's status survives because its reset comes from power-on only; once software services it, no further reset |

**Mutation checks (2026-12-05).** Each makes the bench fail: no bite on timeout (parts A
and C), the lock ignored, wrong keys ignored.

**Synthesis.** `make xilinx_synth` (Vivado 2024.2, xc7a35tcpg236-1, out of context,
`CW` = 32, `PS` = 0): 170 LUTs, 152 registers, no errors or critical warnings. The
warnings are that `o_pready` is a constant 1 and that the unused prescaler was removed.

## Integration notes

- Give the watchdog the same always-on reference clock and power-on reset as
  `clock_reset_controller`. Connect `o_rst_req` to its `i_wdt_rst_req` and `o_irq` to the
  interrupt controller. The controller acts on the request's rising edge and needs it
  high for at least two reference cycles, which `RST_PULSE` ≥ 2 provides.
- Both register blocks are on the reference clock. The CPU reaches them through a
  clock-crossing bridge.
- A per-core watchdog for the four-core cluster can be built from several instances, with
  barks routed to the interrupt controller and bites to the controller (or through
  `system/fault_manager` once it exists).

## Revision History

| Date | Change |
|------|--------|
| 2026-12-05 | New unit: RTL, directed bench with injected failures (33 checks), Vivado synthesis |
