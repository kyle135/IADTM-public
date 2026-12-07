# apb_seven_segment

**Unit path:** `iadtm_ip/units/apb/apb_seven_segment`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB slave register-mapped wrapper around the generic
[`seven_segment`](../../display/seven_segment/README.md) 4-digit hex display
driver, so a CPU can update the displayed value and decimal points through the
APB bus.

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/apb_seven_segment.sv` | `apb_seven_segment` | APB slave; instantiates `seven_segment` internally |

## Parameters

| Name | Default | Description |
|------|---------|--------------|
| `D`           | 32         | APB data bus width in bits |
| `A`           | 8          | APB address bus width in bits |
| `O`           | 1          | APB slave-select bus width |
| `I`           | 0          | Slave index in `i_pselx` |
| `CLK_HZ`      | 50_000_000 | Input clock frequency in Hz (passed to `seven_segment`) |
| `REFRESH_HZ`  | 200        | Per-digit refresh rate (passed to `seven_segment`) |

## Register Map

| Address | Name  | Access | Bits   | Description |
|---------|-------|--------|--------|--------------|
| `$00`   | VALUE | R/W    | `[15:0]` | 4 hex nibbles to display: `{dig3, dig2, dig1, dig0}` |
| `$04`   | DP    | R/W    | `[3:0]`  | Decimal-point enable per digit (1 = lit) |

Both registers reset to `0`: the display shows `0000` (a zero nibble is the digit 0,
not blank) with the decimal points off.

## Port Map

| Port | Dir | Width | Description |
|------|-----|-------|--------------|
| `i_pclk`    | in  | 1  | APB clock |
| `i_presetn` | in  | 1  | APB active-low asynchronous reset |
| `i_paddr`   | in  | A  | APB address bus |
| `i_pprot`   | in  | 3  | APB protection type (ignored) |
| `i_pselx`   | in  | O  | APB slave select (one-hot) |
| `i_penable` | in  | 1  | APB enable |
| `i_pwrite`  | in  | 1  | APB write enable |
| `i_pwdata`  | in  | D  | APB write data bus |
| `i_pstrb`   | in  | D/8 | APB write strobes (unused) |
| `o_pready`  | out | 1  | APB ready |
| `o_prdata`  | out | D  | APB read data bus |
| `o_pslverr` | out | 1  | APB slave error |
| `o_dig`     | out | 4  | Digit-select, one-hot active-low |
| `o_seg`     | out | 8  | Segment cathodes (active-low): `[7]=dp [6:0]=gfedcba` |

## Verification

No HVL testbench (see `NO_HVL.md`). Recommended T-cases when one is added:

- T1: Reset — `VALUE`/`DP` registers read back `0`; `dig`/`seg` settle to inactive values.
- T2: Write/read `VALUE` — write `16'hCAFE`, read back, verify `seg`/`dig` reflect it across all four digit slots.
- T3: Write/read `DP` — write each decimal-point bit, verify `seg[7]` follows the active digit slot.
- T4: Address decode — access to an undefined address asserts `o_pslverr`.
- T5: Deselected — `i_pselx[I] == 0` never modifies the registers even with `i_pwrite`/`i_penable` asserted.

## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-09-06 | `1285ceea` | Kyle D. Gilsdorf | Initial APB wrapper around `seven_segment` |
