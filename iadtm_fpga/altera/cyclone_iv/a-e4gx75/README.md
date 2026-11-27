# A-E4GX V3.0 Cyclone IV GX Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory targets the A-E4GX V3.0 PCI Express development board fitted
with an Intel/Altera Cyclone IV GX EP4CGX75. The current RTL combines a
dual-core MIPS32 system, DDR2, a PCIe Gen1 x4 endpoint and board-status
indicators. Hardware bring-up started 2026-11-27 with a separate stage-1 image
(see **Hardware Bring-Up**). Hardware-specific claims below are separated from features that
are only present in the RTL or generated-IP plan.

## Platform Summary

| Field | Value |
| --- | --- |
| Status | Bring-up image on the board: JTAG, clocks, LEDs, buttons, PCIe Gen1 x4 (BAR0, BAR2 DDR2 window), 1 GiB DDR2 (hand-written controller) and a `mips32_1x1` CPU running firmware loaded by the host |
| Maturity | **Bring-up**: the stage-1 image runs on the board; the full image cannot elaborate (`BUG-024`) |
| Board | A-E4GX V3.0 (silkscreen `A-E4GX V30`) |
| FPGA | Cyclone IV GX `EP4CGX75CF23I7N` |
| Package / speed | 484-ball FBGA (`F23`), industrial grade, speed grade -7 |
| Toolchain | Quartus Prime 18.0 Standard Edition |
| Top level | [`hdl/fpga_top.sv`](hdl/fpga_top.sv) |
| Quartus project | [`syn/fpga_top.qpf`](syn/fpga_top.qpf) |
| Current image | Dual-core MIPS32 SoC with DDR2 and PCIe BAR0 test path |

The board family was sold with EP4CGX30, EP4CGX50 and EP4CGX75 variants. This
project's exact Quartus device is `EP4CGX75CF23I7`; do not reuse the constraints
unchanged for another fitted device.

## FPGA Resources

| Resource | EP4CGX75 capacity |
| --- | ---: |
| Logic elements | 73,920 |
| M9K memory blocks | 462 |
| Embedded memory | 4,257,792 bits |
| 18 x 18 multipliers | 198 |
| High-speed transceiver channels | Up to 8 |

These are device capacities, not current design utilization. Consult the
Quartus compilation reports under `syn/output_files/` after a successful local
build for image-specific use.

## Board Hardware

| Category | Board resource |
| --- | --- |
| Clock sources | Single-ended 3.3 V oscillators: 25 MHz (Y3) on M21 and AA12; Y2 on J10, marked 27 MHz but measured at 100 MHz; an empty "USER SEL" site (Y1) on A9. PCIe 100 MHz HCSL reference on M11/N11 |
| Main memory | 64-bit DDR2 SODIMM socket; the retained project configuration describes a 512 MB interface |
| Configuration | Micron `M25P128`, 128 Mbit SPI flash through Active Serial |
| PCI Express | Gen1 x4 edge connector using the Cyclone IV GX hard IP |
| User I/O | Four active-high LEDs (LED4-7: AB3, W4, Y4, AA4), two active-low buttons with 1.8 V pull-ups (K2: AB12, K3: M22) and a reconfiguration button K1 (reloads the image from flash). No UART |
| Expansion | 82 I/O pins from banks 7 and 8, usable as up to 41 LVDS pairs; independent bank-voltage selection |
| Programming | USB-Blaster/JTAG for SRAM configuration; Active Serial for configuration flash |
| Power | PCIe slot power or external 5 V / 12 V DC input |
| Optional variant | Two Marvell 88E1111 Gigabit Ethernet PHYs; not fitted on the documented base-board package |

The 64-bit SODIMM socket was advertised for DDR2-400/533/667/800 modules and
1, 2 or 4 GB capacities. The installed module measures 1 GiB: two ranks of
512 MiB built from 512 Mb x8 parts with four banks (see **Stage 3**). The old
RTL comments and generated-IP interface describe 512 MB, one rank. The SPD
EEPROM is not wired to the FPGA (SDA/SCL only have pull-ups).

## Project Status

### Present in the current source

- Two-core `mips32_1x2` CPU complex
- 64 KiB instruction boot-ROM window
- DDR2 ALTMEMPHY controller and CPU/PCIe arbitration path
- PCIe Gen1 x4 endpoint and a 4 KiB BAR0 scratchpad/loopback path
- UART, GPIO and timer connections through `periph_top` (the board has no UART;
  `syn/fpga_top.qsf` puts UART0 on A6/B6, which belong to the optional
  Ethernet PHY)
- LEDs for DDR2 initialization, PCIe link state and PHY/reset status
- Clock-domain crossing and timing constraints for CPU, DDR2 and PCIe domains

### Generated IP required

The top level instantiates vendor-generated blocks that must exist below
`ip/` before the complete project can compile:

- DDR2 ALTMEMPHY controller
- PCI Express Gen1 x4 hard-IP wrapper
- CPU clock PLL and associated generated files
- Optional `altgx` example design if the disabled SFP path is restored

Generated output is intentionally not treated as portable hand-written RTL.
Regenerate it with settings that match the installed memory, the selected FPGA
and Quartus 18.0.

The shared MIPS32 boot-ROM image is tracked at
`iadtm_ip/units/cpu/mips32_1x2/hdl/boot_rom.hex`; the board top passes its
project-relative path to both ROM instances so Quartus can resolve it from
`syn/`. The generated DDR2 and PCIe IP are not in the repository.
`ip/.gitignore` keeps only the IP
descriptors and also drops the MegaWizard variation files (`ddr2/DDR2.v`,
`pcie/PCI_Express.v`) that hold each core's parameters, so the DDR2 controller
and the PCIe wrapper must be set up again rather than regenerated as they
were; `ddr2/ddr2_controller_phy.xml` still records the ALTMEMPHY PHY settings
(25 MHz reference, 200 MHz memory clock). The PLL (`ip/PLL/AlteraPLL.qsys`)
is generated by Analysis & Synthesis. Until the DDR2 and PCIe IP exists,
elaboration stops on the undefined entities `DDR2` and `PCI_Express`
(`BUG-024`).

### Not active or not yet verified

- Quartus cannot complete the project (`BUG-024`) until the DDR2 and PCIe IP
  is generated (see **Generated IP required**). Fitting and timing (`HW-001`,
  `HW-003`) wait on it.
- The remaining GXB channels are reserved for an optional 3.125 Gbit/s SFP
  design, but the SFP ports and instance are currently commented out.
- The optional dual-Ethernet board variant is described by retained
  schematics; the base kit does not populate those PHYs.
- The full image has not run on the board; only the stage-1 bring-up image has.
- `syn/fpga_top.qsf` drives the DDR2 rank-1 controls: CKE J22, CS_N R22,
  ODT AB16. Per `board_PIN_IO.xls`, rank 0 is CKE AB9, CS_N B22, ODT A22, so a
  single-rank SODIMM would never respond. The other 104 DDR2 pins match the
  vendor sheet.
- DDR2 will use a hand-written controller like the ML505's instead of the
  ALTMEMPHY IP. Cyclone IV has no IODELAY, so read capture is to be tuned with
  PLL dynamic phase shift.
- The repository has legacy Windows PCIe utilities but no maintained Linux
  kernel driver or userspace BAR test program.
- `syn/fpga_top.qsf` selects the 484-ball `F23` device but retains a stale
  `DEVICE_FILTER_PIN_COUNT 672` line. The exact device assignment takes
  precedence; remove or correct that filter during the next constraints pass.

## Current Architecture

```text
                       +--------------------+
                       | 2-core MIPS32 SoC  |
                       +----+----------+----+
                            |          |
                     boot/periph     AHB data
                            |          |
                  +---------+--+   +---v----------------+
                  | ROM, UART, |   | CPU / PCIe DDR arb |
                  | GPIO,timer |   +---------+----------+
                  +------------+             |
                                      Avalon-MM 64-bit
                                             |
                                      +------v-------+
                                      | DDR2 SODIMM  |
                                      +--------------+

    PCIe Gen1 x4 hard IP <--> BAR0 loopback <--> arbiter / DDR path
```

The J10 board clock (marked 27 MHz, measured 100 MHz) feeds the control/CPU clocking path, the 25 MHz input is
the DDR2 PLL reference, and the PCIe block consumes the dedicated 100 MHz
reference. The generated DDR2 PHY and PCIe hard IP create additional clock
domains covered by [`syn/fpga_top.sdc`](syn/fpga_top.sdc).

## Address Map

| Address range | Size | Function | Notes |
| --- | ---: | --- | --- |
| `0x1000_0000` - `0x1000_FFFF` | 64 KiB | CPU peripherals | UART, GPIO, timer and interrupt path through `periph_top` |
| `0x1FC0_0000` - `0x1FC0_FFFF` | 64 KiB | Instruction boot ROM | Initialized from `boot_rom.hex` |
| `0x8000_0000` - `0x8FFF_FFFF` | 256 MiB | CPU-visible DDR2 window | Current CPU decoder window; smaller than the 512 MB physical-interface description |
| `0xFE00_0000` - `0xFE00_0FFF` | 4 KiB | PCIe BAR0 test window | Must match the PCIe IP-wizard BAR0 setting |

The table records the decoder comments in the current RTL. Reconcile the
256 MiB CPU window, 512 MB controller description and actual SODIMM capacity
before extending software beyond the first mapped window.

## Repository Layout

| Path | Purpose |
| --- | --- |
| `hdl/` | Board top level, DDR arbiter, CDC bridge, PCIe BAR0 loopback and the stage-1 bring-up top (`gx75_*`) |
| `hvl/` | Retained testbenches for the top level and DDR arbiter |
| `ip/` | Location for generated Quartus IP |
| `syn/` | Quartus project, constraints and timing setup |
| `bringup/` | Stage-1 bring-up Quartus project (no generated IP) |
| `sw/` | Legacy Windows PCIe driver collateral; `sw/host/` holds the Linux bring-up tools |
| `doc/` | Schematics, pin map, datasheets and protocol references |

## Build and Program

Tool paths are inherited from [`../../../inc/tools.mk`](../../../inc/tools.mk).

```bash
cd iadtm_fpga/altera/cyclone_iv/a-e4gx75
make synth
make fit
make asm
make sta
```

Run the complete compile with:

```bash
make bit
```

After a successful build, program the volatile `.sof` image with:

```bash
make program
```

`make program` uses the `CABLE` Make variable. Override it when the local cable
name differs from the retained default:

```bash
make program CABLE='USB-Blaster [1-1]'
```

Use `jtagconfig` or `quartus_pgm -l` from the active Quartus installation to
list the actual cable name. A report of `Unable to read device chain - JTAG
chain broken` usually points to board power, cable orientation, header contact
or another unpowered device in the chain.

Loading an image drops the PCIe link. `make program` and `make program-bringup`
therefore remove the card from the host first (`make pcie-remove`, slot
`PCIE_BDF`, default `0000:04:00.0`); run `make pcie-rescan` once an image with
PCIe is running. Both need the sudo rule described under **Hardware Bring-Up**.
A host power cycle reloads the image stored in the configuration flash.

## Hardware Bring-Up

Bring-up host: the card sits in PCIe slot 15 (`0000:04:00.0`) with a USB-Blaster
on `USB-Blaster [3-9.2]`. The JTAG chain reads one device, IDCODE `0x028030DD`
(EP4CGX75).

Image stored in flash (vendor demo, as received): PCI ID `1172:e001`, subsystem
`f127:1440`, BARs of 256 MiB, 256 KiB and 256 KiB; it trains Gen1 x4.

Host access for user-space tests: `/etc/sudoers.d/gx75-pcie` allows `lspci`,
`setpci -s 04:00.0` and the slot's `remove`/`reset` plus `/sys/bus/pci/rescan`;
`/etc/udev/rules.d/99-gx75-pcie.rules` gives the user the slot's `config`,
`enable` and `resource*` files.

### Stage 1: clocks, buttons, LEDs

```bash
make bringup
make program-bringup
```

[`hdl/gx75_bringup_top.sv`](hdl/gx75_bringup_top.sv) measures each clock input
against J10 and reports through a virtual JTAG register
([`hdl/gx75_jtag_debug.sv`](hdl/gx75_jtag_debug.sv), same scan protocol as the
ML505's `ml505_jtag_debug`). Results (2026-11-27):

| Item | Result |
| --- | --- |
| J10 (Y2, marked 27 MHz) | 100 MHz by host timing |
| M21, AA12 (Y3) | 24.9998 MHz relative to J10; both pins carry the same oscillator |
| A9 (Y1, USER SEL) | No clock: site not fitted |
| PERST# (K10) | Reads high (deasserted) with the host running |
| LED4, LED5, LED6 | Blink as expected (slow from 25 MHz, fast from J10) |
| LED7 | Lights under JTAG control; off in the stage-1 image (no A9 clock) |
| K2, K3 | Both read low when pressed |

### Stage 2: PCIe Gen1 x4

```bash
make bringup            # also runs `make pcie-ip` when the PCIe system is missing
make program-bringup
make pcie-rescan
sw/host/gx75_pcie.py test
```

[`ip/pcie_avmm/gx75_pcie.tcl`](ip/pcie_avmm/gx75_pcie.tcl) builds a Platform
Designer system around the Avalon-MM IP_Compiler for PCI Express (Cyclone IV GX
hard IP, completer-only), based on Altera's `c4gx_gen1x4` example. BAR0
(64 KiB, 32-bit, non-prefetchable) reaches
[`hdl/gx75_bar0_regs.sv`](hdl/gx75_bar0_regs.sv) through an exported Avalon-MM
bridge: 4 KiB scratch RAM at `0x0000`, ID at `0x1000`
(`0x0002_0000_4758_3735`), core-clock cycle counter at `0x1008`, LTSSM at
`0x1010`, access counters at `0x1018`, and a read/write register at `0x1020`.
[`hdl/gx75_pcie_pll.sv`](hdl/gx75_pcie_pll.sv) makes the 50 MHz calibration/
reconfiguration and 125 MHz fixed clocks from the 25 MHz oscillator;
`ip/pcie_avmm/altgxb_reconfig.v` (from the example) runs offset cancellation.
LED5 shows LTSSM L0 and LED7 blinks from the PCIe core clock.

Results (2026-11-27): the image uses 4,107 LEs and meets timing. The link
trains to L0 and enumerates as `1172:e075` at 2.5 GT/s x4; the core clock
measures 124.7 MHz. `gx75_pcie.py test` passes: ID, scratch-RAM zeros, ones,
address and random patterns, 32-bit and 8-bit partial writes, and the
read/write register, with no errors in the device status.

`sw/host/gx75_jtag.py status` decodes the debug register (clocks, buttons,
LTSSM, lane count, reset and PLL state).

### Stage 3: DDR2 (hand-written controller)

```bash
sw/host/gx75_ddr2.py sweep        # capture-phase sweep; applies the centre
sw/host/gx75_ddr2.py geometry     # rows/columns/banks/ranks by aliasing
sw/host/gx75_ddr2.py memtest 0 32768
```

[`hdl/gx75_ddr2_controller.sv`](hdl/gx75_ddr2_controller.sv) is a port of the
ML505's `ml505_ddr2_controller` (same command timelines and mode registers:
BL4, CL3, WR3, ODT 75 ohm) at 150 MHz, with Cyclone IV DDIO cells, both ranks'
CS#/CKE/ODT, 14 row bits and 8 bank-address bits. Read capture uses a clock
whose phase the host steps (`hdl/gx75_ddr2_pll.sv`, 104 ps steps) and a frozen
16-slot sample history; each byte lane picks its slot. The host drives it
through BAR0 (`0x2000`-`0x2028` control, `0x2100` status window).

Results (2026-11-27):

| Item | Result |
| --- | --- |
| Initialization, refresh | Done; refresh every 6 us |
| Read eye | 28 phase steps (~2.9 ns of the 3.33 ns bit time) on all 8 lanes; centre phase 46, slot 6 |
| Write | Beat 0 was lost on byte lanes 1, 6 and 7 until DQ was driven from the preamble cycle on |
| Installed module | **1 GiB: 2 ranks of 512 MiB**, 512 Mb x8 parts: 14 row bits, 10 column bits, **4 banks** (BA2 is ignored and aliases) |
| Data tests | 32 KiB at the start and end of each rank and 19,999 random beats across both ranks: no errors |

The phase and slots are not stored: after loading the image run
`gx75_ddr2.py sweep` (or `setcal 46 66666666`).

### DDR2 window (BAR2)

BAR2 (256 MiB, 32-bit non-prefetchable) maps DDR2 directly; the BAR0 register
at `0x2030` selects which quarter of the 1 GiB it shows (address bits
[29:28]). [`hdl/gx75_ddr2_port.sv`](hdl/gx75_ddr2_port.sv) carries requests to
the controller's bus port through `dcfifo`s; the bus port uses the module's
1 GiB map: [14:13] bank, [28:15] row, [29] rank (BA2 = 0), one 64-bit beat per
access with byte enables, closed page. The host's bridge window for the slot is
257 MiB, which is why BAR2 is paged rather than 1 GiB.

```bash
sw/host/gx75_ddr2.py pages                     # four pages distinct
sw/host/gx75_ddr2.py window 0x20000000 4194304 # bulk write/read, timed
```

Results (2026-11-27): pages distinct; 1 MiB at the bottom of page 0, 1 MiB at
the top of page 3 and 4 MiB in page 2 read back with no errors (cross-checked
through the operation path). Host throughput with 64-bit CPU accesses: about
6 MB/s each way, set by one PCIe round trip per uncached read; DMA would be
needed for more.

`make pcie-ip` needs Quartus on `PATH` for the transceiver sub-generator
(`qmegawiz`); the Makefile sets it. Without it the generated transceiver PLL
has zero multiply/divide factors and synthesis fails (Error 15898).

### Stage 4: CPU (`mips32_1x1`)

```bash
make -C sw/fw boot app            # boot ROM image (read at synthesis) and the demo program
make bringup program-bringup pcie-rescan
sw/host/gx75_cpu.py status        # firmware signature, DDR2 self-test, loader heartbeat
sw/host/gx75_cpu.py load sw/fw/out/hello.bin
```

A single-core `mips32_1x1` (the ML505's core) runs at 12.5 MHz. CPU physical
map: 128 KiB program RAM at `0x0000_0000` (`gx75_ahb_ram`, both ports), DDR2
at `0x0800_0000` (first 128 MiB, kseg1 `0xA800_0000`) and `0x2000_0000`
(all 1 GiB, through the TLB) via `gx75_ahb_ddr2` and `gx75_ddr2_arb` (shared
with BAR2), a 64-word mailbox at `0x1000_0000` (`gx75_mailbox`, a dual-clock
M9K; host side BAR0 `0x3000`), and the 16 KiB boot ROM at `0x1FC0_0000`. The
board has no UART, so the mailbox is the console. BAR0 `0x2038` holds the CPU
in reset (0) or lets it run (1, the default).

Firmware ([`sw/fw/`](sw/fw/), copied from the ML505 flow, built with
`mips64-linux-gnu-gcc -EL -march=mips32 -mabi=32`): the boot ROM writes a
signature, tests 64 KiB of DDR2, then waits for host commands (DDR2 test over a
region; load and go: copy an image from DDR2 into the program RAM and jump to
`0x8000_0000`). Loaded programs run on the loader's stack in the top 8 KiB of
the program RAM and may return to it. The mailbox layout is in
[`sw/fw/src/gx75.h`](sw/fw/src/gx75.h).

After reset the BAR0 DDR2 configuration holds the measured calibration (phase
46, slot 6), so the firmware uses DDR2 without a host sweep.

Results (2026-11-27): the boot ROM firmware runs (signature, version 1.0) and
its 64 KiB DDR2 test passes; `hello.bin` loaded through BAR2 runs from the
program RAM (signature, Fibonacci numbers, a count to 1,000,000) and returns
to the loader; a 1 MiB CPU DDR2 test passes while the host runs a 4 MiB BAR2
test at the same time. The image uses about 35 k LEs and 2.3 Mbit of block RAM
and meets timing.

Notes:

- Why 12.5 MHz: `coprocessor_1` runs MOV/NEG/ABS/CVT.W.S/CVT.S.W in one cycle,
  and the CVT path is about 58.6 ns on this -7 part. Everything else fits
  25 MHz. Making the two conversions multi-cycle like ADD/SUB/MUL/DIV would
  allow 25 MHz (see `ISSUES.md`).
- The FPU's arithmetic is multi-cycle by design (`FPU_LATENCY` = 25). The SDC
  gives paths through the cells of `u_floating_point` and `u_fp_sqrt` 25
  cycles; Quartus does not keep `coprocessor_1`'s Xilinx-style `KEEP` nets, so
  the constraint names cell outputs with `-compatibility_mode`.
- Without `XILINX_ISE` the CPU uses the configurable adder wrapper (`add.sv`),
  so the project lists it in addition to the ML505's sources.
- Under combined host and CPU traffic the card occasionally logs a correctable
  PCIe error (`CorrErr+` in the device status; the link layer replays the
  packet and no data error was seen). The core has no AER, so the cause is not
  yet known.

### Next stages

1. The second core (`mips32_1x2`) and the CVT timing fix for a 25 MHz CPU.
2. Move `syn/fpga_top` onto these blocks (`BUG-024`, `BUG-058`).
