# Saturn Gate 8: VDP2 complete

`FEAT-082`, Gate 8 of [`SS_GATES.md`](SS_GATES.md#gate-8). Author: Kyle D. Gilsdorf.
**Status (2026-12-27): steps 1-4 pass in simulation; steps 5-7 are open, and nothing of this gate
has been synthesised or has run on a board.**

[Gate 5](SS_GATE5.md) gave VDP2 its four normal scroll planes and [Gate 6](SS_GATE6.md) the
sprite layer. This gate adds everything else in the chip.

Sources: Sega's VDP2 User's Manual (1997), as in Gate 5, and nothing from an emulator or an SDK
([the evidence rule](SS_GATES.md#what-counts-as-evidence)).

## How each step is checked

As in Gates 5 and 6:

1. `sw/tools/vdp2_ref.py` draws the feature from the manual's rules. `make vdp2_ref` checks single
   dots and lines of it against values worked out by hand.
2. `make vdp2_scenes` runs whole frames of `ss_vdp2` against the model's pictures, dot for dot:
   every state of the hand-made checks, then random states that use the feature together
   with those before it, a third of them with registers rewritten between lines.
3. `rules()` in the model loses the feature from its list of what it doesn't draw.

A step ends when its scenes and all the earlier ones match, and faults planted in its RTL are caught.

## The steps

| Step | Content | Manual | State |
| --- | --- | --- | --- |
| 1 | Windows W0 and W1 (rectangles and line tables), the sprite window, the transparent and colour calculation windows; normal and MSB shadows | 8, 14 | Passes in simulation (2026-12-27) |
| 2 | Mosaic, vertical cell scroll, special function codes with special priority and special colour calculation | 4.11, 5.3, 10.3, 11.2, 12.2 | Passes in simulation (2026-12-27) |
| 3 | The line colour screen, extended colour calculation and the blur | 7.1, 12.1 | Passes in simulation (2026-12-27) |
| 4 | RBG0: the rotation parameter tables, the coordinate formulas, cell and bitmap format, the over-area modes | 4.7, 4.8, 6.1-6.3 | Passes in simulation (2026-12-27) |
| 5 | Coefficient tables a line and a dot, in VRAM and in colour RAM; the rotation parameter window; RBG1 | 6.4, 8.2 | Open |
| 6 | High resolution (640 and 704), interlace (single and double density), the exclusive monitor modes; VDP1's framebuffer in those modes and rotated | 2 | Open |
| 7 | `make vdp2_frames` programs on the whole console for each feature; fit checkpoint 3 | | Open |

The order puts first what needs no new VRAM reads during the picture, then what does. Rotation
comes after the colour paths, because its planes go through all of them. High resolution is
late because it changes the dot clock under everything else.

The board is the [QMTECH XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/README.md),
so fit checkpoint 3 is taken there.

## Step 1: windows and shadows

**Windows (chapter 8).** `ss_vdp2_scroll` compares the dot's place with W0 and W1. X comes from the
position registers, or for a line window from its table in VRAM, read before each line after the
back screen's colour. The sprite window is the top bit of VDP1's dot. Each screen has a control byte
that picks its windows, the inside or outside of each, and AND or OR. In its area:

- a scroll plane's dot is transparent (clocks 3-6, before the priority order);
- the sprite layer is transparent, its shadows included (clock 4);
- colour calculation does not happen (clock 13).

The rotation parameter window and RBG0's control byte wait for steps 4 and 5.

**Shadows (chapter 14).** The dot's data decides, by the sprite type:

| Data | Shadow |
| --- | --- |
| Colour bits all 1 but the lowest | Normal: on the picture without the sprite, where that screen's bit in SDSTL is set |
| Top bit alone (H'8000), types 2-7 | Transparent: the same, if TPSDSL is set |
| Top bit and others, types 2-7 | The sprite itself, always |

A shadow counts only where the sprite would be on top. It halves the finished colour, after colour
calculation and offset (clock 14).

Building the model caught one mistake of its own: a sprite with the shadow bit but priority 0, which
is not shown, still darkened the screen below it.

## Step 2: special functions, mosaic, vertical cell scroll

**Special functions.** Two bits of the pattern name, or of `BMPNA` for a bitmap, now go along with
each dot. With the plane's mode they set the lowest bit of its priority (table 11.2) and whether colour
calculation is allowed (table 12.3), alone or only for the dot codes in `SFCODE`. So priority belongs to a
dot now, not to a plane.

**Mosaic.** The line set-up takes the first line of the area in place of the line, for the line scroll table
too, and each plane keeps the first dot of its area for the rest of it.

**Vertical cell scroll.** Its table is read in two clocks of each dot that the fetch does not use, one
group of cells ahead, so every cell knows its Y before its pattern name is asked for. The cycle pattern
still decides: without command C (NBG0, T0-T1) or D (NBG1, T0-T2) in the table's bank, nothing is added.

## Step 3: line colour, extended calculation, blur

The three highest dots are kept instead of two. The second image, which colour calculation mixes with the
top one, is worked out in a clock of its own:

- **Line colour screen:** where the top screen's bit in `LNCLEN` is set, the line's colour becomes the second
  image and the others move down one. Its table is read before the line.
- **Extended calculation:** the second image takes in the third, and with a line colour the fourth, by
  table 12.2: by their enable bits, and in colour RAM modes 1 and 2 only where the lower one is RGB.
- **Blur:** in colour RAM mode 0, where the chosen screen is the first or second image, the second
  becomes that screen's dot and the two before it, 2:1:1.

The third colour RAM read of a dot serves the third image or the blur, which never work together. The
picture comes out two clocks later than before.

## Step 4: the rotated plane RBG0

It is a module of its own, `hdl/ss_vdp2_rot.sv`. What it shares with NBG0-NBG3 (a pattern name's fields, a dot's
code, colour and special functions) moved to `hdl/ss_vdp2_pkg.sv`.

**Before each line** both parameter tables are read, 48 longwords, in clocks in which nothing else reads
VRAM. `Xst` and `Yst` come from the table on the first line and where `RPRCTL` asks, which clears its bits; on the other
lines they step on by the line's own delta. One multiplier then forms the 32 products of section 6.1.

**For each dot** X = kx (Xsp + dX h) + Xp, and Y the same way, are worked out four dots ahead of the
picture. Then come the over process, the dot's own pattern name and its own character data. RBG0 has whole VRAM banks
to itself (`RAMCTL`), so these reads never meet the other planes': there the cycle patterns are ignored
and the CPU has no slot. The dot joins the others in clock 3, first among planes of equal priority.

`KAst` and its deltas are read but not used yet: coefficient tables, modes 2 and 3 of `RPMD` and RBG1 are step 5.

The random scenes found one fault that no hand check had: the blur of RBG0 took dots 0 and 1 of a line from the end of the line
before, since RBG0's dot was not held back outside the picture. It has a check of its own now.

## Results

| Check | Result |
| --- | --- |
| `make vdp2_ref` | 1,540 checks, 956 more than before this gate; 480 of those only say that a dot shows one of two colours |
| `make vdp2_scenes`, random scenes | Match: 96 scenes with step 4 (seed 7), 7.5 million dots; before it 48 + 48 with step 2 and 48 with step 3 |
| The same, the states of `vdp2_ref_test.py` | Match: all 982, with 8 more random ones 71.0 million dots, on the final RTL |
| Other benches: `top_lint`, `vdp2_frames`, `vdp1_frames`, `verilator_all` | All pass; the last two ran before the fix to the blur of RBG0 |
| Faults planted in the RTL | All 36 caught. Six of them (`swstale`, `tpsd`, `blurhist`, `thirdsp`, `tieprio`, `rmosaic`) only by hand-made scenes; `thirdsp` needed a new one, three planes over a sprite in extended calculation |

## Decisions marked VERIFY

Only a working Saturn can settle these. Each step adds its own.

- **A. H'8000 without a use:** in types 2-7 a dot with only its top bit set is transparent, also when the
  sprite window takes the bit or TPSDSL is 0. Before this step it was shown as colour 0, by
  [Gate 6's VERIFY I](SS_GATE6.md#decisions-marked-verify).
- **B. A window over the sprite layer hides its shadows** too. The manual says only that the layer
  becomes transparent.
- **C. A screen that uses the sprite window while SPWINEN is 0**, or with a sprite type that has no bit
  for it, sees every dot outside it.
- **D. When window registers act:** the line window's table is read once a line, 32 dots before the
  first dot. The position and control registers act at once, as the others do in
  [Gate 5's VERIFY B](SS_GATE5.md#decisions-marked-verify).
- **E. A line window whose start register is over its end register** is not displayed correctly, says the
  manual. Here the X in those registers is ignored in every case.
- **F. The dot codes with RGB data:** priority mode 3 and mode 2 on an RGB plane are prohibited. Here mode 3 acts as
  mode 0, and no RGB dot matches a code.
- **G. Mosaic areas** count from the picture's top left corner. Windows act on the screen's own dots, so they can cut
  an area. A line inside an area uses the scroll registers as they stand on that line, not on the area's first.
- **H. Vertical cell scroll with reduction:** the manual asks for one read a cycle, so an entry serves the two or four
  cells that a cycle reads. Cells are the plane's, counted from the one at the left edge. The entry is
  added to the line scroll's Y.
- **I. The second and third image's enable** in extended calculation is the screen's bit in `CCCTL` alone, for a sprite
  too. The manual says so for the special modes, not for the sprite's condition. The back screen has no bit,
  so nothing is added to it.
- **J. Rounding** in extended calculation and the blur: the parts are added first, then divided by 4, rounded down.
- **K. The blur next to a transparent dot** or the left edge takes the dot itself for the missing one. The manual says
  only that the result is not correct there.
- **L. The blur in colour RAM modes 1 and 2** does nothing, but its bit still turns off the line colour and the
  extension.
- **M. The precision of the rotation:** every product is kept whole and only the finished X and Y are rounded down to a dot.
  The manual gives the width of each parameter, not of the results between them.
- **N. Which lines read the parameter tables:** every line of the picture, both tables, also while RBG0 is off, so
  `Xst` and `Yst` are right for a plane switched on later. Reading them takes no slot from the CPU here.
- **O. A delta that changes from line to line:** each line adds its own. The manual gives the formula only for a constant one.
- **P. Data in a bank of another kind** is not read, says the manual; the dot is transparent here.
- **Q. Screen over process 1 with a bitmap** is prohibited; it repeats the bitmap here, as process 0.
