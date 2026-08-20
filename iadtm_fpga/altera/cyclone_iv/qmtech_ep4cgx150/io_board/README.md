# IADTM I/O Daughterboard — KiCad 9 project

KiCad 9 schematic for the rigid stacked I/O daughterboard that sits on the
QMTECH EP4CGX150 core board's **J4 / J5** headers. It implements the board
described in the FPGA project's
[detailed bring-up reference](../../cyclone_iv_ep4cgx150/README.md#detailed-board-bring-up-and-pinout-reference)
(consolidated from the former `doc/io_board_plan.md`). This KiCad project is
experimental and is not the passive carrier used by the current FPGA image.

**Scope of this pass:** full *schematic* (connectivity capture) + a PCB
**mechanical foundation** (board outline + the two stacking sockets). Routing is
not done — see [Open items](#open-items).

---

## What's here

| File | Purpose |
|---|---|
| `iadtm_io_board.kicad_pro` | KiCad project |
| `iadtm_io_board.kicad_pcb` | PCB — 150×120 outline (core mate 84.1×67.1), all 118 parts placed + ratsnest |
| `iadtm_io_board.kicad_sch` | Root sheet — **J4 / J5** connectors + sub-sheet symbols |
| `power.kicad_sch` | VIN entry, 3V3 buck, 5V passthrough |
| `hyperram.kicad_sch` | 4× HyperRAM (x8) lockstep → 32-bit / 64 MB |
| `vga.kicad_sch` | 12-bit resistor-ladder VGA + DE-15 |
| `ps2.kicad_sch` | dual PS/2, BSS138 level shifters |
| `uart.kicad_sch` | MAX3232 + DE-9 |
| `controls.kicad_sch` | LEDs[3:2], buttons, buzzer, IR, i2c0 pull-ups |
| `storage.kicad_sch` | SPI-NOR (BIOS) + microSD |
| `io_expander.kicad_sch` | MCP23017→7-seg, PCF8574→HD44780 LCD (over I²C) |
| `iolib.kicad_sym`, `sym-lib-table` | project symbol library |
| `gen_io_board.py`, `build_io_board.py` | schematic **generator** (source of truth) |
| `gen_pcb.py` | PCB mechanical-foundation generator (pcbnew) |
| `io_board_schematic.pdf` | rendered preview (all sheets) |

Open it: `kicad iadtm_io_board.kicad_pro`, or just open `iadtm_io_board.kicad_sch`
in eeschema. Stats: **120 components, 193 nets, ERC clean (0 violations).**

---

## How it's built (and why a generator)

The schematic is **generated**, not hand-drawn. `build_io_board.py` parses the
two authoritative sources and emits the `.kicad_sch` files:

- [`../../cyclone_iv_ep4cgx150/syn/fpga_top.qsf`](../../cyclone_iv_ep4cgx150/syn/fpga_top.qsf)
  → signal → FPGA ball
- [FPGA project README — J4/J5 pinout](../../cyclone_iv_ep4cgx150/README.md#j4j5-expansion-header-pinout)
  (formerly `doc/j4j5_pinout.md`) → header pin → FPGA ball

So **the J4/J5 pin↔net mapping is derived directly from the QSF you already
assigned** — no hand transcription, and re-running the generator picks up any
QSF/pinout edit. To regenerate:

```sh
"C:\Program Files\KiCad\9.0\bin\python.exe" build_io_board.py
```

(Validate with `kicad-cli sch erc iadtm_io_board.kicad_sch` and
`kicad-cli sch export netlist ...`.)

The PCB mechanical foundation is generated separately:

```sh
"C:\Program Files\KiCad\9.0\bin\python.exe" gen_pcb.py
```

It builds a **fully-populated, cluster-placed** board (scripted netlist import).
The outline is **enlarged to 150×120 mm**; the **84.1×67.1 core-board mate** is
marked on the `Cmts_User` layer (J4/J5 sit there to align with the core board's
pins, 61 mm apart, 2.54 mm, female). All **118 footprints carry their nets (full
ratsnest)**. Placement:

- **HyperRAM** dies tight under J5 (§7 SI-critical) + their decoupling/series-R
- **Right edge:** VGA DE-15, UART DE-9, microSD, LCD header (edge-mounted)
- **Off-board module** (staged right of the outline, connects via header): 4-digit 7-seg
- **Functional zones:** power + controls (right-inner column), I²C expander (core band), peripherals tiled across the wide bottom strip

Net classes — `Power` (wide), `HyperRAM` (tight/controlled, `HR_*`), `Default` —
encode the §8 intent. ~273 unconnected = the ratsnest to route.

> **Sizing note:** growing the outline from 84.1×67.1 to 150×120 dropped the
> placement overlaps from ~105 to ~16 (minor courtyard touches in the dense
> resistor stacks — nudge by hand). The 84.1×67.1 footprint only has to *mate*
> J4/J5; the board is free to overhang the core board, which is what buys the
> room. Revisit the outline against your enclosure.

**Routing / autorouter:** no KiCad version (incl. 9) ships a built-in
autorouter. Use **FreeRouting** (free, external): `File → Export → Specctra DSN`
→ route in FreeRouting → `File → Import → Specctra Session (.ses)`. KiCad 8/9
have an official Freerouting plugin (install via **Plugin & Content Manager**;
needs Java) that automates the round-trip. Place parts first, then autoroute.

**Caveats:** the 4 HyperRAM dies use a placeholder `BGA-24` footprint whose pads
(`A1..E5`) don't map to the generic symbol pins, so those 64 pads import without
nets — swap in the real HyperRAM part. The PS/2 jacks use project footprint
`iolib:MiniDIN-6_PS2` (in `iolib.pretty`, registered via `fp-lib-table`) — a
**real mini-DIN-6 land pattern** (proper non-grid PS/2 pin cluster + 3 shield
posts) adapted from the open-source [4x1md/kicad_libraries](https://github.com/4x1md/kicad_libraries)
footprint. Pads 1-6 = PS/2 pins; the `SH` shield posts should be tied to GND in
layout. Confirm against your exact ordered SKU (e.g. CUI/Same Sky MD-60S, Kycon
KMDGX-6S-BS) before fab.

### Two conventions worth knowing
1. **Connectivity is by global label.** A net = a label name shared across
   sheets; there are deliberately no drawn wires between blocks. This makes the
   netlist exact and unambiguous (e.g. `HR_CS_N` ties J5 + all four dies). It
   reads like a netlist-on-a-page rather than a hand-routed schematic.
2. **Symbols are generic boxes** with correct pin names/numbers and tentative
   footprints. They're real, ERC-able KiCad symbols — swap them for vendor
   symbols/footprints in eeschema as parts are chosen. Spare header pins are
   left unlabeled (the pin still shows its FPGA ball), so the dangling-label ERC
   check stays meaningful for real nets.

---

## Open items

Carried forward from `io_board_plan.md` §10 (still blocking, **not** resolved here):

1. **HyperRAM die** — 3.0 V / 16 MB sourcing (e.g. ISSI IS66WVH16M8). Symbol/
   footprint are placeholders (`BGA-24_6x8mm`).
2. **VIN on the header** — presence and current capability (drives the whole
   power tree). Power sheet assumes VIN is available on header pins 63/64.
3. **J4/J5 mechanical** — *resolved from the core-board drawing:* outline
   84.1×67.1 mm, 61 mm centreline spacing, 2.54 mm pitch, female sockets.
   Still verify off the physical board: **pin-1 corner/keying**, the headers'
   **exact X-offset** along the edge, and which silk (J4/J5) is which edge.
4. **EPCS density** — config-device choice (core-board / QSF concern).

Deferred by scope (foundation placed, not routed):
- **PCB layout** — remaining footprint placement, stackup, routing, the HyperRAM
  SI work (length-match `hr_clk` to the 4 lanes, solid ground to the J5 crossing).
- **Footprints** — assigned tentatively; the MiniDIN-6 ports have none (no
  built-in KiCad footprint). Confirm all against the actual chosen parts.
- **Generic box symbols** — replace with vendor symbols where it matters.
