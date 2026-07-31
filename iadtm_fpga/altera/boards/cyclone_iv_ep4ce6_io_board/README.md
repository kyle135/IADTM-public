# EP4CE6 Core Board I/O Daughterboard — KiCad 9

KiCad 9 schematic for a small daughterboard that plugs into the EP4CE6 core
board's **J5 / J6** expansion headers (the two 2.54 mm, 2x23 pin rows running
down the middle of the board — see
[`../../cyclone_iv_ep4ce6/doc/board.jpg`](../../cyclone_iv_ep4ce6/doc/board.jpg)).
It adds the two peripherals originally sketched for this board in
`cyclone_iv_ep4ce6_sms/README.md` — **VGA output** and an **SD card slot** —
plus a **Sipeed Tang PMOD Joystick** (Digilent Pmod JSTK2-compatible).

**Scope of this pass:** full schematic (connectivity capture) plus a **PCB
mechanical foundation** — board outline, all 19 footprints placed with nets
assigned from the netlist, not yet routed — plus connector/component
silkscreen labels so the board shows what's connected where at a glance (see
[Board floorplan](#board-floorplan--whats-connected-where)). See
[Open items](#open-items).

![3D render, top side](board_3d_top.png)

---

## What's here

| File | Purpose |
|---|---|
| `header_pinout.md` | J5/J6 header-pin → FPGA-pin source (parsed, not transcribed by hand) |
| `cyclone_iv_ep4ce6_io_board.kicad_pro` | KiCad project |
| `cyclone_iv_ep4ce6_io_board.kicad_sch` | Root sheet — J5 + J6 connectors, all 46 pins each |
| `vga.kicad_sch` | R3G3B2 resistor-ladder VGA DAC + DE-15 connector |
| `sd_card.kicad_sch` | microSD slot over SPI (CS/MOSI/MISO/SCK/CD) |
| `joystick.kicad_sch` | Sipeed Tang PMOD Joystick (JSTK2-compatible, SPI: SS/MOSI/MISO/SCK) |
| `iolib.kicad_sym`, `sym-lib-table` | Generated project symbol library |
| `gen_io_board.py`, `build_io_board.py` | Schematic **generator** (source of truth) |
| `cyclone_iv_ep4ce6_io_board.kicad_pcb` | Board outline + all footprints placed (unrouted) |
| `gen_pcb.py` | PCB mechanical-foundation generator (pcbnew) |
| `board_3d_top.png`, `board_3d_bottom.png` | Rendered 3D previews (`kicad-cli pcb render`) |

Open it: `kicad cyclone_iv_ep4ce6_io_board.kicad_pro`, or open
`cyclone_iv_ep4ce6_io_board.kicad_sch` directly in eeschema.

---

## How it's built (and why a generator)

The schematic is **generated**, not hand-drawn: `build_io_board.py` parses
two authoritative sources —

- [`header_pinout.md`](header_pinout.md) → J5/J6 header pin → FPGA pin
- [`../../cyclone_iv_ep4ce6/syn/fpga_top.qsf`](../../cyclone_iv_ep4ce6/syn/fpga_top.qsf) → confirms none of the onboard peripherals' pins collide with J5/J6

— and emits every `.kicad_sch` file from that. Re-running the generator after
a `header_pinout.md` edit picks the change straight up:

```sh
python3 build_io_board.py
```

No `pcbnew` dependency — plain `python3` is enough. Validate with:

```sh
kicad-cli sch erc cyclone_iv_ep4ce6_io_board.kicad_sch
```

The PCB is a separate step, `gen_pcb.py`, which **does** need `pcbnew`
(KiCad's bundled Python) since it loads real footprints and places them:

```sh
kicad-cli sch export netlist --output net.net cyclone_iv_ep4ce6_io_board.kicad_sch
python3 gen_pcb.py
kicad-cli pcb render --side top --quality high --floor --perspective --rotate "-25,0,15" -o board_3d_top.png cyclone_iv_ep4ce6_io_board.kicad_pcb
```

It hand-parses the netlist (no `kicad-cli pcb` subcommand imports one) and
places each footprint via `pcbnew.FootprintLoad` + `pad.SetNet(...)`, the same
approach the sibling CGX150 project's own `gen_pcb.py` uses. J5/J6 are placed
as two parallel rows (matching how they sit on the real core board); DE-15
above J5, microSD below J6, resistors alongside each. **Not routed** — no
copper traces, just placement + net assignment, enough for a 3D preview and a
starting point for real layout.

### Where `header_pinout.md` came from

`cyclone_iv_ep4ce6_sms/README.md` originally had a pin-number grid for these
same two headers, added in commit `a913da2f` alongside an unrelated 20-pin
VGA/SD table and a paragraph of copy-pasted third-party marketing text (both
since removed as unrelated/inaccurate — see that file's git history). The
grid itself, however, checks out: it matches a real schematic of this exact
core board (connectors J5/J6, both `HDR2.54-2X23P`) pin-for-pin. That's what
was split out into `header_pinout.md` here, and is the sole source this
project's connector definitions are generated from.

### VGA and SD card pin choices are new, not recovered

The original 20-pin table's VGA_R0-2/SD_CLK signal-to-pin claims (e.g.
`PIN_133` for `SD_MOSI`) never matched anything real — `PIN_133`/`PIN_132`
are this board's actual 7-segment-display pins, and this board has no SD
card interface in any RTL project in this repo. Those claims aren't reused.
Instead, `build_io_board.py` picks its own pins for VGA/SD fresh, from
`header_pinout.md`'s confirmed-spare J6 (VGA) and J5 (SD) pin lists — see
`VGA_PINS`/`SD_PINS` at the top of that file. The joystick (added later)
follows the same approach: `JOYSTICK_PINS` uses 4 more of J5's free pins
(39/43/46/50, distinct from `SD_PINS`'s 38/42/44/49/51) for SS/MOSI/MISO/SCK,
with GND/VCC riding the same shared `"GND"`/`"+3V3"` global-label nets the SD
card already uses (J5 has no fixed +3V3 rail of its own — only
jumper-selectable voltage columns — so power for anything on J5 comes via
J6's fixed rail by net-name match, not physical proximity). All three peripherals' pin choices were cross-checked against the real
physical board's own schematic (LEDs, buttons, config flash, JTAG, UART, SPI
flash, oscillators) to confirm no actual collision, not just an assumption
from the header table alone — `fpga_top.qsf`'s own pin assignments for
onboard peripherals (VGA/LCD/7-seg/PS2/IR/buzzer/SDRAM) turned out to
describe a different, similarly-specced reference board, not this one (that
qsf's "PIN_133/PIN_132 = 7-segment display" claim mentioned above is an
example of exactly that — this board has no 7-segment display at all).

### Two conventions worth knowing
1. **Connectivity is by global label**, not drawn wires — a net = a label
   name shared across sheets.
2. **Symbols are generic boxes** with correct pin names/numbers, real and
   ERC-able. Swap for vendor symbols/footprints as specific parts are chosen.

---

## Board floorplan — what's connected where

`board_3d_top.png` / `board_3d_bottom.png` are the rendered current PCB. This
board mates **upside-down** to the core board: J5/J6 (the two connectors that
actually plug into it) are **bottom-mounted**, pins facing down — same
convention as the sibling CGX150 project's mating headers. VGA (J1), the SD
card (J2), and all resistors stay top-mounted (they face outward/up, away
from the core board). J5/J6's silkscreen (PIN1 markers + identity labels)
lives on the **back** silkscreen layer accordingly, mirrored so it reads
correctly when the board is viewed from the bottom.

| Connector | Header group | What's behind it |
|---|---|---|
| **J5** | VB group | SD card (J2) + joystick (J3) — GND only; this header contributes no +3V3 |
| **J6** | VC group | VGA (J1) + the daughterboard's +3V3/5V power entry |

- **J1 (VGA DE-15)**: labeled "VGA (J1)" (front silkscreen); its resistor
  ladder (R1–R10) is labeled as a group, "VGA LADDER".
- **J2 (microSD)**: labeled "SD CARD (J2)" (front silkscreen); its 4 series
  resistors (R11–R14) are labeled as a group, "SD SERIES R".
- **J3 (Sipeed Tang PMOD Joystick)**: labeled "JOYSTICK (J3)" (front
  silkscreen). JSTK2-compatible, SPI (SS/MOSI/MISO/SCK on J5 pins 39/43/46/50;
  GND/+3V3 via the same shared nets J2 uses). Top-mounted like J1/J2, placed
  in the open strip right of the two headers (x>141mm), clear of everything
  else on the board.
- **J5 / J6 pin-1 markers**: a small "PIN1" silkscreen tag (back silkscreen,
  mirrored) sits at each header's actual queried pad-1 position (not a
  guessed corner).

Labels are placed by the same collision-avoidance helper used on the sibling
CGX150 project (`add_note_clear` in `gen_pcb.py`): each candidate position is
checked against every footprint *and reference-designator text* already on
the board before being accepted. That check caught two real problems before
this was called done:

- The original VGA resistor grid (R1–R10) placed R1, R2, R3, R6, R7, and R8
  **physically inside J5's own connector housing** — R6/R7 were completely
  hidden under J5's opaque 3D body in the render, not just under a label.
  This was a genuine pre-existing placement bug, not merely a labeling gap;
  fixed by moving the whole ladder to a column clear of both J5 and J1
  (see the comment above the resistor placement loop in `gen_pcb.py`).
- A first attempt at the PIN1 marker landed on top of the connector's own
  "J5"/"J6" reference-designator silkscreen (both sit in the same
  just-outside-the-housing strip) — fixed by registering refdes text
  bounding boxes too, not just footprint courtyards, so the collision
  checker actually sees them.

**Bottom-mount gotchas** (from correcting J5/J6 to bottom-mounted, above):
calling `pcbnew`'s `Footprint.Flip()` on a footprint not yet added to the
board segfaults KiCad 9.0.9 — `board.Add(fp)` has to happen first on the
flip path. And back-layer text needs its mirror flag set explicitly or it
renders backwards when the board is actually viewed from the bottom —
verified by rendering `--side bottom` and reading the text, not assumed.

---

## Open items

1. **Not routed** — footprints are placed with correct nets assigned, but
   there are no copper traces yet. Board outline (150x110mm) and placement
   are for a clear 3D preview, not a fabrication-checked layout.
2. **Passive values are placeholders.** The VGA ladder uses standard R/2R/4R
   ratios (1k/2k/4k) for a 75-ohm-load resistor DAC, and the SD card's series
   resistors use a common microSD-breakout convention (33R) — neither is
   independently confirmed against a real build; treat as a starting point.
3. **VGA/SD pin choices are unfabricated** — they're free J6/J5 pins chosen
   for this design, not physically wired on any existing board. Confirm they
   don't conflict with anything before committing to a layout (cross-checked
   against `fpga_top.qsf` at generation time; see `gen_io_board.py`'s
   docstring).
4. **Power**: this daughterboard draws +3V3/GND directly from J6's fixed-rail
   pins (not the jumper-selectable VC rail), so no jumper configuration is
   needed for it to work — but confirm the core board's `+3V3` rail has
   enough spare current budget for the DAC + SD card before relying on it.
5. **J5/J6 mechanical** — pitch (2.54 mm) and row count (2x23) are confirmed
   from the real schematic; physical pin-1 keying/orientation on the core
   board was not independently re-verified in this pass.
6. **J1 (VGA DE-15) hangs off the board's top edge** — its footprint's
   bounding box extends to roughly y=-8mm, i.e. part of the connector's
   housing/backshell renders past the board outline (visible in
   `board_3d_top.png`). Found while adding silkscreen labels; not fixed here
   since it's a placement/outline question (move J1 down, or grow the
   outline), not a labeling one.

## Verification done so far

- `python3 build_io_board.py` runs clean (plain python3, no `pcbnew` needed).
- `kicad-cli sch erc cyclone_iv_ep4ce6_io_board.kicad_sch` (KiCad 9.0.9):
  **0 errors, 0 warnings.**
- `python3 gen_pcb.py` places all 19 footprints (nets assigned from the
  exported netlist) with no load errors.
- `kicad-cli pcb render` produces a clean 3D preview from both sides —
  confirmed every footprint has a resolvable 3D model (an earlier placement
  pass had J5/J6 overlapping until their real, silkscreen-text-inflated
  bounding box was checked directly against `pcbnew`, not assumed from pad
  pitch alone).
- **Pairwise footprint bounding-box overlap check** (all 19 footprints,
  `GetBoundingBox(False, False)`, 0.3mm margin): **0 overlaps.** This
  superseded an earlier, wrong "no components visually overlap" claim here —
  the same check actually found 6 real overlaps (R1/R2/R3/R6/R7/R8 sitting
  inside J5's connector housing; R6/R7 were fully hidden under it, invisible
  in any render) while adding silkscreen labels below. Fixed by moving the
  VGA resistor ladder to a column clear of J5; re-checked after the fix, and
  again after later adding the joystick footprint (still 0/0).
