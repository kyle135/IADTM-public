# Sega 32X: Scope, Decisions and Gates

What was decided when the 32X (`FEAT-095`) was scoped on 2026-12-19: what the machine
contains, what the repository reuses, the decisions, where the memories go, whether it
fits, the gates and the risks. No 32X RTL exists yet. When Gate 1 starts, the gates move to
`S32X_GATES.md` and a `README.md` joins them, as for the other consoles.

Figures marked *estimate* are not measured; builds replace them.

## 1. What the machine contains

The 32X is an adapter in the Mega Drive's cartridge slot. The Mega Drive keeps running: its
68000 starts the 32X, and its picture and sound are mixed with the 32X's. From Sega's 32X
Hardware Manual (section 7):

| Block | What it does | Repository status |
| --- | --- | --- |
| Mega Drive | 68000, Z80, VDP, YM2612, PSG, pads | **Reuse** [`md`](../../md/README.md) (Hardware Verified) |
| Main CPUs | 2 × SH-2 at 23.01 MHz, master and slave, on one bus | **Reuse** [`hit_sh2`](../../../cpu/hit_sh2/README.md); gaps in section 2 |
| SH-2 bus | One common bus; the master has it, the slave asks for it | Adapt the Saturn's `ss_cbus` |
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
| Mega Drive | `md`, `md_cart`, the ZedBoard's SD card, USB pad, codec and DDR cartridge | `md_cpu_map` has no device at `$800000-$9FFFFF` or `$A15100`, and the VDP's DMA reads work RAM from there; `md` gives 4-bit colour with no transparency flag, which the mixer needs |
| SH-2 | `hit_sh2`: the instruction set, cache, INTC, DIVU, FRT, WDT, DMAC with `i_dreq`, auto vectors | The FRT's FTOA output, which the 32X wires to an interrupt pin (Sega's interrupt workaround writes TOCR); the SCI, which links the two SH-2s, is a stub |
| Bus and DDR | `ss_cbus`, `ss_ddr_arb`, `ss_ddr`, and the HP0 latency measured on the board | A write buffer; the cartridge shared between both CPUs, the Z80 and the VDP |
| Checking | `sh2_ref.py` and the trace suite; `md_play` and the MAME frame comparison | A reference renderer for the 32X's picture |

## 3. Decisions

Proposed at scoping (2026-12-19); open until the user confirms them.

| # | Decision | Proposed | Why |
| --- | --- | --- | --- |
| D1 | Board | ZedBoard | The sign-off board for the consoles; the Mega Drive already runs on it |
| D2 | Structure | A new top, `s32x`, around `md`; `md` gains an expansion port that is idle when tied off | The Mega Drive's own build and its 20 benches must not change |
| D3 | Boot ROMs | Our own replacements for all three; the user's dumps can be loaded instead | The originals are Sega's copyright. The manual documents their flow: the cartridge header at `$3C0`, the copy to SDRAM, "M_OK" and "S_OK". Ours skip the check that the cartridge holds Sega's initial program, so our test cartridges need none of Sega's code |
| D4 | SH-2 clocking | The master clock, `i_ce` on 3 of every 7 clocks, 2, 2 and 3 apart | Never two clocks in a row, so the Saturn's two-clock paths (its D7) hold, and nothing crosses clocks. The alternative, a 23.011 MHz clock from the same MMCM, has more slack (section 5) but its closest edges to the master clock are 6.2 ns apart. Decide at Gate 2 |
| D5 | Evidence | Sega's manual, then our own reference models. MAME 0.242 only as a cross-check | It marks its 32X driver "preliminary" |
| D6 | Left out | PAL, 32X CD games, the SEGA TV cartridge, the SCI | Can be added later |
| D7 | Order | Before Saturn Gate 5 | The first games to run on `hit_sh2`, which the Saturn needs too |

## 4. Memory plan (ZedBoard)

| Memory | Where | Why |
| --- | --- | --- |
| Frame buffers, 2 × 128 KB | Block RAM, 64 tiles | One is drawn while the other is shown; the SH-2s write them every 3 to 5 clocks |
| SDRAM, 256 KB | PS DDR | 64 more tiles do not exist. A line read may take 12 SH-2 clocks (521 ns); the DDR's first beat came after 247 ns on the board (mean; 27 clocks, 472 ns, at worst) |
| Cartridge | PS DDR, behind `md_ddr_cart`'s cache | As now; an SH-2 port is added |
| Palette, line buffer, boot ROMs | Block RAM, about 3 tiles | Small |

**Writes are the tight case:** the SDRAM takes a word in 2 SH-2 clocks (87 ns) and the DDR
answers a write in 140 ns, so the SDRAM port needs a write buffer that joins words.

## 5. Fit

**Gate 0's trial says go, with little room.** `syn/s32x_fit.sv` holds what exists already and
the largest new memories: the whole Mega Drive board core, two `hit_sh2` on `ss_cbus`, and
both frame buffers. It was placed and routed out of context on the XC7Z020 (Vivado 2024.2,
2026-12-19), so the board's pins and the PS are not in it.

| Build | LUTs (of 53,200) | Slices (of 13,300) | Block RAM (of 140) | Setup slack at 53.69 MHz |
| --- | --- | --- | --- | --- |
| Mega Drive alone (`make s32x_fit_md`) | 21,622 (41%) | 7,642 (57%) | 67.5 | +0.633 ns |
| Trial (`make s32x_fit`) | 43,662 (82%) | 12,814 (96%) | 131.5 | +0.044 ns |
| Trial, harder directives (`XILINX_IMPL_EXPLORE=1`) | 43,682 (82%) | 12,869 (97%) | 131.5 | +0.464 ns |
| Trial, the SH-2s on their own 23.011 MHz clock (`make s32x_fit_clk`) | 43,642 (82%) | 12,963 (97%) | 131.5 | +0.675 ns; the SH-2s +2.532 ns |

The shipped Mega Drive image, with its pins and the PS, is 22,044 LUTs and +0.473 ns, so the
flow is a fair stand-in. Still to come, as *estimates*:

| Part | LUTs |
| --- | --- |
| 32X VDP | 1,500-2,500 |
| Registers, interrupts, FIFO, PWM, mixer | 1,000-1,500 |
| Shared cartridge, SDRAM port, write buffer, `md`'s expansion port | 1,500-2,500 |
| **Whole console** | **47,700-50,200 (90-94%)** |

Run the trial again after Gates 2 and 4 with the real logic in it. Savings, in order:

1. The SH-2 caches in block RAM: about 1,000 LUTs a core (the Saturn's estimate). The tiles
   come from the cartridge's battery RAM (64 to 32 KB frees 8) or its DDR cache (64 to 32 KB, 8).
2. A smaller DMAC: 1,564 LUTs a core at the Saturn's checkpoint.
3. For timing, not size: the SH-2s on their own clock (D4). Their paths get 43.5 ns, not 37.2.
   The trial leaves the crossings to the master clock untimed.
4. The QMTECH EP4CGX150.

## 6. Gates

| Gate | Scope | Closes when |
| --- | --- | --- |
| 0 (done 2026-12-19) | The SH-2 toolchain rebuilt (binutils 2.44, GCC 15.3.0, newlib 4.5.0), Sega's manual in hand, the fit trial | The SH-2 trace suite passes with the new toolchain (`sh2_trace` and `sh2_trace_ce` 318 of 318, `sh2_timing` 264 of 264), and the trial says go or no-go (go, section 5) |
| 1 | `md`'s expansion port: decode, the vector ROM, the cartridge windows, DMA and Z80 access, colour and transparency out | A bench covers every new region from all three masters; the 20 Mega Drive benches still pass |
| 2 | `s32x`: both SH-2s, the bus, SDRAM, system registers, communication, interrupts, our boot ROMs | A self-written cartridge starts both SH-2s through the documented handshake and takes every interrupt |
| 3 | The shared cartridge: SH-2 priority, banks, RV; the FIFO and DMA channel 0 | Both CPUs read the ROM under contention without an error; a FIFO transfer of each length arrives whole |
| 4 | The VDP: three modes, line table, shift, palette, fill, swap | Test screens match a reference renderer pixel for pixel |
| 5 | Priority mixing; PWM | Every PRI and through-bit case matches; PWM samples match a model |
| 6 | Whole console in simulation | Our demo, the 240p Test Suite's 32X port and homebrew run |
| 7 | ZedBoard image | Timing met; the demo runs on the board |
| 8 | Commercial games | Games from the SD card, each recorded in a compatibility table |

## 7. Risks

| Risk | Response |
| --- | --- |
| Logic or timing on the XC7Z020 | Section 5; the same trial again after Gates 2 and 4 |
| SDRAM speed in the DDR, with the cartridge on the same port | Measure at Gate 2 with the DDR model at the board's latency; a second HP port if needed |
| `hit_sh2` has never run a game | The trace suite; Gate 6's homebrew before commercial titles |
| Games that race the two SH-2s, or rely on exact wait states | Accept "boots and plays" first |
| 5-bit colour on a 4-bit VGA port | Round or dither at first; a digital video output later |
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
