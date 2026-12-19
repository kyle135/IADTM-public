# Sega 32X: Gate Definitions

The 32X (`FEAT-095`) is built in Gates 0-8 for the ZedBoard. Each gate names its scope and
what must be true for it to close. What the machine contains, the decisions (D1-D7) and the
memory plan are in [S32X_SCOPE.md](S32X_SCOPE.md).

| Gate | Scope | Closes when | Status |
| --- | --- | --- | --- |
| [0](#gate-0-toolchain-manual-fit) | The SH-2 toolchain, Sega's manual, the fit trial | The SH-2 trace suite passes with the new toolchain, and the trial says go or no-go | Closed 2026-12-19: go |
| [1](#gate-1-the-mega-drives-side) | `md`'s expansion port: decode, the vector ROM, the cartridge windows, DMA and Z80 access, colour and transparency out | A bench covers every new region from all three masters; the 20 Mega Drive benches still pass | Closed 2026-12-19 |
| 2 | `s32x`: both SH-2s, the bus, SDRAM, system registers, communication, interrupts, our boot ROMs | A self-written cartridge starts both SH-2s through the documented handshake and takes every interrupt | Next |
| 3 | The shared cartridge: SH-2 priority, banks, RV; the FIFO and DMA channel 0 | Both CPUs read the ROM under contention without an error; a FIFO transfer of each length arrives whole | |
| 4 | The VDP: three modes, line table, shift, palette, fill, swap | Test screens match a reference renderer pixel for pixel | |
| 5 | Priority mixing; PWM | Every PRI and through-bit case matches; PWM samples match a model | |
| 6 | Whole console in simulation | Our demo, the 240p Test Suite's 32X port and homebrew run | |
| 7 | ZedBoard image | Timing met; the demo runs on the board | |
| 8 | Commercial games | Games from the SD card, each recorded in a compatibility table | |

Run the fit trial again after Gates 2 and 4. "Closed" means that the gate passed its own
checks, not that the part is finished.

## Gate 0: Toolchain, Manual, Fit

The `sh-elf` toolchain was rebuilt (binutils 2.44, GCC 15.3.0, newlib 4.5.0). With it
`sh2_trace` and `sh2_trace_ce` pass 318 of 318 and `sh2_timing` 264 of 264. The trial says
go, with little room: [S32X_SCOPE.md, section 5](S32X_SCOPE.md#5-fit).

## Gate 1: The Mega Drive's Side

**Built.** `md` has an expansion port
([its ports](../../md/doc/MD_HARDWARE.md#the-expansion-port)) that takes `$800000-$9FFFFF`
and `$A15100-$A153FF` from all three masters, and `o_bd`, which marks the pixels where the
backdrop shows. `s32x_md_map` sits between `md` and the cartridge:

| 68000 address | ADEN = 0 | ADEN = 1 |
| --- | --- | --- |
| `$000000-$0000FF` | Cartridge | Vector ROM |
| `$000100-$3FFFFF` | Cartridge | RV = 1: cartridge; RV = 0: nothing |
| `$840000` / `$860000` | Nothing | Frame buffer / overwrite image |
| `$880000-$8FFFFF` | Nothing | RV = 0: the cartridge's first 512 KB; RV = 1: nothing |
| `$900000-$9FFFFF` | Nothing | RV = 0: one of four 1 MB banks; RV = 1: nothing |
| `$A130EC` | "MARS" | "MARS" |
| `$A15100-$A1517F` | System registers | System registers |
| `$A15180` / `$A15200` | Nothing | VDP registers / palette |

The registers, palette and frame buffer are only select, address and data lines here; Gates
2 and 4 put hardware on them. FM, which decides whose they are, comes with them.

**Where the facts come from.** The map, the jump table at `$880200` and RV's effect are in
Sega's manual (3.1 and 4.2), checked against the text of the Internet Archive's scan. These
are not in it:

| Choice | Reason |
| --- | --- |
| "Nothing" reads `$FFFF` | What `md` gives unmapped space. The manual does not say |
| The H-interrupt's vector (`$70-$73`) is also RAM | MAME and PicoDrive both have it. A program needs it while RV hides the jump table. Reset restores the ROM's value |
| Vector 0 reads 0 | A 68000 reset then starts its stack at the top of work RAM |
| The VDP registers and palette need ADEN | As in MAME |
| `$A130F1-$A130FF` reach the cartridge whatever RV is | The manual asks programs to set RV first; it does not say what happens otherwise |

**Checks** (`make verilator_all` and `make questa_all`):

| Bench | Checks |
| --- | --- |
| `s32x_md_map_tb` | 7,268 accesses: every page and edge under all 16 settings of ADEN, RV and the bank, every vector, each ready input, against a reference map |
| `s32x_gate1_tb` | `md` with the adapter and `sw/s32x_gate1.s`, run twice: without waits, then with random ones. Every bus cycle and DMA word is compared with the reference map; each region is read by the 68000, the Z80 and the VDP's DMA, and written by both CPUs where it can be. Code runs from both windows, and the V- and H-interrupts arrive through the vector ROM |
| `md_cpu_map_tb` (in `md`) | The port's two ranges with each enable on and off, 0 to 9 states of wait for reads and writes |
| `md_gate5_tb` to `md_gate7_tb` (in `md`) | `o_bd` at every pixel of the reference screens |

The VDP's DMA does not read `$A130EC`: it reads work RAM from that range, as on `md`
without the adapter. Fourteen faults put into the RTL one at a time were each caught.

**Left for later gates**

- The original vector ROM may hold routines from `$C0` up, after the vectors a program uses
  (PicoDrive makes two, for cartridge bank writes with RV set). The manual describes only
  vectors there. Settle it with the boot ROMs in Gate 2, with a way to load the user's dump.
- The manual's wait states (the cartridge 0-5, the frame buffer 2-4, the palette up to a
  line) come with the hardware behind the port. The port itself adds none.
- A cartridge write never waits; Gate 3's shared cartridge has to accept it at once.
