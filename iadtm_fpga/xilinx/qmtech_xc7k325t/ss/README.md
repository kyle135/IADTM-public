# Sega Saturn on the QMTECH XC7K325T board

The [Saturn core](../../../../iadtm_ip/units/consoles/ss/README.md) on the
[QMTECH XC7K325T board](../README.md). It moved here from the ZedBoard on 2026-12-27, before its discs (Gates 8 and 10)
as decision [D4](../../../../iadtm_ip/units/consoles/ss/doc/SS_SCOPE.md#3-decisions) needs. What was built and measured on the
ZedBoard, up to Gate 9's pads, is in [SS_ZEDBOARD.md](doc/SS_ZEDBOARD.md).

| Field | Value |
| --- | --- |
| Status | **Simulation Verified** on this board; it has not run on it yet. On the ZedBoard the US BIOS ran with its picture, sound and pads (2026-12-26). In simulation the US BIOS passes the disc check and starts a game disc: the licence screen comes and the game's own program runs (Gate 10 step 7, 2027-01-02). The start-up sound and the CD player are silent there, since they need the SCSP's DSP, which is off |
| FPGA | Kintex-7 `XC7K325T-1FFG676C` |
| Top level | [`hdl/ss_qk7_top.sv`](hdl/ss_qk7_top.sv) around [`hdl/ss_qk7_core.sv`](hdl/ss_qk7_core.sv) (`ss`, its memory masters, the clock enables, the pads); image `IMAGE=ss` of the [board's Makefile](../Makefile) |
| Constraints | [`ss_qk7.xdc`](ss_qk7.xdc) (two-clock paths inside each SH-2, D7), with the board's [`console.xdc`](../console.xdc), [`console_scaler.xdc`](../console_scaler.xdc) and [`ddr3_port.xdc`](../ddr3_port.xdc) |
| Clocks | 57.2327 MHz for the console and its three memory ports, as on the ZedBoard. In the 320 mode the system clock's enable comes 427 times in 910 clocks: 26.855 MHz, 0.03 % above the Saturn's, so that a line is exactly 3,640 clocks, which DVI needs |
| Resources and timing | Trial build for the XC7K160T (Vivado 2024.2, 2027-01-02, CHANGELOG 9.76: with Gate 10's disc check, Gate 12's cartridges, the SH-2s' write buffer and their hold during a DMA, without the slave's blanking interrupts): worst setup slack 0.089 ns, hold 0.051 ns; 75,497 LUTs, 39,203 registers, 283.5 block RAMs, 42 DSPs. Not yet built for the XC7K325T ([why](../README.md#vivado)) |

## Build and run

The bitstream is the board's; the test programs, card images and benches are made here.

```sh
make -C .. bit     IMAGE=ss     # Vivado 2026.1 (see ../README.md, "Vivado")
make -C .. program IMAGE=ss     # over the JTAG cable on J1

make sd_card SS_BIOS=<bios>     # build/ss_sd.img: the BIOS, 512 KB as dumped
sudo dd if=build/ss_sd.img of=/dev/sdX bs=1M conv=fsync    # the whole card; check sdX with lsblk first

make load SS_BIOS=<bios>        # the same over JTAG into the running image, no card needed
make read                       # the SH-2s' PCs, the status, the clock's rate, the test's results
```

Without `SS_BIOS` the "BIOS" is a test program, `SS_TEST=dual` (default), `scu`, `devregs`, `vdp1`, `vdp2`, `vdp1b`, `vdp2b` (Gate 8), `pad`, `cart` or
`tone`: the [Makefile](Makefile)'s header says what each does. `make read SS_TEST=...` knows their results. A BIOS is the
user's own and is never stored in the repository; `build/` is not committed.

`CART=1M` or `CART=4M` puts an expansion RAM cartridge in the slot, and `AREA=J`, `T` or `U` (the default) makes it a console for Japan,
Asia NTSC or North America, to go with the BIOS; both for `sd_card` and `load` ([Gate 12](../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE12.md)).

## Connections

| Board | Use |
| --- | --- |
| J11, Sipeed PMOD DVI | Picture: 640 x 480 at 60 Hz, 8 bits a colour. The console's 320 or 352 dots are stretched over the 640; 240 lines fill the height, 224 leave a black band above and below |
| J12, iCESugar PMOD-USBHOST | A controller in either socket, or one for each player ([buttons](doc/SS_ZEDBOARD.md#the-pads)) |
| J13, Digilent PmodSD | The card with the BIOS and backup RAM's file (tag `SATURN`). Leave it in while playing: saves go to it |
| JP5, an I2S DAC module | Sound, 44.093 kHz: [wiring](../README.md#sound-the-i2s-dac-on-jp5) |
| SW2 | Everything starts again, and the card is read again |
| SW3 held | Player 1's Up and Down set the volume, Left and Right the scanlines, Start is the console's reset button |
| LED D2 | The console runs |
| LED D3 | On while the card is read or written: don't switch off then; blinking with nothing to start (no card for the Saturn) or after an error |
| LED D7 | Changes every 32 frames |

## How it works

- **Three memory ports.** Port 0 has the C-bus memories (`ss_ddr` behind `ss_ddr_arb`), port 1 VDP1's (`ss_v1_axi`), port 2
  sound RAM (`ss_smem_axi`). The board's [memory port](../README.md#the-memory-port) got its third one for this
  (`HP2 = 1`). The addresses are the [ZedBoard's](doc/SS_ZEDBOARD.md#the-ddr).
- **Reset without cut bursts.** The memory port does not see the console's reset. [`qk7_axi_guard`](../hdl/qk7_axi_guard.sv)
  on each port lets the started bursts finish before the console is reset, so none of their data reaches the next start.
- **Start.** The DDR3 calibrates, the card's files are written into it, then the console starts. A card without a Saturn
  image leaves it waiting (D3 blinks) until `make load`.
- **Backup RAM.** Its 32 KB are in block RAM (`ss_backup`), read from the card's file at the start and written back 0.6 s
  after the console's last write (`zedboard_sd_save`; [Gate 9](../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE9.md#backup-ram)).
  A new image written to the card has a blank one: read the old one back first with the command `make sd_card` prints, and
  give it with `SAVE=<file>`. A console started by `make load` saves nothing.
- **CD block.** [`ss_qk7_cdcpu`](hdl/ss_qk7_cdcpu.sv), a `mips32_1` with our firmware, finds the disc behind the card's image
  (`make sd_card DISC=<image>`) and reads it into the sector buffer ([`ss_qk7_cdbuf`](hdl/ss_qk7_cdbuf.sv)), which shares port 2 with the
  sound RAM. [`ss_qk7_cdxfer`](hdl/ss_qk7_cdxfer.sv) moves the data between it and the console's data port. After a change of the firmware run `make cdb_fw` ([Gate 10](../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE10.md#step-4-the-processor)).
- **Picture without a frame buffer.** [`ss_vga_doubler`](hdl/ss_vga_doubler.sv) shows each line twice, and
  [`qk7_line_scaler`](../hdl/qk7_line_scaler.sv) moves it to DVI's 25 MHz clock: a doubled line is exactly 795 pixels.

## Benches

| Target | What must hold |
| --- | --- |
| `make sim [SS_TEST=...]` | [`ss_qk7_core_tb`](hvl/ss_qk7_core_tb.sv): the core on a modelled memory runs the test program; the AXI rules on every port; the enables' rates |
| `make top_sim` | [`ss_qk7_tb`](hvl/ss_qk7_tb.sv), the whole image with the card, the memory port and the DVI encoders: the dual test with SW2 pressed inside bursts; and the VDP2 test's first picture, by its CRC and then as decoded from DVI. The CD block finds the disc, or none; and `SS_TEST=cd`: an SH-2 program gives it commands, reads four sectors by DMA, writes one, and reads a file; and `SS_TEST=slblank`: the slave counts its blanking interrupts |
| `make vga_sim`, `probe_sim` | The line doubler; the [latency probe](doc/SS_ZEDBOARD.md#the-hp0-latency-probe), which is now the board's image `IMAGE=probe` |
| `make card_sim` | [`ss_qk7_card_tb`](hvl/ss_qk7_card_tb.sv): the loader, the save writer and the disc reader sharing a modelled card |
| `make cdbuf_sim` | [`ss_qk7_cdbuf_tb`](hvl/ss_qk7_cdbuf_tb.sv): the disc's sectors through the buffer in the DDR3 at 1x and 2x (about three minutes; needs `card_sim`'s card image, which it makes) |
| `make cdfw_sim` | [`ss_qk7_cdcpu_tb`](hvl/ss_qk7_cdcpu_tb.sv): the CD block's firmware on its processor and sector buffer, with our test disc: sectors by CRC, CD audio sample for sample; every command given through CR1-CR4; and the commands of `cdblock_test`. Needs `/NAS/tools/mips-elf` |
| `make disc_check` | Of those, all files of the test disc, read with the file commands, byte for byte |
| `make save_sim` | Backup RAM on a modelled card: four starts of the whole image (`sw/cpu/backup.S`), each checking what the last one left; SW2 with a save waiting; no save after a start over JTAG |
| `make sim_check` | `sim`, `top_sim`, `save_sim`, `card_sim`, `cdbuf_sim`, `cdb_fw_check`, `cdfw_sim`, `vga_sim`, `probe_sim`, then `dual` in the 352 mode and with a jittering memory |

## Board test (not run yet)

1. Gates 1 to 4 of the [board](../README.md#gates) first. Modules as above, all plugged in with the power off.
2. No card. `make -C .. program IMAGE=ss`: D3 blinks, D2 off. `make load`, then `make read`: SDONE 2, both status words
   right, no memory error.
3. `make load SS_TEST=vdp2`, `make read SS_TEST=vdp2`: the four pictures' CRCs. The same with `vdp1`, then Gate 8's
   `vdp2b` (six pictures) and `vdp1b` (four); 640 and 704 dots on the monitor are untested.
4. `SS_TEST=pad` with a controller in J12, `SS_TEST=tone` with the DAC on JP5.
5. A card with the BIOS: power on and program. Its start-up picture and chime, then the language screen; the pad moves in it.
6. SW2 several times: the same start each time.
