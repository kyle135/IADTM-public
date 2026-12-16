# Sega Saturn on the ZedBoard

The [Saturn core](../../../../iadtm_ip/units/consoles/ss/README.md) on the ZedBoard, from its Gate 3 step 4
([SS_GATE3.md](../../../../iadtm_ip/units/consoles/ss/doc/SS_GATE3.md)). The ZedBoard is the Saturn's board (decision
D1). The C-bus memories (BIOS, WRAM-L, WRAM-H, backup RAM) are in the Zynq PS's DDR, reached through S_AXI_HP0; the
processing system is used for nothing but its DDR. Both SH-2s, the SCU, SMPC, VDP1, VDP2, SCSP (its registers and the
68000) and the CD block's register face run; there is no picture, sound, pad or disc yet (Gates 5-10).

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-16): the dual test passes on the ZedBoard with the caches on and off (`make read`: SDONE 2, both status words right, no DDR error, `i_ce_sys` at 26.85 MHz). Timing met. `make sim_check` runs `ss_zed_core` in Verilator with the modelled DDR: the dual test (`sw/cpu/dual.S`: both SH-2s, SSHON, MINIT and SINIT, the caches on) passes from the DDR in both clock modes and with DDR jitter, and each clock enable keeps its rate. `make bit` writes the bitstream |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program`; sh-elf GCC for the test program |
| Top level | [`hdl/ss_zedboard_top.sv`](hdl/ss_zedboard_top.sv) (MMCM, PS7, LEDs, EMIO) around [`hdl/ss_zed_core.sv`](hdl/ss_zed_core.sv) (`ss`, `ss_ddr`, the clock enables) and the shared [`../hdl/zedboard_ps7_hp0.sv`](../hdl/zedboard_ps7_hp0.sv) |
| Constraints | [`syn/ss_zedboard.xdc`](syn/ss_zedboard.xdc): two-clock paths inside each SH-2 (D7) |
| Clocks | One MMCM, VCO 100 MHz x 11.375 = 1,137.5 MHz, / 19.875 = 57.2327 MHz, the only fabric clock. Clock enables from phase accumulators: the system clock every other clock in the 352 mode (28.616 MHz for 28.6364) and at 26.8465 MHz in the 320 mode, never on two clocks in a row; the dot clock every fourth of those; the SCSP at 22.5792 MHz, the 68000 at half that, the SMPC at 4 MHz |
| Resources | 22,503 LUTs (42 %), 7,883 registers (7 %), 2 block RAM tiles |
| Timing | Met at 57.23 MHz (2026-12-16): setup slack +0.052 ns, hold +0.032 ns, with the flow's harder directives (`XILINX_IMPL_EXPLORE=1`; the router alone ends just short, the post-route optimisation closes it). The margin is thin. Worst path: the slave's fetch address into `ss_cbus`'s line-fill count (one clock). Two-clock paths (D7, amended): inside each SH-2; into the SH-2s from the registers that stage their inputs on `i_ce_sys` (`ss_cbus`'s answer, the resets, NMI, FTI, IRL, the vector); and from the SH-2s to the devices, `ss_ddr` and `ss_cbus`'s read data (the grant is registered, so a device acts two clocks after an SH-2's outputs change). Getting there: -15.264 ns (the XDC's `foreach` was not accepted, so no two-clock paths), -8.624 (the SMPC's SYSRES straight into the SH-2s), -6.918 (a cell search that matched nothing), -1.910 (`o_req` taking the SH-2's request directly), -1.172 (`hit_sh2`'s MAC, now accumulating a clock later), then met |

## Build and run

```sh
make bit                       # Synthesis, place and route, bitstream (only if timing is met)
make program                   # ps7_init, the dual test into the DDR as the BIOS, the bitstream: xsdb over J17 ("PROG")
make program SS_BIOS=<bios>    # The same with a BIOS image (512 KB, as dumped)
make read                      # The PCs, the status, i_ce_sys's rate, the dual test's result
make sim                       # Verilator: ss_zed_core with a modelled DDR running the dual test
make sim_check                 # sim, then in the 352 mode, with DDR jitter, and the probe's bench
```

`make program` runs the shared [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) with xsdb and the ZedBoard
`ps7_init.tcl` that Vivado ships: it sets up the PS and its DDR, writes the images into the DDR with the Cortex-A9
stopped, then loads the bitstream and releases the PL. Run it again after each power cycle. The boot-mode jumpers
should select JTAG, or the ZedBoard's own SD slot should hold no bootable card.

Without `SS_BIOS` the "BIOS" is the dual test, and WRAM-H starts with its CFG word set (`SS_CACHE=1`, the caches on;
`SS_CACHE=0` off). BIOS images are never stored in the repository.

### The DDR

| Address | Size | Holds |
| --- | --- | --- |
| H'0200_0000 | 512 KB | BIOS (writes dropped) |
| H'0210_0000 | 1 MB | WRAM-L |
| H'0220_0000 | 1 MB | WRAM-H; the dual test's result words at H'0220_0114 (SDONE, STAT_M, STAT_S) |
| H'0230_0000 | 64 KB | Backup RAM (odd bytes) |

Each byte keeps its Saturn address (big-endian), so a dump loads as it is; the A9 sees the longwords byte-swapped.

### What the board shows

| LED | Meaning |
| --- | --- |
| LD0 | The DDR answered with an error or not at all (sticky) |
| LD1 | The PS has released the fabric and the MMCM has locked |
| LD2 | The master SH-2 has left the reset vector (PC past the first 1 KB) |
| LD3 | The slave SH-2 has run (its PC has changed) |
| LD4 | 352-dot mode (CKCHG352) |
| LD7 | Blinks: the clock runs |

BTNC is the console's reset button. `make read` ([`sw/ss_read.tcl`](sw/ss_read.tcl)) reads the PCs and the status
through the PS GPIO's EMIO pins, and the dual test's words from the DDR.

## The HP0 latency probe

A separate bitstream measures the DDR's latency through HP0 at the Saturn's clock, so that the simulation's DDR model
([`ss_axi_ddr_model.sv`](../../../../iadtm_ip/units/consoles/ss/hvl/ss_axi_ddr_model.sv)) can use the board's numbers.

```sh
make probe_bit                 # hdl/ss_hp0_zedboard.sv with hdl/ss_hp0_probe.sv
make probe_program             # ps7_init and the bitstream
make probe_read [PROBE_RUNS=10] # Runs it and prints each latency's min, max and mean (sw/ss_hp0_probe.tcl)
make probe_sim                 # Its bench on the DDR model (also in sim_check)
```

Its results go into `SS_DDR_RLAT` (`rd1`), `SS_DDR_RGAP` (`gap`) and `SS_DDR_WLAT` (`wr`), here and in the core's
Makefile. Measured on the board on 2026-12-16 (20 runs of 256 transactions each, no errors), in fabric clocks:

| Latency | Min | Max | Mean | Set to |
| --- | --- | --- | --- | --- |
| `rd1`: a read's address handshake to its beat | 13 | 27 | 14.15 (247 ns) | `SS_DDR_RLAT` 14 |
| `rd2`: a burst's address handshake to its first beat | 13 | 27 | 14.03 | |
| `gap`: a burst's first beat to its second | 0 | 0 | 0 | `SS_DDR_RGAP` 1 |
| `wr`: a write's later handshake to its response | 8 | 8 | 8 (140 ns) | `SS_DDR_WLAT` 8 |
| `arw`, `aww`: VALID to the address handshake | 0 | 0 | 0 | |

The DDR sends a burst's beats on consecutive clocks; the model's fastest is one clock apart (RGAP 1), one
clock slower per line fill. The rare 27-clock reads (refresh, presumably) are covered by a run at
`SS_DDR_RLAT=27 SS_DDR_JITTER=4`, which passes (26,040 clocks against 22,044 at 14).

## Files

| Path | Purpose |
| --- | --- |
| [`hdl/ss_zed_core.sv`](hdl/ss_zed_core.sv) | `ss`, `ss_ddr` and the clock enables |
| [`hdl/ss_zedboard_top.sv`](hdl/ss_zedboard_top.sv) | MMCM, PS7, LEDs, BTNC, EMIO read-back |
| [`hdl/ss_hp0_probe.sv`](hdl/ss_hp0_probe.sv), [`hdl/ss_hp0_zedboard.sv`](hdl/ss_hp0_zedboard.sv) | The HP0 latency probe and its top |
| [`hvl/ss_zed_core_tb.sv`](hvl/ss_zed_core_tb.sv) | The core with the modelled DDR: the dual test, the AXI protocol, the clock enables' rates |
| [`hvl/ss_hp0_probe_tb.sv`](hvl/ss_hp0_probe_tb.sv) | The probe on the DDR model |
| [`syn/ss_zedboard.xdc`](syn/ss_zedboard.xdc), [`syn/ss_hp0_zedboard.xdc`](syn/ss_hp0_zedboard.xdc) | Constraints |
| [`sw/ss_read.tcl`](sw/ss_read.tcl), [`sw/ss_hp0_probe.tcl`](sw/ss_hp0_probe.tcl) | xsdb read-back |
