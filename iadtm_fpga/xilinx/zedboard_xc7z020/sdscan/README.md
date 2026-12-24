# ZedBoard SD card sampling scan (BUG-101)

Finds where in the SPI clock the SD card in the PmodSD (JA) changes MISO, so the board's
SD readers (`zedboard_sd_loader`, `tg16_sd_disc`, `snes_sd_loader`) can take the bit
where it is steady. See `BUG-101` in [ISSUES.md](../../../../ISSUES.md) and CHANGELOG 7.31
for why: four readers' results on the board fit a card that changes MISO 30 to 59 ns
after SCLK **rises**, not after it falls as the SD spec's default timing says.

## What it does

`hdl/zedboard_sd_scan.sv` sets the card up at 250 kHz, then reads blocks 0 to 63 with
CMD17 at 5.56 MHz (100 MHz / 18, near the PS1's 5.64), once for each of the 18 clocks of
the SCLK period. In pass *p* the bit is the MISO pin as registered *p* clocks (10 *p* ns)
after SCLK's register falls; SCLK rises at 90 ns. Each block is checked against its own
CRC16, so no reference copy is needed. Every SD flop is in its IOB, so the result does not
change with the routing.

```
pass:   0  1  2  3  4  5  6  7  8 | 9 10 11 12 13 14 15 16 17
SCLK:   low ...................... | high ......................
            the card's change shows as the pass where the good count drops
```

A card that changes MISO D ns after the fall fails the passes before D; one that changes it
D ns after the rise fails the passes after 90 + D. The pads add a few ns either way.

The card is only read. Power-cycle the board first if a game was reading the card (BUG-100).

## Use

```
make bit                 # Vivado, a few minutes
make program             # ps7_init, the bitstream, ps7_post_config (xsdb over J17)
make read                # the table, over the same cable
make read HALF=4         # a new scan at 12.5 MHz first (HALF 2 to 16: 100 / (2 HALF) MHz)
make sim_check           # Verilator: the scan against the card model, MISO after the fall
                         # (2, 37 ns; 25 ns at HALF 4) and after the rise (45 ns; v1 card)
```

LEDs: LD7 the scan is done, LD6 busy, LD5 the card setup failed, LD4-LD2 its step (1 CMD0,
2 CMD8, 3 ACMD41, 4 CMD58/CMD16), LD1 a v2 card, LD0 high capacity. BTNC starts again.

## Status

`make sim_check` passes (Verilator 5.052, 2026-12-24). On the board 2026-12-24 (setup slack
2.325 ns, the four SD flops in IOBs), the 960 MB card in JA (v2, standard capacity):

| Clock | Passes that read all 64 blocks | Failing passes |
| --- | --- | --- |
| 5.56 MHz (`HALF` 9) | 30 to 170 ns | 0 to 20 ns (no data token) |
| 16.7 MHz (`HALF` 3) | 30 to 50 ns | 0 to 20 ns |
| 25 MHz (`HALF` 2) | 30 ns | 0 to 20 ns |

The card changes MISO 20 to 30 ns after SCLK's register falls, at every speed: mode 0
as the spec has it, with about 25 ns of card and pads. A reader should take the bit late in
the period (as `zedboard_sd_loader` has since CHANGELOG 6.85), at least 30 ns after the fall.
