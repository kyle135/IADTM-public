# seven_segment

**Unit path:** `iadtm_ip/units/display/seven_segment`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Generic 4-digit common-anode 7-segment LED display driver. Time-multiplexes
four hex nibbles onto a shared segment-cathode bus at a configurable
per-digit refresh rate.

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/seven_segment.sv` | `seven_segment` | 4-digit hex display driver — name matches unit dir |
| `hdl/led_display.v`    | `led_display`   | Legacy walk-indicator module (not built by default; vestigial from ASU lab origin) |

## Parameters

| Name | Default | Description |
|------|---------|-------------|
| `CLK_HZ`     | 50_000_000 | Input clock frequency in Hz |
| `REFRESH_HZ` | 200        | Per-digit refresh rate (full bus rate = 4 × REFRESH_HZ) |

## Port Map

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `clk`   | in  | 1  | System clock |
| `rst_n`  | in  | 1  | Active-low asynchronous reset |
| `value` | in  | 16 | 4 hex nibbles to display: `{dig3, dig2, dig1, dig0}` |
| `dp`    | in  | 4  | Decimal-point enable per digit (1 = lit) |
| `dig`   | out | 4  | Digit-select, one-hot active-low |
| `seg`   | out | 8  | Segment cathodes (active-low): `[7]=dp [6:0]=gfedcba` |

## Segment Layout

```
   aaa
  f   b
   ggg
  e   c
   ddd  dp
```

`seg[6:0]` encodes segments `g f e d c b a` (MSB → LSB). `seg[7]` is the
decimal point. All outputs are active-low (common-anode panels).

## Hex Encoding (active-low gfedcba)

| Nibble | gfedcba | Nibble | gfedcba |
|--------|---------|--------|---------|
| `0` | `1000000` | `8` | `0000000` |
| `1` | `1111001` | `9` | `0010000` |
| `2` | `0100100` | `A` | `0001000` |
| `3` | `0110000` | `B` | `0000011` |
| `4` | `0011001` | `C` | `1000110` |
| `5` | `0010010` | `D` | `0100001` |
| `6` | `0000010` | `E` | `0000110` |
| `7` | `1111000` | `F` | `0001110` |

## Verification

`make verilator_all` runs [`hvl/seven_segment_tb.sv`](hvl/seven_segment_tb.sv)
(`CLK_HZ = 800`, `REFRESH_HZ = 50`, so each digit is held for 4 clocks):
407 checks, 0 failures.

- T1: Reset shows digit 0 (`dig = 1110`) with `0` and the decimal point off.
- T2: Each digit is held for exactly `DIV` clocks, in the order 0, 1, 2, 3.
- T3: Every nibble 0-F on every digit, checked against a lit-segment table written
  independently of the RTL's.
- T4: `dp[i]` lights the decimal point on digit `i` only.
- T5: An asynchronous reset mid-refresh returns to digit 0 at once.

A wrong segment pattern for `9` in the RTL is caught (T3).

### On hardware

The Basys 2 `seg7` image
([`iadtm_fpga/xilinx/basys2_xc3s100e`](../../../../iadtm_fpga/xilinx/basys2_xc3s100e/README.md))
shows the switches and a counter on the board's four-digit display.

## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-11-23 | `863f54e1` | Kyle D. Gilsdorf | The terminal count of the refresh divider is an unsigned `localparam` (`TICK_MAX`). `DIV_W'(DIV - 1)` is a signed cast, which `sv2v` keeps, and XST 14.7 never matched it against the unsigned `tick_cnt` when its top bit was set, so in an ISE build the display stayed on digit 0. New bench `seven_segment_tb` (407 checks) replaces the one written for the removed `seg_display`; `NO_HVL.md` removed. Runs on the Basys 2 (`seg7`). |
| 2026-05-21 | `f3d22940` | Kyle D. Gilsdorf | Rewrite: replace hardcoded traffic-light `seg_display` with general 4-digit hex driver; rename module/file to match unit dir |
