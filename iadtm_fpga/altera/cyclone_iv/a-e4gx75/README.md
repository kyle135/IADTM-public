# A-E4GX V3.0 Cyclone IV GX Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory targets the A-E4GX V3.0 PCI Express development board fitted
with an Intel/Altera Cyclone IV GX EP4CGX75. The maintained image (Quartus
project `bringup/gx75_bringup`) runs on the board with a PCIe Gen1 x4 endpoint,
1 GiB of DDR2 on a hand-written controller, and a two-core `mips32_1x2` CPU
(shared 256-byte caches) that runs firmware the host loads. It grew out of a staged bring-up on 2026-11-27 (see
**Hardware Bring-Up**). The earlier design in `syn/` (dual-core `mips32_1x2`
on ALTMEMPHY DDR2 and an Avalon-ST PCIe wrapper) never elaborated and was
retired on 2026-11-27; it remains in the git history before that date.

## Platform Summary

| Field | Value |
| --- | --- |
| Status | On the board: JTAG, clocks, LEDs, buttons, PCIe Gen1 x4 (BAR0 registers, BAR2 DDR2 window), 1 GiB DDR2 and a two-core `mips32_1x2` CPU running host-loaded firmware (both cores; `mips32_1x4` 2026-12-24, `mips32_1x2` 2026-12-25) |
| Maturity | **Hardware verified**, timing closed |
| Board | A-E4GX V3.0 (silkscreen `A-E4GX V30`) |
| FPGA | Cyclone IV GX `EP4CGX75CF23I7N` |
| Package / speed | 484-ball FBGA (`F23`), industrial grade, speed grade -7 |
| Toolchain | Quartus Prime 18.0 Standard Edition; firmware with `mips64-linux-gnu-gcc` |
| Top level | [`hdl/gx75_bringup_top.sv`](hdl/gx75_bringup_top.sv) |
| Quartus project | [`bringup/gx75_bringup.qpf`](bringup/gx75_bringup.qpf) |
| Open items | `HW-030` (correctable PCIe errors), `HW-002` (expansion-header GPIO) |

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
Quartus compilation reports under `bringup/output_files/` after a build;
the current image uses about 65 k LEs (89%) and 2.3 Mbit of block RAM.

## Board Hardware

| Category | Board resource |
| --- | --- |
| Clock sources | Single-ended 3.3 V oscillators: 25 MHz (Y3) on M21 and AA12; Y2 on J10, marked 27 MHz but measured at 100 MHz; an empty "USER SEL" site (Y1) on A9. PCIe 100 MHz HCSL reference on M11/N11 |
| Main memory | 64-bit DDR2 SODIMM socket; the installed module is 1 GiB (two ranks, see below) |
| Configuration | 64 Mbit SPI flash through Active Serial; it reports silicon ID `0x16` and programs as an `EPCS64` (the vendor documents name a Micron `M25P128`) |
| PCI Express | Gen1 x4 edge connector using the Cyclone IV GX hard IP |
| User I/O | Four active-high LEDs (LED4-7: AB3, W4, Y4, AA4), two active-low buttons with 1.8 V pull-ups (K2: AB12, K3: M22) and a reconfiguration button K1 (reloads the image from flash). No UART |
| Expansion | 82 I/O pins from banks 7 and 8, usable as up to 41 LVDS pairs; independent bank-voltage selection |
| Programming | USB-Blaster/JTAG for SRAM configuration; Active Serial for configuration flash |
| Power | PCIe slot power or external 5 V / 12 V DC input |
| Optional variant | Two Marvell 88E1111 Gigabit Ethernet PHYs; not fitted on the documented base-board package |

The 64-bit SODIMM socket was advertised for DDR2-400/533/667/800 modules and
1, 2 or 4 GB capacities. The installed module measures 1 GiB: two ranks of
512 MiB built from 512 Mb x8 parts with four banks (see **Stage 3**). The SPD
EEPROM is not wired to the FPGA (SDA/SCL only have pull-ups).

## Architecture

```text
 25 MHz osc --+--> gx75_pcie_pll --> 50 / 125 MHz (GXB) , 25 MHz CPU clock
              +--> gx75_ddr2_pll --> 150 MHz clk0 / clk270 / stepped capture clock

 PCIe x4 <--> hard IP (gx75_pcie, Avalon-MM) --+-- BAR0 64 KiB --> gx75_bar0_regs
       ^                                       |     registers, scratch RAM, DDR2 control,
       +-- gx75_gxb_analog (offset cancel,     |     CPU run, TX settings, mailbox (host side)
           TX VOD / pre-emphasis)              |
                                               +-- BAR2 256 MiB --> gx75_ddr2_port --+
                                                                                      |
 mips32_1x2 --+-- boot ROM 16 KiB, program RAM 128 KiB (gx75_ahb_ram)                |
 (2 cores,    |   (interrupt controller, IPIs and CORE_RUN inside, 0x1FFE_0000)      |
              +-- mailbox (gx75_mailbox) <--> BAR0 0x3000; word 48 rings hw_irq[0]    |
              +-- gx75_ahb_ddr2 -----------------------------> gx75_ddr2_arb <-------+
                                                                    |
                                                         gx75_ddr2_controller --> SODIMM
```

Every clock domain crossing goes through a FIFO (`dcfifo`), a toggle
handshake, a dual-clock RAM, or a quasi-static register written before its
doorbell; [`bringup/gx75_bringup.sdc`](bringup/gx75_bringup.sdc) declares the
domains asynchronous. A virtual JTAG register
([`hdl/gx75_jtag_debug.sv`](hdl/gx75_jtag_debug.sv)) reports clocks, buttons,
PCIe and DDR2 state without the host.

## Address Maps

Host (PCIe):

| BAR / offset | Function |
| --- | --- |
| BAR0 `0x0000`-`0x0FFF` | 4 KiB scratch RAM |
| BAR0 `0x1000`-`0x1020` | ID `0x0002_0000_4758_3735`, core-clock counter, LTSSM, access counters, read/write register |
| BAR0 `0x2000`-`0x2028` | DDR2 operation, configuration, capture phase, doorbell, state (`0x2028` [3]: the CPU owns calibration; write [16] takes it back) |
| BAR0 `0x2030` | BAR2 page (DDR2 address bits [29:28]), read-only; set through BAR2 `0x0FFF_FFF8` |
| BAR0 `0x2038` | CPU run (0 holds the CPU in reset) |
| BAR0 `0x2040` | Transceiver TX settings: VOD, pre-emphasis, apply / read back (`gx75_gxb.py`) |
| BAR0 `0x2100`-`0x21F8` | DDR2 status window |
| BAR0 `0x3000`-`0x31F8` | Mailbox, 64 words (bits [31:0] of each 64-bit slot) |
| BAR2 | 256 MiB of DDR2, one of four pages; the top 64-bit word (`0x0FFF_FFF8`) is the page register |

CPU (physical; kseg0/kseg1 add `0x8000_0000`/`0xA000_0000`):

| Range | Function |
| --- | --- |
| `0x0000_0000`-`0x0001_FFFF` | Program RAM, 128 KiB (top 8 KiB: boot firmware data and stack) |
| `0x0800_0000`-`0x0FFF_FFFF` | DDR2, first 128 MiB |
| `0x1000_0000`-`0x1000_00FF` | Mailbox; a host write to word 48 rings the doorbell (`hw_irq[0]`), a CPU write there clears it |
| `0x1001_0000`-`0x1001_00FF` | DDR2 calibration registers (`gx75_ddr2_csr`) |
| `0x1FC0_0000`-`0x1FC0_3FFF` | Boot ROM (reset vector) |
| `0x1FFE_0000`-`0x1FFE_00FF` | Inside `mips32_1x2` (`IRQ_CTRL`): per core n at +0x10 n `IRQ_MASK`, `IRQ_STATUS`, `IPI_PENDING`, `IPI_SET`; `START_PC` at +0x80; `CORE_RUN` at +0xC0 (bit 1 lets core 1 run, bit 0 reads 1) |
| `0x2000_0000`-`0x5FFF_FFFF` | DDR2, all 1 GiB (through the TLB) |

## Repository Layout

| Path | Purpose |
| --- | --- |
| `hdl/` | Board RTL (`gx75_*`) |
| `bringup/` | Quartus project, pin assignments and timing constraints |
| `ip/pcie_avmm/` | Script for the PCIe Platform Designer system (`make pcie-ip`); transceiver reconfiguration block `gx75_gxb_reconfig.v` and its clearbox parameters (`make gxb-reconfig`) |
| `hvl/` | Board bench (`make board_check`) and its stand-ins for the vendor IP |
| `sw/fw/` | CPU firmware: boot ROM loader and demo program |
| `sw/host/` | Linux host tools: `gx75_pcie.py`, `gx75_ddr2.py`, `gx75_cpu.py`, `gx75_gxb.py`, `gx75_jtag.py` |
| `sw/` (rest) | Legacy Windows PCIe driver collateral for the vendor image |
| `doc/` | Schematics, pin map, datasheets and protocol references |

## Build and Program

Tool paths are inherited from [`../../../inc/tools.mk`](../../../inc/tools.mk).

```bash
cd iadtm_fpga/altera/cyclone_iv/a-e4gx75
make fw            # boot ROM image and demo program (sw/fw); the image is read at synthesis
make bit           # generates the PCIe system if needed, then synth, fit, asm, sta
make program       # removes the card from the host, loads the .sof over JTAG
make pcie-rescan   # enumerate the card again
sw/host/gx75_cpu.py status
```

The USB-Blaster's name follows its USB port and changes across host reboots,
so the Makefile takes the first cable `jtagconfig` lists. Name one with
`CABLE`:

```bash
make program CABLE='USB-Blaster [1-1]'
```

`jtagconfig` or `quartus_pgm -l` lists the cable names. A report of `Unable to read device chain - JTAG
chain broken` usually points to board power, cable orientation, header contact
or another unpowered device in the chain.

Loading an image drops the PCIe link, so `make program` first removes the card
from the host (`make pcie-remove`, slot `PCIE_BDF`, default `0000:04:00.0`).
Both that and `make pcie-rescan` need the sudo rule described under
**Hardware Bring-Up**. A host power cycle reloads the image stored in the
configuration flash.

### Configuration flash

Since 2026-11-27 the flash holds this image (compressed, about half of the
64 Mbit part), so the card enumerates as `1172:e075` at power-up and the CPU
runs the boot ROM loader with DDR2 at the built-in capture setting (phase 46,
slot 6).

```bash
make flash-backup  # read the flash into bringup/flash_backup.jic (git-ignored)
make flash         # make jic, then write it through the Serial Flash Loader
                   # press K1 (or power-cycle the host), then:
make pcie-rescan
```

Both targets remove the card from the host first, because the Serial Flash
Loader replaces the running image. The vendor demo image read from the flash
before the first write is kept at `bringup/flash_backup.jic` on the bring-up
host; `quartus_pgm --mode=JTAG --operation="ipv;bringup/flash_backup.jic"`
puts it back.

## Board bench

`make board_check` (also `make verilator_all`) runs `hvl/gx75_board_tb.sv` in Verilator
(VER-068): `gx75_bringup_top` built from the Quartus project's source list, running the
board's boot firmware (`sw/fw/boot_rom.hex`), in about 80 s for 73 ms of board time.
`SYNTHESIS` is not defined, so the CPU's simulation checks run. It needs Verilator 5.052,
the repository's pinned version (`VERILATOR_HOME`): Ubuntu 24.04's 5.020 cannot build the
CPU's assertions, so the bench is not in the `unit_bench_gate` workflow. What is not RTL in the
repository is replaced by stand-ins of our own:

| File | Stands for |
| --- | --- |
| `hvl/altera_mf_model.sv` | `altpll` (with the dynamic phase stepping `gx75_ddr2_pll` uses), `altddio_out`, `altddio_bidir`, `dcfifo` (show-ahead; a write while full or a read while empty is reported), `altsyncram` (the mailbox's dual-clock RAM) |
| `hvl/gx75_pcie_model.sv` | the generated PCIe system `gx75_pcie`, as seen from its Avalon-MM BAR bridges (a host-driven master per BAR, pipelined reads), and the ALTGX_RECONFIG block `gx75_gxb_reconfig` (offset cancellation, analog writes and read-back) |
| `../qmtech_ep4cgx150/hvl/sld_virtual_jtag_model.sv` | the virtual JTAG node (idle) |
| `../../../hvl/ddr2_sodimm_model.sv` | the 1 GiB module: two ranks, 14 row bits, 4 banks (BA2 ignored), with JEDEC initialization, bank state, timing and write DQ/DQS checks |

The DDR2 model's read round trip, 6.4 ns, was chosen so that the firmware's calibration
lands where the board's did: it reports phase 46, slot 6 on every lane (the board: phase
45-47, slot 6). Its window is 32 steps (the board's 27-28; the model has no jitter).

The bench checks, in order: the PLLs lock and the link comes up after offset
cancellation; the BAR0 registers (ID, scratch RAM with byte-enable writes and pipelined
reads, the general-purpose register, the unmapped value, the access counters); the
boot firmware (magic, version, calibration done with every lane at one slot, its
64 KiB DDR2 test clean, the loader idle); all four BAR2 pages (both ranks) with
byte-enable writes and pipelined reads, against a shadow copy and against the DRAM
model, which checks the page register and the rank/row/bank/column split; page changes
inside a stream of BAR2 writes that stalls the port, each write landing in the page
current when it was sent, and the page read back through BAR2 behind earlier reads and
through BAR0 `0x2030`, which ignores writes; a CPU DDR2
test issued through the mailbox while the host reads and writes BAR2 (the `HW-030`
traffic); the transceiver settings (VOD 4, pre-emphasis 0 written after the core
leaves reset, a host write and read-back, and the generated values replaced again,
by exactly one write, after a link down); BAR0 and BAR2 after the link down; and CPU run control through BAR0
`0x2038`. `BOARD_TB_ARGS="+OPS=n +SEED=n"` sets the random writes per BAR2 page (default
64) and the seed. The bench also failed, as it should, against six deliberately broken
copies of the design: two bank-address bits swapped in the controller's bus map (only
the DRAM-model check sees it), mailbox writes from the host dropped, the transceiver
settings not rewritten after the core leaves reset, BAR2 byte enables ignored, a page
register read not waiting for earlier BAR2 reads, and the page not applied to requests.

Ordering: the root port model delivers BAR0 and BAR2 requests to the RX master in the
order the host sent them, but BAR0 and BAR2 each have their own Avalon-MM bridge, which
takes requests while `gx75_ddr2_port` is stalling, so that order is lost between the
two BARs. The page register was in BAR0 (`0x2030`) until 5.17; against that design the
bench (G4b) put 12 of 192 BAR2 writes in the next page: the last writes before each page
write, still held in the BAR2 bridge when the page changed. The page register is now
BAR2's top word, in the same request stream as the data, so the order holds by design.
On the board it had passed, the hard IP's own timing evidently covering it.

Not covered: the hard IP, the transceivers and link training (`HW-030`'s receive errors
cannot be reproduced here), the clock meters' windows (0.17 s each), the virtual JTAG
register.

## Hardware Bring-Up

Bring-up host: the card sits in PCIe slot 15 (`0000:04:00.0`) with a USB-Blaster
(`USB-Blaster [3-9.2]`, later `[2-9.2]`). The JTAG chain reads one device, IDCODE `0x028030DD`
(EP4CGX75).

Image stored in flash as received (vendor demo, replaced on 2026-11-27; see
**Configuration flash**): PCI ID `1172:e001`, subsystem
`f127:1440`, BARs of 256 MiB, 256 KiB and 256 KiB; it trains Gen1 x4.

Host access for user-space tests: `/etc/sudoers.d/gx75-pcie` allows `lspci`,
`setpci -s 04:00.0` and the slot's `remove`/`reset` plus `/sys/bus/pci/rescan`;
`/etc/udev/rules.d/99-gx75-pcie.rules` gives the user the slot's `config`,
`enable` and `resource*` files.

### Stage 1: clocks, buttons, LEDs

```bash
make bit program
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
make bit                # also runs `make pcie-ip` when the PCIe system is missing
make program pcie-rescan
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
the transceiver reconfiguration block (then `ip/pcie_avmm/altgxb_reconfig.v`
from the example, now `gx75_gxb_analog`) runs offset cancellation.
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

The boot firmware sweeps the capture phase at every start (see **Stage 4**);
`gx75_ddr2.py sweep` still works from the host and takes control back from
the CPU first.

### DDR2 window (BAR2)

BAR2 (256 MiB, 32-bit non-prefetchable) maps DDR2 directly; the page register
selects which quarter of the 1 GiB it shows (address bits [29:28]). The page
register is BAR2's own top 64-bit word, offset `0x0FFF_FFF8`: a write with byte 0
enabled sets the page from bits [1:0] and a read returns it, and neither reaches
DDR2, so the last 8 bytes of each page are out of the host's reach. Being in BAR2's
request stream, a page change applies to exactly the BAR2 accesses sent after it;
a page read waits for earlier BAR2 reads to return. BAR0 `0x2030` shows the page,
read-only (writes are ignored). Until 5.17 the page register was BAR0 `0x2030`,
which nothing ordered against BAR2. [`hdl/gx75_ddr2_port.sv`](hdl/gx75_ddr2_port.sv) carries requests to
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

On Ubuntu 26.04 the sub-generator does not work: without `libpng12.so.0` it does not start, and with it the PLL
factors are still zero (Quartus 18.0 Standard and Lite alike). There, generate the IP in the Ubuntu 16.04 container
at `/NAS/tools/quartus-container` (`bwrap`, no root), from the top of the repository, then build on the host:

```bash
/NAS/tools/quartus-container/run.sh "$PWD" make -C iadtm_fpga/altera/cyclone_iv/a-e4gx75 pcie-ip
make -C iadtm_fpga/altera/cyclone_iv/a-e4gx75 bit
```

After a failed `make pcie-ip`, delete `ip/pcie_avmm/gx75_pcie` first: it leaves a `.qip`, which `make` takes for a
finished IP. Checked 2026-12-25 (CHANGELOG 8.05): `5551b1d8` built this way with Quartus Prime Lite gives the same size and
worst slacks as the Standard build of 8.04.

### Stage 4: CPU (`mips32_1x1`; two cores since 2026-12-24, below)

```bash
make fw                           # boot ROM image (read at synthesis) and the demo program
make bit program pcie-rescan
sw/host/gx75_cpu.py status        # firmware signature, DDR2 self-test, loader heartbeat
sw/host/gx75_cpu.py load sw/fw/out/hello.bin
```

A single-core `mips32_1x1` (the ML505's core) runs at 25 MHz. CPU physical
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

DDR2 read calibration at boot (firmware 1.1): `gx75_ddr2_csr` gives the CPU
the capture-phase target, the per-lane read slots, the calibration-run doorbell
and the capture history. While the CPU owns them (its `own` bit set and the
host has not written BAR0 `0x2028` [16]), its phase and configuration replace
BAR0's, and run requests from either side start a run. `ddr2_calibrate()` in
[`sw/fw/src/boot.c`](sw/fw/src/boot.c) waits for DDR2 initialization, runs the
calibration burst at all 64 phases, and settles in the middle of the longest
run of phases where every lane reads its four beats at one slot and the slots
stay the same (the rule of `gx75_ddr2.py sweep`). It reports phase, window and
slots in mailbox words 9-11 (`gx75_cpu.py status`); with no usable phase it
gives control back, and BAR0's reset values (phase 46, slot 6) apply. The
burst overwrites DDR2 bytes 0-31.

Results (2026-11-27, firmware 1.1): phase 45, a 27-step window from phase 32,
slot 6 on every lane; a host sweep right after found 28 steps from phase 33,
centre 47. At the CPU's setting 16 MiB and 4 MiB (top page) through BAR2 and
4 MiB by the CPU tested clean.

Results (2026-11-27): the boot ROM firmware runs (signature, version 1.0) and
its 64 KiB DDR2 test passes; `hello.bin` loaded through BAR2 runs from the
program RAM (signature, Fibonacci numbers, a count to 1,000,000) and returns
to the loader; a 1 MiB CPU DDR2 test passes while the host runs a 4 MiB BAR2
test at the same time. The image uses about 35 k LEs and 2.3 Mbit of block RAM
and meets timing.

Notes:

- FP compares are timed as one clock since 2026-12-22: the SDC gives 25 clocks only to
  paths through the FP arithmetic's outputs (`coprocessor_1`'s `FP_KEEP` nets), not to the
  whole `u_floating_point`, which holds the compare too. Rebuilt, not run on the board:
  40,531 LEs (55%), worst setup slack 0.369 ns (PCIe BAR0 read decode), 3.795 ns at the
  CPU clock, hold 0.102 ns.
- 25 MHz since 2026-11-29 (`BUG-060`): the CPU ran at 12.5 MHz while
  `coprocessor_1` did CVT.W.S/CVT.S.W in one cycle (about 58.6 ns on this -7
  part). They are now multi-cycle like ADD.S (`u_fp_convert`, in the SDC's
  FPU multicycle group), and the CPU clock has 4.62 ns of setup slack. The
  faster fit pushed two marginal paths over: `p_cke` in `gx75_ddr2_controller`
  is now one register per rank (`preserve`; merged, it fed CKE pins at opposite
  corners in a half cycle), and with that the default seed closes (worst setup
  slack 0.066 ns, the BAR0 read decode at 125 MHz). On the board: boot
  firmware, DDR2 calibration (phase 45, 27-step window), its 64 KiB test,
  `hello.bin` (count to 1,000,000, back to the loader) and a 4 MiB CPU DDR2
  test, 0 errors.
- The FPU's arithmetic is multi-cycle by design (`FPU_LATENCY` = 25). The SDC
  gives paths through the cells of `u_floating_point` and `u_fp_sqrt` 25
  cycles; Quartus does not keep `coprocessor_1`'s Xilinx-style `KEEP` nets, so
  the constraint names cell outputs with `-compatibility_mode`.
- Without `XILINX_ISE` the CPU uses the configurable adder wrapper (`add.sv`),
  so the project lists it in addition to the ML505's sources.
- Correctable PCIe errors (`HW-030`). The core implements AER (capability at
  `0x800`; correctable status at `0x810`). With the generated transmitter
  settings, host BAR0 reads streamed while the CPU runs its DDR2 test made the
  card log Replay Timer Timeout and REPLAY_NUM Rollover (`0x1100`) in nearly
  every 3 s trial, and the root port (`00:02.2`) logged RxErr, BadTLP and
  BadDLLP: the card's transmitted symbols were corrupted. Either activity alone
  was clean. `gx75_gxb_analog` (ALTGX_RECONFIG with analog controls) lets the
  host set VOD and 1st post-tap pre-emphasis on all four lanes at run time
  (`sw/host/gx75_gxb.py`). On that build, with settings interleaved, VOD 4
  with pre-emphasis 1 (the generated value) failed 6 of 12 and 2 of 8 windows,
  while pre-emphasis 0, 5 and 9 failed none (0 of 12, 0 of 8 each).
  Pre-emphasis codes are sparse: 2-4 encode the same as 0. VOD code 6 drops
  the link. The image now writes VOD 4, pre-emphasis 0 after offset
  cancellation and after every PCIe core reset (a link-down restores the
  generated values), and has shown no error since: 0 of 40, 0 of 48 and 0 of
  130 windows (10 min), and six combined CPU and host DDR2 rounds. On this
  build, though, pre-emphasis 1 no longer brings the errors back either (0 of
  20 windows), so the setting may not be the whole cause.

  It returned after a host reboot (2026-11-28, 2.13 image booted from flash):
  every window fails at every setting (VOD 2-5 x pre-emphasis 0/1/5/9/13), and
  with DDR2 capture phase 43 or 46; host reads alone and an idle link are clean,
  and even light host polling during the CPU DDR2 test logs it. So the
  transmitter settings are not the fix. DDR2 traffic alone is not either: the
  DRAM's drive strength and ODT (EMR 0x0004/0x0006/0x0040/0x0042/0x0000,
  confirmed applied by the read window moving) change nothing, and host-driven
  DDR2 traffic through BAR2 (more operations per second than the CPU test, with
  heavy card TX) is clean. A CPU load generator (`sw/fw/src/stress.c`, loaded
  with `gx75_cpu.py load`) then showed CPU DDR2 word writes fail 4/4 windows
  even at about 1,200 writes/s, while CPU DDR2 reads, mailbox spinning,
  register-only work and program-RAM writes were clean, and host BAR2 writes
  (64-, 32- and 16-bit, so byte-masked too, about 1.6 M/s) were clean. Within
  the next hour it got worse: the mailbox-spin and read modes failed too, and
  the link went down about 11 times in one run (surprise down, completion
  timeouts; recover with `make pcie-remove pcie-rescan`). With the CPU back in
  the loader, idle and host-only reads are still clean. The drift with time
  suggests a marginal or thermal hardware cause (card on slot power only).
  Errors are replayed until the link drops. A fan and a fresh configuration (K1)
  did not help. With the root port's AER status cleared, it logs RxErr, BadTLP,
  BadDLLP and a replay timeout (`0x10c1`) whenever the CPU runs code from
  program RAM, even register-only code, and never with the CPU in the boot-ROM
  idle loop. The program RAM is 2 x 128 M9Ks and each access read a whole copy;
  with power optimization during synthesis and fitting (CHANGELOG 2.23),
  program-RAM code fails 1 to 2 of 8 windows instead of 4 of 4 and the link
  stayed up, but the firmware DDR2 test (run from the boot ROM) still fails 10
  of 10. With 40 windows of 0.5 s per case, every kind of CPU activity shows a
  low rate (program RAM 2-5%, firmware DDR2 test 15%) and only the boot-ROM idle
  loop is clean, so it tracks core switching rather than one bus path. Raising
  the transmit PLL's bandwidth from 680-980 kHz to 1.35-1.97 MHz (CHANGELOG
  2.27) cut the 3 s trigger from 10 of 10 windows to 14 of 20; TX VOD and
  pre-emphasis have no effect, which points to jitter on the transmit PLL rather
  than amplitude.
  External 12 V (2026-12-24, image and firmware from flash, `00010100`; 3 s
  windows of the firmware's 64 KiB DDR2 test with host BAR0 reads). On slot
  power: 7 of 7 windows failed (card `0x1100`, root port `0x10c1`) and the link
  went down in the seventh; host reads alone 0 of 10. With the 12 V plugged in
  while running, the same: 19 of 19, link down in the nineteenth. The card then
  stayed powered (its heartbeat kept counting) through two host reboots, so it
  runs from the 12 V, and after them the errors were milder: 20 of 20 windows
  still failed, but only with the root port's RxErr (`0x0001`): nothing on the
  card, no replays, the link stayed up, no DDR2 test errors. Whether the 12 V
  or the link retraining at the reboot made the change is not known; plugging
  the 12 V in alone changed nothing. In this state the transmitter settings
  matter again (`gx75_gxb.py sweep`, which now counts the root port's status
  too; 1 s windows, errors in 10): pre-emphasis 9 failed 2-7 at VOD 2-5, 0 failed
  3-10, 1 9-10, 5 7-10, 13 3-10. Repeated with 20 windows: VOD 3 / VOD 4 with
  pre-emphasis 0 failed 16 / 15, with 9 failed 5 / 4, with 13 failed 11 / 20.
  So pre-emphasis 9 reduces the errors about four times but does not clear
  them, and the default's rate rose over about 20 minutes (5 of 10 to 15 of 20).
  The image keeps VOD 4, pre-emphasis 0 for now.

  The flash image dates from before the CPU went to 25 MHz (2026-11-29), so
  the runs above were at 12.5 MHz. The same day, images built from `main`
  (`cdf9ce71`) and loaded over JTAG, still on the 12 V, showed no errors at
  all, at either CPU clock:

  | Test (card on 12 V) | Flash image, 12.5 MHz | `main`, 12.5 MHz | `main`, 25 MHz |
  | --- | --- | --- | --- |
  | Firmware DDR2 test with host reads, 3 s windows | 20 of 20 failed | 0 of 20, 0 of 100 | 0 of 100 |
  | `stress.bin` modes 0-5 and 8, 10 x 1 s each, with and without host reads | 0-4 of 10 per mode | 0 | 0 |
  | VOD 4, pre-emphasis 0 / 9, 20 x 1 s | 15 / 4 | 0 / 0 | 0 / 0 (VOD 3 too) |

  So the clock rate is not the cause. What differs from the flash image is
  the build: power-optimized synthesis and fitting (CHANGELOG 2.23), the
  transmit PLL's HIGH bandwidth (2.27), later changes and a new placement,
  and a fresh configuration. In November the 2.27 build still failed 14 of 20
  windows on slot power, so the 12 V together with the newer build is the
  likeliest explanation; not shown. The 25 MHz build meets timing (worst setup
  slack 0.084 ns, hold 0.090 ns, 40,698 LEs). Building needs an X display for
  the transceiver's generator (`xvfb-run -a make bit` on a host without one).
  A one-hour soak of the 25 MHz image the same day (14:13-15:15): 0 of 1,200
  windows of 3 s, 70,771 firmware DDR2 tests with host reads, no DDR2 errors,
  the link up throughout.
  Next: the current image in the flash (the card on 12 V no longer
  reconfigures at a host power cycle). `HW-030` stays open until then.
- The slot select `r_cfg` in `gx75_ddr2_controller` is loaded with `r_t` = 0
  and sampled by the read-capture registers at `r_t` = 22; the SDC gives those
  paths two cycles (the AER build missed them by 72 ps at 150 MHz).

### Two cores, first image (`mips32_1x4`, 2026-12-24)

Replaced on 2026-12-25 by `mips32_1x2` (next section); the figures below are
`mips32_1x4`'s.

```bash
make fw                           # also sw/fw/smp.hex for the board bench
sw/host/gx75_cpu.py smp           # the two-core check (sw/fw/out/smp.bin)
sw/host/gx75_cpu.py core-run 3    # let core 1 run in the boot ROM's park loop
```

The CPU is now `mips32_1x4` with `NUM_CORES = 2` (the GX150's complex), in place of
`mips32_1x1`, on the same buses and map. Each core has 4 KB I- and D-caches; the
D-caches are write-through and kept coherent by snooping the shared data bus, and
uncached (kseg1) accesses go around them, so the firmware's kseg1 view of DDR2, the
mailbox and the calibration block is unchanged. The complex's interrupt and run-control
registers answer at `0x1FFE_0000` inside it. Core 1 has no FPU (`FPU_ENABLE = 4'b0001`),
and the JTAG debug block is left out (virtual JTAG node 0 is `gx75_jtag_debug`).
`mips32_1x4`'s instruction arbiter now takes the core count as a parameter (it was fixed
at four); at four cores it is the same as before.

Firmware 1.2: core 1 starts held in reset (`CORE_RUN_RESET = 4'b0001`). Released, it runs
the boot ROM from the reset vector like core 0, but `crt0_boot.S` sends it, by
EBase.CPUNum, to its own stack and a park loop (`core1_main`) that calls the function
written to mailbox word 42 with word 43 as its argument (state in word 40, heartbeat in
41). `CMD_CORE_RUN` (3) writes `CORE_RUN`. The loader invalidates its I- and D-cache
(`CACHE` 0x00, 0x01) before it jumps into a program it copied, and core 1 before each
call. `sw/fw/src/smp.c` lets core 1 run, and the two cores together add to one counter
with LL/SC (100,000 each) and write alternate words of 64 shared cache lines for 200
passes, each reading the other's words back.

BAR0 reads take one clock more (`gx75_bar0_regs` registers the address and decodes it
in the next clock): with two cores the BAR0 read decode missed 125 MHz by 0.292 ns.

Build (Quartus 18.0, `xvfb-run -a make bit`): 62,978 LEs (85%), 2.43 Mbit of block RAM,
worst setup slack 0.288 ns (PCIe core clock), hold 0.089 ns, CPU clock setup slack
3.563 ns at 25 MHz. Board bench (`make board_check`, new G5b: the two-core check with
64 adds and 3 passes): passes. On the board: the firmware boots (version `00010200`, DDR2
calibration phase 45); `gx75_cpu.py smp` passes 21 of 21 runs (CPUNum 0 and 1, the
counter 200,000 of 200,000, no coherency errors), and core 1 is back in its park loop
after each; the loader's heartbeat is 1.8 times the single core's (code from the
I-cache). The `HW-030` trigger on this image: 0 of 100 windows of 3 s.

### Two cores with `mips32_1x2` (2026-12-25)

The CPU is now `mips32_1x2`, the two-core complex, in place of `mips32_1x4` at two
cores, on the same buses and map. `mips32_1x2` gained a system-bus mode for this
(CHANGELOG 7.76, its README 1.7): `SYSTEM_BUS = 1` leaves out its own boot ROM and
decoder and puts its I- and D-ports on the board's buses; `DCACHE_WRITE_THROUGH = 1`;
`CACHE_LINES = 16`. Both cores share one I-cache and one D-cache (16 lines of 16 bytes,
held in registers), so the D-side needs no snooping. Uncached (kseg1) accesses go around
the caches (`mips32_1x2_uncached_split`), so the firmware's view of the mailbox, the
calibration block and kseg1 DDR2 is unchanged. `CACHE` ops 0x00 and 0x01 (and `SYNCI`)
from either core clear the whole I- or D-cache. Core 1 has no FPU (`FPU_ENABLE = 2'b01`).
`CORE_RUN` (`0x1FFE_00C0`) is now a register in `gx75_bringup_top`: bit 1 lets core 1 run,
and bit 0 reads 1. There is no interrupt controller in the complex.

Firmware 1.2 is unchanged (comments only; `make fw` gives byte-identical images). The host
script's `smp` now clears mailbox word 16 before the load: it could see the last run's
"SMP1" before the new program wrote "SMP0", and read the results as all zeros (3 of the
first 61 runs on this image; never seen with `mips32_1x4`, which starts the program sooner;
CHANGELOG 7.91).

Build (Quartus 18.0, `xvfb-run -a make bit`): 65,428 LEs (89%), 24,061 registers,
2.28 Mbit of block RAM. The two caches take 9,451 LEs (6,749 for the D-cache), since
their lines are registers, not M9Ks. The default fitter seed missed the DDR2 PLL's
150 MHz clock by 0.143 ns (the DDR2 port FIFO to the controller, unchanged logic); the
qsf now sets `SEED 4`, which meets every check: worst setup slack 0.372 ns (PCIe core
clock), DDR2 clk[0] setup 0.391 ns, hold 0.084 ns, CPU clock setup slack 3.369 ns at
25 MHz. Board bench (`make board_check`, including G5b): passes.

On the board (loaded over JTAG; the flash still holds the November image): firmware
`00010200`; `gx75_cpu.py smp` passes 40 of 40 runs after the host fix (CPUNum 0 and 1,
the counter 200,000 of 200,000, no coherency errors). Speed against `mips32_1x4`:

| | `mips32_1x4` | `mips32_1x2` |
| --- | ---: | ---: |
| Loader heartbeat, core 1 held | — | 1.00 M/s |
| Loader heartbeat, core 1 parked | 1.47 M/s | 0.77 M/s |
| Core 1 heartbeat (park loop) | 1.47 M/s | 1.03 M/s |
| `gx75_cpu.py smp`, one run with host overhead | 0.36 s | 0.6-0.77 s |
| `HW-030` trial: CPU DDR2 tests per 3 s window | 59 | 48 |

The cores share the caches and the buses, so they slow each other; `mips32_1x4` gives
each core 4 KB caches of its own. `HW-030` trigger on this image: 0 of 10 idle windows
and 0 of 100 test windows of 3 s; one-hour soak (1,200 windows of 3 s,
CPU DDR2 test and host BAR0 reads): 0 failed, no DDR2 test errors, and `smp` passes 5 of 5
after it.

### Interrupt controller and IPIs (2026-12-25)

```bash
make fw                           # also sw/fw/ipi.hex for the board bench
sw/host/gx75_cpu.py ipi           # IPI ping-pong (sw/fw/out/ipi.bin)
```

`mips32_1x2` now has its interrupt controller (`IRQ_CTRL = 1`, CHANGELOG 7.94):
`mips32_1x4_irq_ctrl` on the complex's shared data bus, answering `0x1FFE_0000`-`0x1FFE_00FF`
itself. Each core has an `IRQ_MASK` for the six `hw_irq` lines (this top drives line 0 from the doorbell, below)
and eight IPI messages: a write to the other core's `IPI_SET` raises its line 4
(Cause.IP6) until it clears `IPI_PENDING`. `CORE_RUN` moves from the top into the
controller at the same address (`CORE_RUN_RESET = 2'b01`), so firmware 1.2 runs unchanged.

`sw/fw/src/ipi.c`: the boot ROM's exception vectors (Status.BEV = 1) only stop the core,
so each core points EBase at the program's own 4 KiB-aligned vectors and clears BEV, then
puts both back at the end for the park loop and the loader. Core 0 sends core 1 one IPI;
each handler clears its messages and answers the other core until core 1 has taken N
(10,000; mailbox word 28 sets it), while both cores count in loops of their own. Board
bench G5c runs it with N = 16: passes, with G5b and the rest of `make board_check`.

Build (Quartus 18.0, `SEED 4` unchanged): 64,968 LEs (88%), 24,159 registers, 2.28 Mbit
of block RAM (460 LEs fewer than the image before it). Every check met: worst setup
slack 0.198 ns (PCIe core clock), DDR2 clk[0] setup 0.203 ns, hold 0.100 ns, CPU clock setup slack 3.394 ns at 25 MHz.

On the board (loaded over JTAG; the flash still holds the November image): firmware
`00010200`, core 1 held in reset after boot (the controller's `CORE_RUN_RESET`), loader
heartbeat 0.77 M/s and core 1's 1.03 M/s once parked, as before. `gx75_cpu.py ipi` passes
5 of 5 runs: 10,000 and 9,999 IPIs taken, messages 0x1 and 0x2, no spurious entries and
nothing left pending; 8,839,778 clocks for 19,999 IPIs, 442 clocks (17.7 us) from one IPI
to the next, handler entry and exit on both cores included. `gx75_cpu.py smp` passes 21 of
21 (`CORE_RUN` now in the controller). `HW-030` trigger: 0 of 10 idle and 0 of 100 test
windows of 3 s (48 CPU DDR2 tests per window); one-hour soak
(1,200 windows of 3 s, CPU DDR2 test and host BAR0 reads, 12:40-13:48): 0 failed, no DDR2
test errors, and `smp` 5 of 5 and `ipi` pass after it.

### Host doorbell (2026-12-26)

```bash
make fw                           # also sw/fw/dbell.hex for the board bench
sw/host/gx75_cpu.py dbell [n]     # n rings (default 1000; sw/fw/out/dbell.bin)
```

The first `hw_irq` source. A host write to mailbox word 48 (BAR0 `0x3180`) stores the word
as usual and rings the doorbell: `gx75_mailbox` toggles a flag on the PCIe core clock, the
CPU side synchronizes it (three flops with no reset, so a CPU reset never makes a ring of its
own) and holds `hw_irq[0]` high until a CPU write to word 48; a ring in the clock of that
write wins. The controller's `IRQ_MASK` picks the cores that see it (Cause.IP2). Rings that
come faster than the CPU clears them merge into one, so the host should wait for an answer.

`sw/fw/src/dbell.c` takes the doorbell on core 0 only (core 1 stays parked), with its own
vectors as `ipi.c` has. The handler reads word 48, writes the value back (the clear), reads
it once more so the clear has landed, and only then echoes the value in word 18; the host
rings the next value once it sees the echo. Board bench G5d rings 8 times: passes, with the
rest of `make board_check`.

Found on the card: the host scripts' `wr()` (`sw/host/gx75_pcie.py`) wrote with
`struct.pack_into`, a memcpy that this host's glibc does as three stores, and the card
counted **3 BAR0 writes per call** (BAR0 `0x1018`). The doorbell then rang three times per
`mb_set`; usually the three merged, but in one run of 1,000 the handler took 1,001. `wr()`
now does one 8-byte store through a `memoryview` (1 write per call, counted the same way);
the BAR0 self-test (`gx75_pcie.py test`) passes. Other BAR0 registers that act on a write
(the DDR2 doorbell at `0x2020`, the transceiver toggles at `0x2040`) may have seen the extra
writes too; which byte enables the three carried was not looked at.

Build (Quartus 18.0 Standard): 65,000 LEs (88%), 24,164 registers. Seed 4 missed the PCIe
core clock by 0.092 ns (paths from BAR0's read address register, logic the doorbell does
not touch); the qsf now sets `SEED 5`, which meets every check: worst setup slack 0.562 ns (DDR2
clk[1]), hold 0.083 ns, CPU clock setup slack 3.810 ns.

On the board (over JTAG): `gx75_cpu.py dbell` passes 10 of 10 runs of 1,000 rings and 3 of
3 runs of 100,000 with the fixed `wr()`, every ring taken once, none spurious or left
pending; from the host's write until it reads the echo, median 5.3-5.8 us (min 4.6 us, max
75 us), BAR0 polling included. `ipi` 5 of 5 (442 clocks per IPI, as before), `smp` 21 of
21, `HW-030` 0 of 10 idle and 0 of 100 test windows. One-hour soak (1,200 windows of 3 s,
CPU DDR2 test and host BAR0 reads, 2026-12-26 08:04-09:07): 0 failed, no DDR2 test errors;
after it `dbell` passes with 1,000 and with 100,000 rings (every ring taken once; median
7.3 us that time), `ipi` 3 of 3 and `smp` 5 of 5.

### Next stages

1. More `hw_irq` sources: timers or GPIO; and the other way, an MSI from the CPU to the
   host.
2. `HW-030`: images built from `main` show no errors on the 12 V (2026-12-24,
   including a one-hour soak); next the current image in the flash. If the
   errors come back, scope 3.3 V, 1.2 V and 2.5 V.
3. GPIO on the expansion header (`HW-002`).
