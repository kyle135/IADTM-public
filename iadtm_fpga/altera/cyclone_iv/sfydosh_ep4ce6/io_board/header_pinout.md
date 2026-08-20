# EP4CE6 Core Board — Expansion Header Pinout

Physical pin-header layout for the three populated 2.54 mm breakout groups on
the EP4CE6E22C8N (TQFP-144) development board. Two 2x23 groups run through the
middle of the board; a 2x12 group is beside the push buttons. This is the
source-of-truth file `build_io_board.py` parses to map header pin → FPGA ball.

The three populated groups and their silkscreen labels are visible in the
[EP4CE6E22C8N user-manual image](https://manuals.plus/ae/1005009825630078).
Numbers below are FPGA package pin numbers, not header pin positions.

## Top header (J6) — "VC group", voltage-selectable via jumper

Top row and bottom row of the same 2x23 connector. The 4 leftmost columns are
a jumper-selectable voltage rail (choose one of 3.3/2.5/1.8/1.2 V with a
jumper cap); the 12 middle columns are FPGA I/O; the rightmost columns are
fixed rails.

| VC | VC | VC | VC | 144 | 142 | 138 | 136 | 133 | 129 | 127 | 125 | 121 | 119 | 113 | 111 | 5V | 5V | 3.3 | 3.3 | 2.5 | 2.5 | GND |
|----|----|----|----|-----|-----|-----|-----|-----|-----|-----|-----|-----|-----|-----|-----|----|----|-----|-----|-----|-----|-----|
| 3.3 | 2.5 | 1.8 | 1.2 | 143 | 141 | 137 | 135 | 132 | 128 | 126 | 124 | 120 | 115 | 112 | 110 | 5V | 5V | 3.3 | 3.3 | 2.5 | 2.5 | GND |

## Right-side 2x12 header (beside the button column)

This is a populated third header group on the user's compact EP4CE6E22C8N
module. The carrier assigns its first seven rows to the 14-signal Pmod-VGA.

| | |
|---|---|
| 105 | 106 |
| 103 | 104 |
| 100 | 101 |
| 98 | 99 |
| 85 | 86 |
| 77 | 83 |
| 76 | 28 |
| 30 | 31 |
| 32 | 33 |
| 34 | NC |
| GND | GND |
| GND | GND |

## Bottom header (J5) — "VB group", voltage-selectable via jumper

Same layout convention as J6: 4 jumper-selectable voltage columns, 13 FPGA
I/O columns, fixed rails at the right edge.

| 1.2 | 1.8 | 2.5 | 3.3 | 38 | 42 | 44 | 49 | 51 | 53 | 55 | 59 | 64 | 66 | 68 | 70 | 72 | 1.8 | 1.8 | 1.2 | 1.2 | GND | GND |
|-----|-----|-----|-----|----|----|----|----|----|----|----|----|----|----|----|----|----|-----|-----|-----|-----|-----|-----|
| VB | VB | VB | VB | 39 | 43 | 46 | 50 | 52 | 54 | 58 | 60 | 65 | 67 | 69 | 71 | NC | 1.8 | 1.8 | 1.2 | 1.2 | GND | GND |

## Notes

- The `cyclone_iv_ep4ce6/syn/fpga_top.qsf` assignments describe a larger
  development baseboard and must not be used to infer what is soldered onto
  this compact core module.
- Verify all three connector center positions and pin-1 orientation against
  the physical module before fabrication.

- This is the same data originally captured in `cyclone_iv_ep4ce6_sms/README.md`
  (added in commit `a913da2f`), which also had an unrelated 20-pin VGA/SD-card
  table and a paragraph of copy-pasted, unrelated third-party product
  marketing text mixed into the same edit. Those two things are **not**
  reproduced here: neither the VGA_R0-2/SD_CLK pin labels nor their claimed
  `PIN_133`/`PIN_132` assignments match this board's real `fpga_top.qsf` (both
  those specific pins are actually used by the onboard 7-segment display) or
  the real schematic reviewed for this project — they don't belong to this
  board. The pin-number grid above, by contrast, matches the real schematic
  exactly and is reproduced as-is.
