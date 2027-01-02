# BOOT.BIN: a DDR console from the ZedBoard's own SD slot

| | |
| --- | --- |
| Status | **On the board (2026-12-27): the PS1 (rev 1.30) starts from a card in J12, with no PC.** (The PS1, the Saturn and the TurboDuo moved to the [XC7K325T board](../../qmtech_xc7k325t/README.md) later that day; it has no ARM and needs no `BOOT.BIN`.) The other consoles' files have not been tried on the board. `FEAT-084` |
| Makes | `BOOT.BIN`: a first-stage boot loader (FSBL), a console's bitstream and its DDR files |
| Needs | Vivado 2024.2 (`bootgen` and the FSBL's sources), `arm-none-eabi-gcc` with newlib |

The consoles that keep their memories in the PS DDR (Mega Drive, 32X, Neo Geo, SNES) need the
PS set up by `ps7_init` before the bitstream can use it. `make program` does that over JTAG, after every power-up.
With a `BOOT.BIN` on a card in J12, the ZedBoard's own SD slot, the board does it alone.

Greek's `make boot` also puts in the [Ethernet loader](../net/README.md), a program for the A9 that the FSBL starts at the end (`APP=<elf>`).

There are two SD cards, for two slots:

| Slot | Card | Holds |
| --- | --- | --- |
| J12, on the ZedBoard | FAT32 (or FAT16) | One file, `BOOT.BIN`: the console |
| PmodSD in JA | Raw, written with `dd` | The game (`make sd_image`), as before |

## Make one

```sh
cd ../md        # or s32x, ng, snes
make bit        # if there is no bitstream yet
make boot       # build/boot/BOOT.BIN; BIT=<file> for another bitstream
```

`make boot` puts in the same DDR files as that console's `make program` and takes the same variables (`MD_ROM`, `ROM`,
`NG_CART`). A game card in JA replaces them, as it does after
`make program`. A `BOOT.BIN` made with a game or a BIOS contains it: do not commit or share it.

## How it works

The Zynq's boot ROM reads the FSBL from `BOOT.BIN` into on-chip RAM. The FSBL then does what
[`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) does, in this order:

1. `ps7_init`: clocks, MIO and the DDR.
2. The bitstream, through the DDR at 0010_0000h, into the PL.
3. The DDR files, each to its address. (Over JTAG they go before the bitstream. The FSBL refuses that order, and here it
   makes no difference: every console waits in reset for `FCLK_RESET0_N`.)
4. `ps7_post_config`: the level shifters on and `FCLK_RESET0_N` high. The console starts.
5. Without an ARM program (only Greek has one) the A9 waits for a debugger. The `xsdb` scripts that read the DDR should work as before.

The FSBL is AMD's own, compiled from the sources that Vivado ships, with the `ps7_init.c` from beside the `ps7_init.tcl`
that `make program` uses. This directory only has the build and the checks:

| File | Purpose |
| --- | --- |
| [`Makefile`](Makefile) | Builds the FSBL (`make fsbl`) and a `BOOT.BIN` (`make image`, which `make boot` calls); the checks |
| [`zedboard_boot_image.py`](zedboard_boot_image.py) | Checks the files' addresses and runs `bootgen` |
| [`zedboard_boot_check.py`](zedboard_boot_check.py) | The two checks below |
| [`qemu_pcap.c`](qemu_pcap.c) | For the QEMU check only: takes the place of the step that writes the PL |

The compiler is looked for in `ARM_HOME` (`/NAS/tools/arm-none-eabi/14.2`: Ubuntu's `gcc-arm-none-eabi`,
`binutils-arm-none-eabi`, `libnewlib-arm-none-eabi`, `libnewlib-dev` and `mtools`, unpacked with `dpkg -x`). With the
packages installed, use `ARM_HOME=`.

## Checks without a board

```sh
make ps7_check                                                 # A second
make qemu_check BIT=../md/build/md_zedboard_top/md_zedboard_top.bit   # About ten seconds
```

- `ps7_check`: the FSBL's `ps7_init.c` and the board-proven `ps7_init.tcl` have the same 621 register steps.
- `qemu_check`: the FSBL runs in QEMU's Zynq from a FAT32 card image. It must finish, with the bitstream in the DDR where
  the PCAP is told to read it, every DDR file in place byte for byte, and the PL released. A card without `BOOT.BIN` must
  be refused.

Results, 2026-12-27: both pass, `qemu_check` with random files, with the PS1 image and with the Neo Geo's seven files.

**QEMU does not show** that the boot ROM accepts the file, that the DDR starts, or that the PL is configured: it loads
the FSBL itself and models neither the DDR controller nor the PL. For it, the FSBL is built without the two waits
for the DDR controller, and with `qemu_pcap.c`. Only the board test covers those; the PS1 passed there on 2026-12-27.

## Board test

Use the PS1 at rev 1.30 (its bitstream is proven on the board with `make program`) and a game card that already works.

1. Copy `BOOT.BIN` to a FAT32 card, under exactly that name, in the top directory. Eject it properly.
2. Power off. Set the boot jumpers for the SD card (ZedBoard hardware guide 2.2):

   | Jumper | Setting |
   | --- | --- |
   | JP6 | Shorted |
   | JP7 | GND |
   | JP8 | GND |
   | JP9 | **3V3** |
   | JP10 | **3V3** |
   | JP11 | GND |

   For JTAG, as `make program` wants it, JP9 and JP10 are at GND too.
3. The `BOOT.BIN` card in J12, the game card in the PmodSD in JA. All switches down. No PROG cable needed.
4. Power on. The blue DONE LED (LD12) lights when the bitstream is in. The PS1 then loads its card and starts the game, as
   after `make program`.
5. Power off, wait a few seconds, power on: it must start again.
6. Take the game card out and power-cycle: the cube demo, which is in `BOOT.BIN`, must appear.

If DONE stays dark, connect the UART (J14, 115200 baud, 8N1) and power-cycle. The FSBL prints each step.

| UART | Meaning |
| --- | --- |
| Nothing | The boot ROM found no usable `BOOT.BIN`: jumpers, the card's format, the file's name |
| `PS7_INIT_FAIL`, `DDR_INIT_FAIL` | The PS or DDR set-up |
| `SD_INIT_FAIL` | The FSBL cannot read the card the boot ROM read |
| `PCAP_FPGA_DONE_FAIL` | The PL did not take the bitstream |
| `SUCCESSFUL_HANDOFF` | With Greek's loader: all steps done, and it was started |
| `No Execution Address JTAG handoff` | All steps done: look at the console, not at the boot |

Numbers printed with `%lu` ("Partition Count", "Silicon Version") are nonsense: AMD's `xil_printf` reads them as 64 bits.

`make program` resets the PS, which boots from J12 again if the jumpers say so. Before using it, take that card out or
set the jumpers back to JTAG.
