# NES Background Pipeline Notes (Phase-2)

## 1. Objective

This document defines the implemented Phase-2 background rendering bridge in
`hdl/nes_vga_bg_test.sv` and relates it to the canonical NES PPU model.

The design goal is to move from register-reactive test patterns toward a true
tile fetch data path while keeping resource usage low (it was first written for the
EP4CE6, since removed as a console target) and
keeping synthesis/lint stability.

## 2. Scope and Non-Scope

Implemented:

1. VGA timing generation at 640x480@60.
2. 2x scaled NES viewport mapping (256x240 -> 512x480) centered in VGA.
3. Background pixel reconstruction from:
	- nametable index fetch
	- attribute byte quadrant decode
	- pattern low/high bitplane fetch
	- palette lookup
4. CPU-side PPUDATA writes routed into local CHR/nametable/palette stores.
5. Vblank indicator generation exported to CPU map/NMI path.

Not implemented in this phase:

1. Dot-cycle-accurate PPU fetch state machine.
2. Sprite evaluation/OAM pipeline.
3. Palette emphasis/grayscale semantics.
4. Exact mirroring model and open-bus quirks.

## 3. Timing and Coordinate Spaces

VGA raster counters:

1. Horizontal counter: `r_h in [0, H_TOTAL-1]`.
2. Vertical counter: `r_v in [0, V_TOTAL-1]`.

Visible predicate:

$$
w\_visible = (r\_h < H\_VISIBLE) \land (r\_v < V\_VISIBLE)
$$

NES viewport embedding (2x scale):

1. Horizontal offset: `NES_X_OFF = (640 - 512)/2 = 64`.
2. `w_in_nes_view` is true for `r_h in [64,575]` and `r_v in [0,479]`.
3. Source pixel in viewport:

$$
w\_src\_x = r\_h - NES\_X\_OFF,\quad w\_src\_y = r\_v
$$

Downsample to NES pixel grid:

$$
w\_{nes\_x} = \lfloor w\_{src\_x} / 2 \rfloor,\quad
w\_{nes\_y} = \lfloor w\_{src\_y} / 2 \rfloor
$$

## 4. Scroll and Tile Address Decomposition

Scroll incorporation:

$$
w\_{scroll\_x} = w\_{nes\_x} + PPUSCROLL\_X,\quad
w\_{scroll\_y} = w\_{nes\_y} + PPUSCROLL\_Y
$$

Coarse/fine decomposition:

$$
\begin{aligned}
w\_{coarse\_x} &= w\_{scroll\_x}[8:3], & w\_{fine\_x} &= w\_{scroll\_x}[2:0] \\
w\_{coarse\_y} &= w\_{scroll\_y}[8:3], & w\_{fine\_y} &= w\_{scroll\_y}[2:0]
\end{aligned}
$$

Nametable tile coordinates:

$$
w\_{nt\_x} = w\_{coarse\_x}[4:0],\quad
w\_{nt\_y} = w\_{coarse\_y}[4:0]
$$

Nametable select (phase approximation):

$$
w\_{nt\_sel} = \{w\_{coarse\_y}[5], w\_{coarse\_x}[5]\} \oplus PPUCTRL[1:0]
$$

This creates a practical 2x2 nametable page selection with software-visible
base offset, suitable for staged bring-up.

## 5. Name and Attribute Addressing

Base of selected nametable page:

$$
w\_{nt\_base} = w\_{nt\_sel} \ll 10
$$

Name-table byte address:

$$
w\_{nt\_addr} = w\_{nt\_base} + (w\_{nt\_y} \cdot 32) + w\_{nt\_x}
$$

Attribute table address:

$$
w\_{at\_addr} = w\_{nt\_base} + 0x3C0 + (\lfloor w\_{nt\_y}/4 \rfloor \cdot 8)
+ \lfloor w\_{nt\_x}/4 \rfloor
$$

Quadrant decode (`2x2` tile quadrant inside a `4x4` tile attribute cell):

$$
w\_{attr\_quad} = \{w\_{nt\_y}[1], w\_{nt\_x}[1]\}
$$

Palette high bits are selected from the corresponding 2-bit field inside the
attribute byte.

## 6. Pattern Fetch and Pixel Reconstruction

Tile index from nametable:

$$
tile = NT[w\_{nt\_addr}]
$$

Pattern table selection via `PPUCTRL[4]`:

$$
base\_{chr} = PPUCTRL[4] ? 0x1000 : 0x0000
$$

Bitplane row addresses:

$$
\begin{aligned}
addr\_{lo} &= \{PPUCTRL[4], tile, w\_{fine\_y}\} \\
addr\_{hi} &= \{PPUCTRL[4], tile, 1, w\_{fine\_y}\}
\end{aligned}
$$

Pixel bit extraction (`7 - fine_x`):

$$
pix\_{lo} = CHR[addr\_{lo}][7 - w\_{fine\_x}],\quad
pix\_{hi} = CHR[addr\_{hi}][7 - w\_{fine\_x}]
$$

Pixel color index low bits:

$$
pix = \{pix\_{hi}, pix\_{lo}\}
$$

Palette address:

$$
pal\_addr = (pix == 0) ? 0 : \{attr\_{hi}, pix\}
$$

Output RGB (board is 1 bit/channel): lower 3 bits of palette entry are used.

## 7. CPU Write Routing

On `i_ppu_data_wr`, writes are decoded by PPU address:

1. `$0000-$1FFF` -> CHR store (`r_chr`).
2. `$2000-$2FFF` -> nametable store (`r_nt`).
3. `$3F00-$3F1F` -> palette store (`r_pal`).

This gives immediate software control over tile content, tile map, and palette
selection through normal PPU register programming sequences.

## 8. Vblank Contract

The module exports:

$$
o\_{ppu\_vblank} = (r\_v \ge 480)
$$

This is fed into `nes_cpu_map` and then `nes_ppu_regs` for CPU-side vblank/NMI
behavior in the current staged architecture.

## 9. Fidelity Assessment

Compared to the true NES PPU background path, this phase now matches the
structural dataflow (name/attribute/pattern/palette) but remains non-faithful in
timing details.

Major remaining fidelity gaps:

1. Dot-accurate fetch cadence and shifters.
2. Fine X shifter semantics and fetch pipeline hazards.
3. Vertical increment and coarse/fine Y carry rules.
4. Sprite mixing, priority, and sprite-0 hit.
5. Correct mirroring policy controlled by cartridge mapper.

## 10. Recommended Phase-3 Work

1. Replace combinational direct reads with an 8-dot background fetch sequencer.
2. Add pattern/attribute shift registers with per-dot shift/parallel load.
3. Introduce mapper-driven nametable mirroring policy.
4. Add OAM + sprite evaluation pipeline and final pixel priority resolve.

