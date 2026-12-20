# Sega 32X: Scope and Decisions

What was decided when the 32X (`FEAT-095`) was scoped on 2026-12-19: what the machine
contains, what the repository reuses, the decisions, where the memories go, whether it
fits, and the risks. What has been built since is in [S32X_GATES.md](S32X_GATES.md).

Figures marked *estimate* are not measured; builds replace them.

## 1. What the machine contains

The 32X is an adapter in the Mega Drive's cartridge slot. The Mega Drive keeps running: its
68000 starts the 32X, and its picture and sound are mixed with the 32X's. From Sega's 32X
Hardware Manual (section 7):

| Block | What it does | Repository status |
| --- | --- | --- |
| Mega Drive | 68000, Z80, VDP, YM2612, PSG, pads | **Reuse** [`md`](../../md/README.md) (Hardware Verified) |
| Main CPUs | 2 × SH-2 at 23.01 MHz, master and slave, on one bus | **Reuse** [`hit_sh2`](../../../cpu/hit_sh2/README.md); gaps in section 2 |
| SH-2 bus | One common bus; the master has it, the slave asks for it | New: `s32x_bus`, after the Saturn's `ss_cbus` |
| MD interface | Registers at `$A15100`, the vector ROM, the fixed and banked cartridge windows, the frame buffer and palette in 68000 space; "MARS" at `$A130EC` | New |
| Communication | 8 words both sides read and write; the CMD interrupt; a FIFO from the 68000 to SH-2 DMA channel 0 | New |
| Interrupts | VRES (level 14), V (12), H (10), CMD (8), PWM (6), auto-vectored, masked per CPU | New; `hit_sh2` takes them as they are |
| VDP | 320 × 224 from a line table, in packed pixel (8 bits), direct colour (15 bits) or run length; 1-dot shift, fill, 256-colour palette, a priority bit per colour | New, the largest block |
| PWM sound | Two channels, 12 bits, 3-deep FIFOs, a timer interrupt and DMA requests | New |
| Memories | SDRAM 256 KB, two frame buffers of 128 KB, palette 512 bytes, three boot ROMs (68000 256 bytes, master 2 KB, slave 1 KB) | Section 4 |

**Clocks.** The manual gives the SH-2 clock as a third of the 68000's period, so 3/7 of the
master clock: 53.693175 × 3 / 7 = 23.011 MHz. One fabric clock serves everything.

### Memory maps

| SH-2 address | Function | SH-2 wait states |
| --- | --- | --- |
| `0x0000_0000` | Boot ROM | 1 |
| `0x0000_4000` | System registers | 1 |
| `0x0000_4100` | VDP registers | 5 |
| `0x0000_4200` | Palette (words only) | 5, up to a line if the VDP is using it |
| `0x0200_0000` | Cartridge ROM, 4 MB | 6-15 |
| `0x0400_0000` / `0x0402_0000` | Frame buffer / overwrite image (zero bytes are not written) | Read 5-12, write 1-3 |
| `0x0600_0000` | SDRAM, 256 KB | Read: 12 clocks for 8 words, always; write: 2 clocks a word |

| 68000 address, with the 32X on | Function |
| --- | --- |
| `$000000-$0000FF` | Vector ROM, jumping to a table at `$880200` |
| `$840000` / `$860000` | Frame buffer / overwrite image |
| `$880000-$8FFFFF` | The cartridge's first 512 KB |
| `$900000-$9FFFFF` | One of four 1 MB cartridge banks (`$A15104`) |
| `$A130EC` | "MARS" |
| `$A15100-$A153FF` | System registers, VDP registers (`$A15180`), palette (`$A15200`) |

Two bits decide who may use what. **FM** gives the VDP, frame buffer and palette to the
68000 or to the SH-2s. **RV** puts the cartridge back at `$000000` for the Mega Drive VDP's
DMA, and the SH-2s wait for the ROM meanwhile. The Z80 reaches the 32X through its bank window.

## 2. What the repository already has

| Need | Reuse | What is missing |
| --- | --- | --- |
| Mega Drive | `md`, `md_cart`, the ZedBoard's SD card, USB pad, codec and DDR cartridge | At scoping `md_cpu_map` had no device at `$800000-$9FFFFF` or `$A15100`, and `md` no transparency flag for the mixer; Gate 1 added both |
| SH-2 | `hit_sh2`: the instruction set, cache, INTC, DIVU, FRT, WDT, DMAC with `i_dreq`, auto vectors | The FRT's FTOA output, which the 32X wires to an interrupt pin (Sega's interrupt workaround writes TOCR) |
| Bus and DDR | `ss_cbus`, `ss_ddr_arb`, `ss_ddr`, and the HP0 latency measured on the board | A write buffer; the cartridge shared between both CPUs, the Z80 and the VDP |
| Checking | `sh2_ref.py` and the trace suite; `md_play` and the MAME frame comparison | A reference renderer for the 32X's picture |

## 3. Decisions

Proposed at scoping and confirmed by the user, both on 2026-12-19. D4's choice of clock was made
at Gate 2, after the fit trial.

| # | Decision | Choice | Why |
| --- | --- | --- | --- |
| D1 | Board | ZedBoard | The sign-off board for the consoles; the Mega Drive already runs on it |
| D2 | Structure | A new top, `s32x`, around `md`; `md` gains an expansion port that is idle when tied off | The Mega Drive's own build and its 20 benches must not change |
| D3 | Boot ROMs | Our own replacements for all three; the user's dumps can be loaded instead | The originals are Sega's copyright. The manual documents their flow: the cartridge header at `$3C0`, the copy to SDRAM, "M_OK" and "S_OK". Ours skip the check that the cartridge holds Sega's initial program, so our test cartridges need none of Sega's code |
| D4 | SH-2 clocking | The master clock, `i_ce` on 3 of every 7 clocks, 2, 2 and 3 apart | Never two clocks in a row, so the Saturn's two-clock paths (its D7) hold, and nothing crosses clocks. The alternative, a 23.011 MHz clock from the same MMCM, has more slack (section 5), but its closest edges to the master clock are 6.2 ns apart. **Settled at Gate 2:** the real logic meets timing on the master clock, so nothing has to cross clocks |
| D5 | Evidence | Sega's manual, then our own reference models. MAME 0.242 only as a cross-check | It marks its 32X driver "preliminary" |
| D6 | Left out | PAL, 32X CD games, the SEGA TV cartridge | Can be added later. The SCI, first left out, is in since 2026-12-20: `hit_sh2` with `SCI` = 1, the two SH-2s linked TxD to RxD with SCK shared |
| D7 | Order | Before Saturn Gate 5 | The first games to run on `hit_sh2`, which the Saturn needs too |

## 4. Memory plan (ZedBoard)

| Memory | Where | Why |
| --- | --- | --- |
| Frame buffers, 2 × 128 KB | Block RAM, 64 tiles | One is drawn while the other is shown; the SH-2s write them every 3 to 5 clocks |
| SDRAM, 256 KB | PS DDR | 64 more tiles do not exist. A line read may take 12 SH-2 clocks (521 ns); the DDR's first beat came after 247 ns on the board (mean; 27 clocks, 472 ns, at worst) |
| Cartridge | PS DDR, behind `md_ddr_cart`'s cache | As now; an SH-2 port is added |
| Palette, boot ROMs | Block RAM, about 3 tiles | Small |

**Writes are the tight case:** the SDRAM takes a word in 2 SH-2 clocks (87 ns) and the DDR
answers a write in 140 ns, so the SDRAM port needs a write buffer that joins words.

## 5. Fit

**It fits, with little room.** `make s32x_fit` places and routes the Mega Drive's whole board
core with the 32X in the Mega Drive's place (`syn/s32x_fit.sv`). Since Gate 5 that is the whole
console; before Gate 4 stand-ins took the place of the two frame buffers. It is out of context on
the XC7Z020 (Vivado 2024.2), so the board's pins and the PS are not in it.

| Build (2026-12-19) | LUTs (of 53,200) | Slices (of 13,300) | Block RAM (of 140) | Setup slack at 53.69 MHz |
| --- | --- | --- | --- | --- |
| Mega Drive alone (`make s32x_fit_md`) | 21,622 (41%) | 7,642 (57%) | 67.5 | +0.633 ns |
| Gate 0: with two bare SH-2s | 43,662 (82%) | 12,814 (96%) | 131.5 | +0.044 ns |
| Gate 0, the SH-2s on their own 23.011 MHz clock | 43,642 (82%) | 12,963 (97%) | 131.5 | +0.675 ns; the SH-2s +2.532 ns |
| Gate 2: the 32X without its VDP, FIFO, PWM sound and mixer | 44,168 (83%) | 12,834 (97%) | 132.5 | +0.480 ns |
| Gate 4: the 32X without its PWM sound and mixer | 44,785 (84%) | 13,084 (98%) | 133 | +0.134 ns |
| **Gate 5: the whole 32X** | 45,361 (85%) | 13,064 (98%) | 133 | +0.151 ns |
| Gate 6: the same with `s32x_snd`'s fix and `mot_68000` rev 1.40 | 45,274 (85%) | 13,207 (99%) | 133 | +0.397 ns |
| **Gate 7: the ZedBoard image**, with its pins and the PS (2026-12-20) | 45,213 (85%) | 12,956 (97%) | 133 | +0.094 ns |

The FIFO and the VDP together added about 600 LUTs, less than the 1,500 or more estimated for the
VDP alone; the PWM sound and the mixer added 576. Gate 5's longest path goes from an SH-2's
instruction register to its bus's choice of device. The next, Gate 4's longest, goes through the
shared cartridge into the Mega Drive's DDR cache; a register on that request is the first thing
to try if timing fails. The board image's longest goes from an SH-2's instruction register through
the shared cartridge to the battery RAM's write enable.

Gate 2's run also has the Saturn's timing changes to `hit_sh2`. The shipped Mega Drive image,
with its pins and the PS, was 22,044 LUTs and +0.473 ns at the time, so the flow is a fair
stand-in.

The slices are nearly all in use, so timing will vary from run to run. Savings, in order:

1. The SH-2 caches in block RAM: about 1,000 LUTs a core (the Saturn's estimate). The tiles
   come from the cartridge's battery RAM (64 to 32 KB frees 8) or its DDR cache (64 to 32 KB, 8).
2. A smaller DMAC: 1,564 LUTs a core at the Saturn's checkpoint.
3. For timing, not size: the SH-2s on their own clock (D4). Their paths get 43.5 ns, not 37.2.
   Gate 0's trial left the crossings to the master clock untimed.
4. The QMTECH EP4CGX150.

## 6. Gates

Moved to [S32X_GATES.md](S32X_GATES.md) when Gate 1 started.

## 7. Risks

| Risk | Response |
| --- | --- |
| Logic or timing on the XC7Z020 | Section 5: the whole console fits and meets timing with little to spare. So does the board image (Gate 7), by 0.412 ns (2026-12-20) |
| SDRAM speed in the DDR, with the cartridge on the same port | Measured at Gate 2 with the DDR model, the SDRAM alone: a line takes the manual's 12 clocks, or more when it waits for a write ([times](S32X_GATES.md#gate-2-the-sh-2s)). On the board the SDRAM has a port of its own (Gate 7); not yet measured there |
| `hit_sh2` has run homebrew (Gate 6) and one commercial game, `After Burner Complete` (Gate 7) | The trace suite; Gate 8 |
| Games that race the two SH-2s, or rely on exact wait states | Accept "boots and plays" first |
| 5-bit colour on a 4-bit VGA port | The lowest bit is dropped (Gate 7), which keeps the Mega Drive's colours exact; a digital video output later |
| No finished emulator to compare with | Our own reference renderer; captures from a console if one is available |

## 8. References

- Sega, *32X Hardware Manual* (1994) and its Supplements
  [1](https://archive.org/details/32X_Hardware_Manual_Supplement_1_1994_U) and
  [2](https://archive.org/details/32X_Hardware_Manual_Supplement_2_1994_Sega). The scan is at
  the [Internet Archive](https://archive.org/details/32X_Hardware_Manual_1994_Sega); the facts
  here were read from a community
  [transcription](https://github.com/viciious/32XDK/blob/main/docs/32x-hardware-manual.md),
  so each gate checks its registers against the scan
- [Access timing](https://github.com/viciious/32XDK/wiki/SH2-on-the-32X) and
  [bugs and quirks](https://github.com/viciious/32XDK/wiki/Bugs-and-quirks), from the 32XDK wiki
- [`SS_SCOPE.md`](../../ss/doc/SS_SCOPE.md): the Saturn's D7 and the measured DDR latency
- [Console status](../../CATEGORY.md#console-status)
