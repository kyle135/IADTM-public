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

No HVL testbench (see `NO_HVL.md`). Recommended T-cases when one is added:

- T1: Reset — `dig`/`seg` settle to safe inactive values.
- T2: Refresh rate — `dig` cycles through `0001/0010/0100/1000` at `REFRESH_HZ` per slot.
- T3: Encoding — drive each nibble 0..F, verify `seg[6:0]` matches the table above.
- T4: Decimal points — `dp[i]` controls `seg[7]` only when slot `i` is active.
- T5: Multi-digit value — display `16'hCAFE`, sample all four slots, verify each nibble shows correctly.

## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-05-21 | _pending_ | Kyle D. Gilsdorf | Rewrite: replace hardcoded traffic-light `seg_display` with general 4-digit hex driver; rename module/file to match unit dir |
