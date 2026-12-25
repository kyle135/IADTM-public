# SGI IRIS 4D/70 on the QMTECH EP4CGX150 core board

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md). This is Gate 9 of `FEAT-088`: the board image of the
> [SGI IRIS 4D/70](../../../../../iadtm_ip/units/computer/sgi_iris_4d70/README.md). It runs in simulation
> and meets timing in Quartus; it has never been loaded on a board.

| Field | Value |
| --- | --- |
| Status | **Build-proven and simulated; never run on a board** |
| FPGA | Cyclone IV GX `EP4CGX150DF27I7` |
| Toolchain | Quartus Prime Lite 18.0 |
| Top level | [`hdl/sgi_iris_4d70_top.sv`](hdl/sgi_iris_4d70_top.sv) |
| Clock | 25 MHz, from the [platform's PLL](../hdl/sys_pll.v) |

## What goes where

| The 4D/70's | Here | Needs the I/O board |
| --- | --- | --- |
| RAM, 8 MB with parity | Core board SDRAM (32 MB), through [`sgi_sdram`](hdl/sgi_sdram.sv) | No |
| CPU PROM, 256 KB | FPGA block RAM (256 of the 720 M9K blocks), loaded with the bitstream | No |
| Serial port 0, the console, 9600 8N1 | Core board USB port (CH340) | No |
| Serial port 1 | CP2102 module, CN6 | Yes |
| SCSI disk, ID 1 | microSD module, CN4, through [`sgi_sd_disk`](hdl/sgi_sd_disk.sv) | Yes |
| NVRAM | Block RAM, loaded with the bitstream; changes are lost at power-off | No |
| Graphics, keyboard, sound, Ethernet, VME | Nothing | - |

So the PROM's prompt needs only the bare core board and its USB cable. The I/O board is the
[power carrier](../../../boards/cyclone_iv_ep4cgx150_io_board/README.md); its modules' pins are the
[platform's](../README.md). KEY0 resets the machine and leaves the NVRAM alone. LED 0 is the CPU board's LED 0,
which the PROM drives. LED 1 lights while the disk is busy and blinks at about 6 Hz while a block is being tried
again after an error.

**RAM.** Each word takes four halfwords of the SDRAM: its two halves, each followed by its parity flags,
because the PROM writes bad parity on purpose and checks where it was found. A read takes about 16 clocks, a
write 7.

**Disk.** The card holds a raw image from its first block: no partition table or file system. The controller
uses SPI mode at 6.25 MHz, checks the CRC of everything it reads, and after any error restarts the card and
repeats the block. Up to 2 GB of the card is used. With no card the machine has no disk. The card is looked for
again after it is pulled out.

## Build and run

SGI's PROM is not in this repository, and a bitstream or memory file made with it holds a copy, so everything
goes to `/tmp/sgi_iris_4d70_top` (`WORK`). Do not commit any of it. Where to find the PROM:
[sources](../../../../../iadtm_ip/units/computer/sgi_iris_4d70/doc/sources.md).

```sh
make check                     # sdram_check, disk_check, lint and board_check; no PROM needed
make monitor_check PROM=<256 KB image>   # SGI's PROM to its prompt, with a disk boot
make build PROM=<256 KB image>           # Quartus: map, fit, assemble, timing
make build PROM=<image> NVRAM_SET="--set console=d --set bootmode=m"   # Three power-on tests, not all
make program                   # Over JTAG
```

**First time on a board: follow [BOARD_RUN.md](BOARD_RUN.md)**, step by step, with what to expect and what to do if
it goes wrong. In short: open the core board's USB port at 9600 baud, 8N1, and press KEY0. By simulated clock counts, the
prompt should come after about 5 seconds with the short set of power-on tests, and about 50 with all of them (the
default; an estimate, since this image has only been simulated with the short set). The SCSI tests report no disk without a card.

To make a disk, build an image with the unit's `tools/mkvh.py`, or take an image of a real one, and write it to
the whole card (this erases it): `sudo dd if=disk.img of=/dev/sdX bs=1M conv=fsync`. `make monitor_check` leaves
a small one that boots a test program in `/tmp/sgi_iris_4d70_top/monitor/disk.img`; try it at the prompt with
`boot -f dksc(0,1,8)dkboot`.

## Checks

| Check | What it does |
| --- | --- |
| `sdram_check` | Random traffic with byte writes and parity flags through `sgi_sdram` against the platform's [SDRAM model](../hvl/sdram_model.sv), which checks the chip's timing |
| `disk_check` | `sgi_sd_disk` against a card model, old and new kinds of card, with damaged reads, refused writes and the card pulled out |
| `board_check` | The image, seen only at its pins, runs the unit's own test PROM: the console and the card afterwards must be `ip4sim.py`'s |
| `monitor_check` | The same with SGI's PROM: `help`, `printenv` and a boot from the card |

Results on 2026-12-22: `make check` passes, and `monitor_check` passes with 4D1-2.1 (181 million clocks) and
4D1-3.0 (186 million), 26 blocks read from the card in each.

On 2026-12-25, on `main` at `420b9210`: `lint` and the four checks above pass again (4D1-3.0 shows `>>` after 131 million
clocks, 5.2 seconds). `disk_check` had hung: its bench set a signal twice in one time step, which Verilator 5.052 put in
the wrong order; the bench is mended and now fails if it gets stuck.

Quartus Prime Lite 18.0 at `b1015bb8` (2026-12-25), seed 1, with SGI's 4D1-3.0 PROM; `make check` passes on the same
source. "Before" is the commit before it, without that commit's FPU changes. The slowest path is a different one in each, so the
difference may be placement:

| Item | Result | Before |
| --- | --- | --- |
| Logic elements | 50,346 of 149,760 (34%) | 50,457 |
| M9K blocks | 423 of 720 (59%) | |
| 25 MHz clock, worst setup slack | +7.201 ns (30.49 MHz at the slow 100C corner) | +5.888 ns (29.32 MHz) |
| 25 MHz clock, worst hold slack | +0.137 ns | +0.091 ns |
| SDRAM outputs, worst setup / hold slack | +10.831 ns / +19.871 ns | +10.877 ns / +19.871 ns |
| SDRAM reads, worst setup slack | +8.649 ns | +8.157 ns |
| Constraints | None ignored but unused FP name filters; no unconstrained port or path | The same |

Still open: the prompt on the board, and the microSD card on the board. SDRAM bank pins BA0 and BA1 carry the
platform's "verify" note, which a build cannot settle; the two being swapped would do no harm.

## Revision History

| Rev | Date | Commit | Summary |
| --- | --- | --- | --- |
| 0.1 | 2026-12-22 | `c6299e3` | Created (`FEAT-088` Gate 9): the board top level, the SDRAM and microSD bridges, pins and timing constraints; simulated, not built. |
| 0.5 | 2026-12-25 | `5b1706e0` | Built with Quartus Prime Lite and the corrected FPU: meets 25 MHz. `make check` passes on the same source. |
| 0.4 | 2026-12-25 | `b1015bb8` | The core's FPU changed (`BUG-104`, NaNs and MOV); not built in Quartus since. [BOARD_RUN.md](BOARD_RUN.md) has the licence step. |
| 0.3 | 2026-12-25 | `1d3ca519` | [BOARD_RUN.md](BOARD_RUN.md), the first board run step by step. Every check run again on the current core; `disk_check`'s bench mended. |
| 0.2 | 2026-12-22 | `cef4784` | SGI's PROM reaches its prompt on the simulated image and boots from the card; the Quartus build meets timing. |
