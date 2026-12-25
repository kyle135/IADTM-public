# QMTECH Cyclone IV GX EP4CGX150 Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

This directory targets the QMTECH Cyclone IV GX core board fitted with an
`EP4CGX150DF27I7`. The current image is a quad-core MIPS32 Release 1 SoC with
CP1, a TLB, two SDR SDRAM tiers and APB peripherals. Stock modules connect to
J4/J5 through the passive power carrier documented below.

![fpga_top top-level block diagram — quad-core mips32_1x4 over an AHB-Lite fabric to APB peripherals, dual SDR SDRAM, clocks from one ALTPLL](doc/fpga_top_diagram.png)

*Top-level block diagram of `fpga_top` (vector source: [`doc/fpga_top_diagram.svg`](doc/fpga_top_diagram.svg)).*

---

## Platform Summary

| Field | Value |
| --- | --- |
| Status | Build-proven; physical-board configuration and peripheral bring-up remain incomplete |
| Maturity | Synthesis and fit complete; CPU timing closure and physical bring-up remain open |
| Board | QMTECH EP4CGX150 core board with direct-plug modules and a passive power carrier |
| FPGA | Cyclone IV GX `EP4CGX150DF27I7` |
| Package / speed | 672-ball FBGA (`F27`), industrial grade, speed grade -7 |
| Toolchain | Quartus Prime 18.0 Standard Edition |
| Top level | [`hdl/fpga_top.sv`](hdl/fpga_top.sv) |
| Quartus project | [`syn/fpga_top.qpf`](syn/fpga_top.qpf) |
| Current image | Quad-core MIPS32 Release 1 SoC with dual SDRAM and APB peripherals |

## FPGA Resources

| Resource | Capacity and current fit |
| --- | --- |
| **Device** | Cyclone IV GX EP4CGX150DF27I7 (672-FBGA) |
| **Logic Elements** | 149,760 (82% utilized: 123,513 LEs) |
| **Registers** | 151,755 (25% utilized: 37,772 registers) |
| **18 x 18 multipliers** | 360, equivalent to 720 9-bit elements (13% utilized: 96 9-bit elements) |
| **PLLs** | 8 (13% utilized: 1 used) |
| **M9K memory** | 720 blocks; 6,635,520 bits total (73 M9K blocks, 569,344 memory bits in the fitted design, including both 16 KB boot ROM copies, the I-caches and the D-caches) |
| **Package** | FBGA 672 |

The figures above are from the 2026-11-18 Quartus 18.0 post-fit report (`DCACHE_ENABLE = 0`).

---

## Board Hardware

| Category | Board resource |
| --- | --- |
| Clock source | 50 MHz oscillator; the current PLL generates 100, 50 and 25 MHz domains |
| On-board memory | 32 MB, 16-bit SDR SDRAM |
| Configuration | EPCS-compatible Active Serial device; density still needs physical verification |
| User I/O | Two on-board LEDs and reset key; additional LEDs and buttons are planned on the expansion interface |
| Expansion | J4 and J5 2 x 32 headers with 108 usable 3.3 V single-ended I/O positions in the verified map |
| Programming | USB-Blaster/JTAG; Active Serial support for nonvolatile configuration |
| Plug-in modules | 64 MB Tang SDRAM, Pmod SF3 32 MB NOR, iCESugar microSD and VGA, and CP2102 UART |
| Module power | Carrier-local 3.3 V regulator fed from header VIN; CP2102 is USB-powered |

The active hardware model is the bare core board plus stock modules connected
through a passive power carrier. That carrier is the KiCad project under
[`../../boards/cyclone_iv_ep4cgx150_io_board/`](../../boards/cyclone_iv_ep4cgx150_io_board/README.md):
it mates to J4/J5 and holds the Tang SDRAM, Pmod SF3, iCESugar microSD and VGA,
and CP2102 modules, and makes its own 3.3 V from header VIN. It has a generated
fabrication package but has not been built or fit-checked.

A second image on this hardware, the [SNES](snes/README.md), lives in `snes/`. It uses only the core
board and the VGA module, and has not been run on a board.

A third, the [SGI IRIS 4D/70](sgi_iris_4d70/README.md), lives in `sgi_iris_4d70/`. Its console needs only the
core board; its disk is the I/O board's microSD module. It is simulated and
meets timing in Quartus; it has not been run on a board.

[`nes/`](nes/README.md) and [`sms/`](sms/README.md) hold the NES and SMS board-level simulation
flows (every `nes_*_check`, the NES CI gate, the SMS `verilator_check_all`). They moved here from the
retired Cmod A7 tree on 2026-12-05. Neither console has an EP4CGX150 wrapper yet: the Quartus
projects in their `syn/` directories still target the RZRD EP4CE6.

## Project Status

- **Build:** `make bit` (Quartus 18.0) completes at `main` of 2026-12-25, with the
  D-caches on, the JTAG debug block (`HW-017`) and `mips32_1x4`'s instruction arbiter
  as `ahb_n_to_1_arbiter`. Every corner meets timing: worst setup slack +4.540 ns on
  the 25 MHz CPU clock (Slow 1200mV 100C, Fmax 28.2 MHz), worst hold slack +0.075 ns;
  see **Timing Closure Results**. `sdram_refresh_check`, `stage0_boot_check` and
  `stage0_boot_check_cpu` pass. Not run on the board.
- **JTAG debug (`HW-017`, not yet run on the board):** virtual JTAG node 0 drives
  `mips32_1x4_debug`: memory and register reads and writes on the data bus, a
  per-core hold (core 0 included) and each core's last fetch address, from
  `iadtm_ip/units/cpu/mips32_1x4/host/mips32_1x4_dbg.py`; see **Programming**.
- **CPU and memory:** The RTL contains four MIPS32 cores, 32 MB of on-board
  SDRAM, a 16 KiB boot ROM and a 64 MB Tang SDRAM APB path.
- **Peripherals:** VGA, CP2102 UART, Pmod SF3 SPI NOR, Tang SDRAM and microSD
  controllers are implemented in the current source.
- **Board configuration:** JTAG configuration works with the board on its DC5V
  barrel jack (2026-11-19); on USB power alone the FPGA stays in reset (`HW-004`, closed).
- **Unverified hardware:** microSD card operation, header VIN capacity,
  J4/J5 mechanical spacing and the configuration-flash density still require
  measurement or board testing.

---

## Clock Architecture

**Input:** 50 MHz single-ended oscillator (I_CLK, dedicated clock pin)

**PLL ([`hdl/sys_pll.v`](hdl/sys_pll.v), one `altpll`):**
| Output | Frequency | Formula | Usage |
|--------|-----------|---------|-------|
| clk[0] | 100 MHz | 50 × 2 ÷ 1 | Reset sync (unused) |
| clk[1] | 50 MHz | 50 × 1 ÷ 1 | **SDRAM #2 controller** (via CDC in `apb_sdram`) |
| clk[2] | **25 MHz** | 50 ÷ 2 | **Main logic/CPU/SDRAM** |

**Reset Structure:**
- Three independent 32-stage synchronizer chains for each clock domain
- Input: I_RST_N (KEY0: 4.7 kΩ pull-up, low while pressed), inverted into the PLL's
  active-high `areset`, so pressing KEY0 drops `locked` and resets every domain
- Asynchronous: w_pll_locked → reset synchronizers (set_false_path in SDC)

**Period Budget:**
- Main clock period: **40 ns** @ 25 MHz
- CP0 read mux is registered at the RD/EX boundary; MFC0 keeps its existing pipeline latency
- FPU latency: 25 cycles (parameterized in coprocessor_1.sv)

---

## CPU / Coprocessor Architecture

> **Note:** `fpga_top` instantiates the **quad-core** `mips32_1x4` (NUM_CORES=4) — four of
> the `mips32_1` cores described below, behind shared AHB arbiters (priority CPU0 > CPU1 >
> CPU2 > CPU3). Each core's `icache_4kb` is a passthrough with no storage, so there is no
> instruction cache yet (`FEAT-015`). The per-core microarchitecture follows.

**Core:** mips32_1 (MIPS32 Release 1 compatible)
- **Pipeline:** 5-stage (IF/ID/EX/MEM/WB)
- **Registers:** 32 × 32-bit general-purpose ($0–$31)
- **Clock:** w_clk_25mhz (25 MHz via PLL)

**Coprocessor 0 (CP0) - System Control:**
- EntryHi, EntryLo, Status, Cause, EPC, BadVAddr, etc.
- Read path: registered CP0 output, aligned with the instruction entering EX
- TLB: 32 entries (standard MIPS32 R1)

**Coprocessor 1 (CP1) - Floating Point Unit:**
- **FPR:** 32 × 32-bit floating-point registers
- **Latency:** 25 cycles (FPU_LATENCY = 25 in coprocessor_1.sv:233)
- **Operations:** ADD, SUB, MUL, DIV, SQRT, Compare, format conversions
- **Pipeline stall:** CPU pipeline stalls for 24 cycles after FP instruction issue
- **SDC multi-cycle constraint:** 25 setup / 24 hold (matches FPU_LATENCY), only on paths through the arithmetic's outputs (coprocessor_1's `FP_KEEP` nets); loads, stores, register moves and compares are timed as one clock

---

## Address Map

### Memory Address Map

| Address Range | Contents | Notes |
|---|---|---|
| `0x0000_0000–0x01FF_FFFF` | SDRAM #1 (32 MB) | core board bank 6; CPU main memory (arbiter path) |
| `0x0200_0000–0x05FF_FFFF` | SDRAM #2 (64 MB) | J5 Tang PMOD; CPU main memory, contiguous with SDRAM #1 (`apb_sdram` memory port) |
| `0x1000_0000–0x1000_01FF` | APB peripheral window | 8 × 64 B slots (`PADDR[8:6]`), see table below |
| `0x1FC0_0000–0x1FC0_3FFF` | boot ROM (16 KB) | M9K block RAM; reset vector, **stage-0 loader** |

Decode in `fpga_top` (`SDRAM_ARB`): a data or instruction access that is neither the boot
ROM nor the APB window goes to SDRAM #2 when `A[31:27]` = 0 and `A[26] ^ A[25]` (the 64 MB
at `0x0200_0000`; its halfword address is `{A[26], A[24:1]}`), and to SDRAM #1 otherwise,
as before: SDRAM #1 uses `A[24:1]`, so other addresses, such as `0x0600_0000`, still wrap
into its 32 MB. There is no bus error for them (the cores' AHB ports have no `HRESP`).

MIPS aliases: cached via kseg0 (`0x8000_0000`), uncached via kseg1 (`0xA000_0000`) — the
classic R3000 coherence path (MIPS-I has no `CACHE` instruction). The reset vector is
`0xBFC0_0000` (kseg1 → phys `0x1FC0_0000`).

**Contiguous layout.** SDRAM #2 follows SDRAM #1 in the CPU address space, so a Linux kernel
sees one main-memory span from `0x0`:

```
0x0000_0000 – 0x01FF_FFFF   SDRAM #1 (32 MB, core board)          kernel + low mem
0x0200_0000 – 0x05FF_FFFF   SDRAM #2 (64 MB, J5 dual-particle)    contiguous main RAM
0x1000_0000 – 0x1000_01FF   APB peripheral window (8 slots)
0x1FC0_0000 – ...           boot ROM (block RAM)
```

SDRAM #2 is also still an APB register window (slot 6) on the same controller; the two paths
share it (see **SDRAM #2 as main memory**). Its pins are reached only through that
controller, so a CPU access to `0x0200_0000` first waits for the controller's 200 us
power-up initialization, as the register window does.

**Memory / storage tiers:**
- **Boot ROM:** 16 KB in M9K block RAM — the **first-stage bootloader** (stage-0), baked into
  the bitstream (loaded from EPCS at power-on). There are two copies of the same image, one
  per CPU port: the instruction port fetches stage-0, the data port reads its `.rodata` and
  the `.data` image
- **SDRAM #1:** 256 Mbit (16M × 16-bit) SDR on the core board (bank 6) — main memory; the
  kernel is loaded here and run cached via kseg0 (`0x8000_0000`)
- **SDRAM #2:** Sipeed Tang PMOD **64 MB** dual-particle (2× 256 Mbit ×16, 143 MHz), J5/CONN B — CPU main memory at `0x0200_0000` (through `apb_sdram`'s memory port) and an APB register window via `apb_sdram` at **slot 6**. The **TANG SDRAM V1.1** module uses a **single CS0** and **no CKE** (tied on-module), addressed as dual 256 Mbit ×16 dies (13 row / 9 col / 2 bank + a die-select bit = 64 MB), 143 MHz. Driven by `apb_sdram` → **`sdram_512m16_controller`** (COL=10, A9 = die-select; ported from [LicheeTang25k_SDRAM](https://github.com/ZiyangYE/LicheeTang25k_SDRAM)), which addresses the **full 64 MB**. The controller runs at **50 MHz** (sys_pll c1) via a toggle-handshake **CDC** in `apb_sdram`; the APB register file and the CPU memory port run at 25 MHz
- **SPI-NOR (firmware):** Digilent **Pmod SF3** (32 MB QSPI NOR) on **J4/CONN A** — holds the
  stage-1 loader + Linux kernel/DTB; read by stage-0 via **`apb_spi_nor`** (`apb_spi` master,
  **slot 3**; single-lane SPI out of reset, 1-1-4 / 1-4-4 quad reads and held-CS bursts
  through its QSPI register). Implemented
- **microSD (rootfs):** **iCESugar Pmod-SDCARD** (J5/CONN B) via `apb_sdcard` (4-bit SDIO, slot 7) —
  ext4 root filesystem (implemented; not yet card-validated)

| Tier | Capacity | BW (target) | Latency |
|---|---|---|---|
| Block RAM (M9K) — boot ROM, L1 cache, TCM | ~810 KB | single-cycle | — |
| SDR SDRAM #1 (core board) | 32 MB | ~50–166 MB/s | cached |
| SDR SDRAM #2 (J5) | 64 MB | ~50–166 MB/s | cached |
| microSD (disk) | — | ~12–25 MB/s | block |

**Total main memory: ~96 MB** (32 MB core + 64 MB J5) — comfortable for a minimal MMU Linux.

**Boot flow (first-stage bootloader model):**
1. Reset → `0xBFC0_0000`; the CPU fetches from the boot ROM (stage-0, block RAM from the bitstream).
2. **Stage-0** brings up a console, then copies the Linux kernel (+ optional stage-1 loader) from
   **SPI-NOR (SF3)** via `apb_spi_nor` into **SDRAM #1**.
3. Jump to the image in SDRAM #1 (kseg0 `0x8000_0000`, cached).
4. **Linux** enables MMU/TLB and mounts the ext4 **rootfs on the microSD** (`apb_sdcard`).

> `apb_spi_nor` is implemented at **slot 3** (an `apb_spi` master driving the SF3 NOR,
> single-lane or quad I/O), so step 2 needs no window widening. NOR = firmware/kernel store,
> SD = rootfs (the standard MIPS-Linux split).

**Stage-0 image** ([`sw/`](sw/README.md); `make bit` rebuilds it and copies it into the
boot ROM): linked at `0xBFC0_0000`, little-endian like the core, without PIC or
`$gp`-relative data. All four cores reset into it; `crt0.S` reads `EBase.CPUNum`, parks
cores 1-3 and gives core 0 a stack, `.data` and `.bss` in the top 64 KB of SDRAM #1
(`0xA1FF_0000`, kseg1). The BEV exception vectors (`0xBFC0_0200`, `_0380`, `_0400`) are
spin loops. Peripherals are reached through kseg1 (`0xB000_0000` + window offset).

### Peripheral Address Map

All peripherals on the **d_** port at window 0x1000_0000–0x1000_01FF (**512 bytes / 8 slots**,
64 B each, decoded from `PADDR[8:6]` in `apb_peripherals.sv`). RTL and this table agree.

| Address Range | Peripheral | Slot | Size | Status |
|---|---|---|---|---|
| 0x1000_0000–0x1000_003F | apb_vga (12-bit RGB) | 0 | 64B | Implemented |
| 0x1000_0040–0x1000_007F | *reserved* | 1 | 64B | Free (returns PSLVERR) |
| 0x1000_0080–0x1000_00BF | apb_uart (on-board CH340) | 2 | 64B | Implemented |
| 0x1000_00C0–0x1000_00FF | apb_spi_nor (Pmod SF3 NOR, BIOS) | 3 | 64B | Implemented (`apb_spi` master, single-lane or quad I/O) |
| 0x1000_0100–0x1000_013F | *reserved* | 4 | 64B | Free (returns PSLVERR) |
| 0x1000_0140–0x1000_017F | *reserved* | 5 | 64B | Free (returns PSLVERR) |
| 0x1000_0180–0x1000_01BF | apb_sdram (SDRAM #2 window) | 6 | 64B | Implemented (`sdram_512m16_controller`, full 64 MB, bursts of up to 8 words) |
| 0x1000_01C0–0x1000_01FF | apb_sdcard (disk) | 7 | 64B | Implemented |

Slots **1, 4, 5** are reserved (no peripheral); the cluster terminates them so a stray
access returns `PSLVERR` instead of hanging the bus. **`apb_spi_nor` occupies slot 3** — an `apb_spi` master driving
the Pmod SF3 NOR (J4/CONN A) (SC=8, SA=32 → 4-byte address for the full 32 MB, SD=32, SPI
mode 0, 5 MHz SCLK = PCLK/4), single-lane out of reset and quad I/O through its QSPI
register (see the SPI-NOR flash section below). It reads the firmware/kernel for boot.

---

## Peripheral Set

Functional / hardware description of each peripheral in the address map above (slot numbers
match the table). SDRAM #1 is not listed — it is the CPU main memory on the core board, not
an APB peripheral. Pin/electrical planning details continue in the I/O Daughterboard spec below.

### SDRAM #2 — fast-RAM tier  *(slot 6; the critical block)*
- **Config:** **64 MB** dual-particle SDR SDRAM (2× 256 Mbit 16M×16, 143 MHz) on the I/O board (Sipeed Tang PMOD SDRAM, J5/CONN B), behind an L1 cache in block RAM. Contiguous with SDRAM #1 so Linux sees a single main-memory span.
- **Part class:** 3.3 V SDR SDRAM → **native on a 3.3 V bank, no level shifters**.
- **Pins (~38):** `D[15:0]` (16) + `A[12:0]` (13) + `BA[1:0]` (2) + `CLK`/`CS#`/`RAS#`/`CAS#`/`WE#` (5) + `LDM`/`UDM` (2). One connector (CONN B / banks 3 & 4), contiguous.
- **Clock:** CPU-side interface shares the 25 MHz main clock; the SDRAM controller and pins run at 50 MHz.
- **Controller:** `sdram_512m16_controller` (ROW=13, COL=10, A9 = die-select; ported from https://github.com/ZiyangYE/LicheeTang25k_SDRAM), wrapped by `apb_sdram` in **`apb_peripherals`** (slot 6, `u_apb_sdram`) — full 64 MB.
- **Why it survives headers:** the SDRAM interface runs at 50 MHz, well below the module's 143 MHz rating, so source-synchronous deskew is not needed across the header crossing — this is what makes the 2nd SDRAM header-viable where parallel DDR would not be.

### VGA — iCESugar Pmod-VGA v1.1  *(slot 0)*
- 4 bits/channel R/G/B (4096 colors) + HS/VS. **Active module:** 2× 74HCT245 buffers + an R-2R ladder per channel → DE-15; needs 3V3 (from the carrier).
- Two 2×6 Pmods — **J2 = R/B, J3 = G/HS/VS** — on **CONN A pins 29–52** (J2 = 29–40, J3 = 41–52). Analog output → indifferent to header SI.
- **FPGA I/O pins: 14** (R/G/B ×4 + HS + VS). **Header pins consumed: 24** (two full 2×6).

### UART — on-board CH340 USB UART  *(slot 2)*
- **Since 2026-11-19 the UART data pins use the core board's own CH340** (U7, on the USB-C
  connector marked "USB POWER & USART"; this board revision, not shown in the V01 documents
  in `doc/`): `O_UART_TXD` on **V21** (silkscreen `V21_TX`) and `I_UART_RXD` on **W22**
  (`W22_RX`, weak pull-up). The host sees it as `/dev/ttyUSB0` (`1a86:7523`), 9600 8N1.
  The labels are FPGA-side names: the banner and echo work on the board (2026-11-19).
- The I/O carrier is unchanged: its CP2102 socket stays, but J4 pins 21/23 (C16, A17) are now
  unassigned and free to be repurposed; `O_UART_GND` still drives B15 (J4 pin 25) low.

#### Previous wiring: CP2102 USB-to-TTL module on J4
- **Silicon Labs CP2102** USB↔UART bridge ("STC"-type), a **5-pin single-row module**
  `[3V3, TXD, RXD, GND, +5V]` plugged **directly** onto **one side** of CONN A — the
  odd-numbered row, **pins 19 / 21 / 23 / 25 / 27** (moved up to clear the SF3 2×6 on 7–18).
  USB-powered, so 3V3/+5V are module *outputs*; 3.3 V logic. Every ball it lands on is tracked:

  | Mod pin | Signal | CONN A | Ball | FPGA treatment |
  |--|--|--|--|--|
  | 1 | 3V3 | 19 | C17 | module output → FPGA **unused input** (reserved; do not drive) |
  | 2 | TXD | 21 | C16 | module TX → `I_UART_RXD` (FPGA **input**) |
  | 3 | RXD | 23 | A17 | FPGA TX → module RX: `O_UART_TXD` (FPGA **output**) |
  | 4 | GND | 25 | B15 | `O_UART_GND` = 0 — FPGA **drives low** (shared ground reference) |
  | 5 | +5V | 27 | C15 | **DO NOT INSERT** — 5 V on a 3.3 V ball = damage; ball left unassigned |

- GND *must* be driven low: on a bare header its ball is FPGA I/O (not a GND rail), so that's
  the only shared-ground path. 3V3 sits on an unused input (module self-powers from USB); the
  **+5V pin is physically omitted** (bend it out / don't seat it).
- `apb_uart` is 2-wire (DTR/RTS/CTS n/a; host HW flow control off). Slot 2, 25 MHz APB, 3.3-V LVTTL.
- **Header pins consumed: 5** (one CONN A row) — 2 data + driven GND + reserved 3V3 + no-connect +5V.

### LEDs / buttons
- SoC has `leds[3:0]` + `ckey[3:0]`. `leds[1:0]` use the core board's on-board LEDs; `rst_n` uses core KEY0.
- This board: `leds[3:2]` + `ckey[3:0]`.
- **Pins: 6.**

### SPI-NOR flash (BIOS) — Digilent Pmod SF3  *(slot 3)*
- 32 MB / 256 Mbit QSPI NOR (Micron N25Q256A), 3.3 V. A **12-pin 2×6 Pmod** on **CONN A pins
  7–18** (J1.1 → pin 7, top row = odd pins). Driven by **`apb_spi_nor`** = an `apb_spi` master
  at **slot 3**: SC=8, SA=32 (4-byte address), SD=32, SPI mode 0, 5 MHz SCLK.
- **DQ0–DQ3** (J1.2, J1.3, J1.8, J1.7) are each a tristate driven by the core's lane output
  enables, with the FPGA's weak pull-ups on (QSF), so a lane neither side drives stays high.
  Out of reset the path is single-lane SPI: DQ0 = MOSI, DQ1 = MISO, and DQ2/DQ3 = WP#/HOLD#
  driven high. The QSPI register (`0x1000_00E4`, [`apb_spi` README](../../../../iadtm_ip/units/apb/apb_spi/README.md))
  selects 1-1-4 and 1-4-4 reads, dummy clocks and a held-CS burst. The core releases the
  lanes for the last dummy clock of a quad read and drives them again a cycle after CS
  rises.
- **Quad read for stage-0:** write QSPI with ADR_QUAD and DAT_QUAD (1-4-4) or DAT_QUAD alone
  (1-1-4), CS_HOLD, and DUMMY; write CMD, ADR and PHASE_EN = 3. Then for each word write
  CTRL = 1, poll STATUS until busy is 0, and read RDATA (first byte in `[31:24]`). Clear
  CS_HOLD at the end. Take the command code and its dummy-clock count from the N25Q256A
  datasheet's command set and dummy-cycle configuration: the controller does not decode
  opcodes, and this repository has not checked those values against the part.
- **Read rate at 5 MHz SCLK**, counting SCLK clocks only (software polling adds to each
  word):

  | Read mode | Clocks | 4 KB |
  |-----------|--------|------|
  | Single-lane, one 32-bit word per transaction | 72 per word | ≈ 14.7 ms |
  | Held 1-4-4 burst with 10 dummy clocks | 26 + 8 per word | ≈ 1.6 ms |
- **VCC (J1.6/J1.12) + GND (J1.5/J1.11)** land on balls 13–16 → go to the **carrier 3V3/GND**,
  not FPGA I/O (flash VCC is a supplied input; can't come from a pin). J1.9/J1.10 = NC.
- **FPGA I/O pins: 6** (CS, CLK, DQ0–DQ3). **Header pins consumed: 12** (full 2×6).

### microSD (disk)  *(slot 7)*
- **iCESugar Pmod-SDCARD v1.0:** microSD socket, 4-bit SD mode (~12–25 MB/s @ 25–50 MHz), 47 kΩ pull-ups + 0.1 µF on-module. 3.3 V (from the carrier). **No card-detect** on this module (`i_sd_card_cd` tied present in `fpga_top`).
- A single 2×6 Pmod (J1) on **CONN B pins 49–60**.
- **FPGA I/O pins: 6** (`clk`, `cmd`, `dat[3:0]`). **Header pins consumed: 12** (full 2×6).

### Provisioned (footprints; low-speed)
- None on the built carrier. The 7-seg, buzzer and IR receiver belonged to the earlier full
  I/O-board design (`build_io_board.py`); the passive carrier that replaced it (`fd796dd1`,
  2026-10-02, built 2026-11-27) has no footprints for them, and `fpga_top` no longer has
  the `O_BEEP` and `I_IR` ports from that design. **(HD44780 LCD and I²C removed
  2026-07-23.)**

---

## Carrier Board

The modules plug **directly onto the bare QMTECH core board's J4/J5 headers** — there is no
custom daughterboard. Two things still force a small **passive carrier** between the headers
and the modules:

1. **Power.** The header's supply rails sit only at the ends (3V3 = pins 1–4, GND = 59–62,
   VIN = 63–64), but every powered module wants VCC/GND *mid-connector*, and an FPGA I/O ball
   cannot source a module's supply current. The carrier taps the end-rail 3V3/GND and fans it
   out to each module's power pins.
2. **Gender.** The core-board headers J4/J5 are **female**; the Digilent/iCESugar Pmods are
   **male** (mate directly); the Tang SDRAM module is **female** (needs a male-up socket).

The carrier passes every *signal* pin straight through to its header ball (the CONN A/B pinout
tables below are the authoritative map) and only intercepts power/GND.

**Connectors:**

| Ref | Type | Mates / hosts | Region |
|--|--|--|--|
| CN1 | 2×32 male (pins down) | core board **J5 / CONN B** (U5, female) | — |
| CN2 | 2×32 male (pins down) | core board **J4 / CONN A** (U4, female) | — |
| CN3 | 2×20 **male** (pins up) | **Tang SDRAM V1.1** (female) | CONN B 7–46 |
| CN4 | 2×6 female | **iCESugar Pmod-SDCARD** (male) | CONN B 49–60 |
| CN5 | 2×6 female | **Pmod SF3** (male) | CONN A 7–18 |
| CN6 | 1×5 female | **CP2102 UART** (male) | CONN A 19–27 (odd) |
| CN7 | 2×6 female | **iCESugar Pmod-VGA J2** (R/B) | CONN A 29–40 |
| CN8 | 2×6 female | **iCESugar Pmod-VGA J3** (G/HS/VS) | CONN A 41–52 |

**Layout (top view, to scale):**

![EP4CGX150 passive power carrier — to-scale top view showing CN1/CN2 mating J5/J4, each module socket at its true pin range, and the VIN→3V3 buck + power bus](doc/carrier_board_layout.svg)

> Sockets sit over their header pin regions (direct-plug); the interior holds the buck + decoupling. Power traces are **indicative, not routed copper**; mounting holes and module-body depths are placeholders. Confirm the J4↔J5 spacing and the core-board DC input against the QMTECH manual before this becomes a fab drawing.

**Power distribution:** regulate **3V3 locally on the carrier from VIN** (header pins 63–64) —
the core board's own 3V3 end-rail (pins 1–4) is sized for the FPGA and should not carry module
load. Fan the carrier 3V3 + GND (pins 59–62) out to each module's VCC/GND (Tang VIN = P1.11 /
GND = P1.12; SDCARD J1.5–8; SF3 J1.5/6/11/12; CP2102 GND pin; VGA J2/J3 pins 5–8). The
**CP2102's +5V pin must NOT be connected** — it is a USB-powered output and 5 V into a 3.3 V
ball is damage; leave it unseated. Add bulk + per-module 0.1 µF decoupling. Budget ≈ 300–400 mA
of 3V3 across SDRAM + SDCARD + SF3 + the VGA buffers.

**Mechanical:** the carrier is the core-board 67.1 × 84.1 mm outline; CN1↔CN2 spacing must
match the measured J4↔J5 center-to-center. Sockets tall enough to clear both mated stacks.

---

## SDRAM Burst Support

Both SDR controllers (`sdram_256m16_controller`, `sdram_512m16_controller`, in
`iadtm_ip/units/peripheral/sdram/hdl/`) take a `BURST_LEN` parameter (1, 2, 4 or 8).
`BURST_LEN=1`, the default, is the single-halfword controller exactly: every access pays
`ACTIVE` (tRCD) + `READ`/`WRITE` with auto-precharge (`A10=1`) + tRP. Since 2026-11-21
(`FEAT-043` step 1) `fpga_top` builds SDRAM #1 with `BURST_LEN=2`: a CPU word is one burst of
two halfwords (`i_cmd_len = 1`, from the word's even halfword), and a byte or halfword is one
beat with the other masked. A word read went from 19 to 11 CPU cycles (14 with a refresh).
Step 2 builds it with `READ_BURSTS=4`: a read chains four bursts of two in one open row,
so a 16-byte line is one command of eight halfwords. `fpga_top`'s sequencer serves every
SDRAM #1 read from a one-line buffer:
- a hit completes with no wait state;
- a miss reads the whole line, starting at the requested word, which is returned as soon
  as its two beats arrive while the rest of the line streams in;
- a read of a word still on its way waits for it (`ST_SDRAM_LB_WAIT`);
- writes, still one burst of two per word, are merged into the buffered line.

A cache-line refill now costs about 21 cycles (91 originally, about 55 after step 1), and
uncached straight-line code runs at 5.8 CPI (21.8 originally). Other ways to go further
would be keeping rows open between commands or a faster controller clock. SDRAM #2
(`apb_sdram`, slot 6) runs with `BURST_LEN=8`; CPU words to it are still two halfword
commands, and it has no line buffer.

**Design:** SDRAM hardware bursts. The mode register programs `BL = BURST_LEN` (sequential,
`A[2:0]=log2(BURST_LEN)`), and every access is one burst with auto-precharge. `i_cmd_len`
(words - 1) sets how many beats carry data: write beats past it are masked with DQM, and
read beats past it are not returned. Beats stream one per clock (`ST_WR_STREAM` /
`ST_RD_STREAM`): the controller takes write beat k from `i_cmd_wdata` while `o_wr_beat = k`,
and returns read beat k on `o_rd_valid` / `o_rd_beat` / `o_rd_data`. A burst covers the
`BURST_LEN`-aligned block of columns that holds the address, starting at the address and
wrapping within the block (the SDRAM's sequential order), so an `L`-word access should start
on a multiple of `L`. A burst fits in one `tREFI`, so refresh still runs only between
commands; `make sdram_refresh_check` covers both engines with 8-word bursts (longest refresh
gap 8.28 us at 25 MHz, every 8192-refresh span inside 64 ms).

**Design gates** (completed gates stay listed and marked Complete; open items map to gates):

| Gate | Deliverable | Status |
|--|--|--|
| 1 | `BURST_LEN` param + mode-register BL code (`A[2:0]=log2(BURST_LEN)`) + beat-streamed FSM (`ST_RD_STREAM`/`ST_WR_STREAM`, beat counter) in both controllers, with `i_cmd_len`, `o_wr_beat` and `o_rd_valid`/`o_rd_beat`/`o_rd_data`; **BL=1 ≡ the single-halfword controller** | Complete |
| 2 | `apb_sdram` `BURST_LEN`: `WDATA` pushes into a buffer of the last `BURST_LEN` words, `RDATA` steps through the last read burst, `CTRL.LEN_LOG2`, and STATUS `WBUF_FULL` / `RBUF_EMPTY` / `WCOUNT` / `RLEFT`; the register map is additive (offsets `0x00–0x18` unchanged, and `BURST_LEN=1` is the single-word register file exactly) | Complete |
| 3 | Block-MCP CDC: the existing req/ack toggle handshake (`apb_sdram.sv`) with the word buffers as the crossed multicycle payload. Write beats are read from the APB-domain buffer by beat index; read beats are collected in the controller domain and copied on completion; no async-FIFO gray pointers | Complete |
| 4 | Burst checks in `hvl/` against a behavioral SDRAM with protocol and timing checks (`hvl/sdram_model.sv`): `sdram_512m16_controller_tb` with `BURST_LEN=8` and an incrementing-DQ burst (also BL 1/2/4, CAS 3, and the 256m16 engine); `apb_sdram_cdc_tb` push-8 → burst → pop-8 across the 25↔50 MHz CDC (also single-clock, BL=1 and the 256m16 engine). `make hvl_check` | Complete |
| 5 *(opt.)* | Async-FIFO streaming / DMA descriptor engine for continuous back-pressured transfer | Deferred |

**Bandwidth** at the DRAM, measured in simulation at 50 MHz and CAS 2 (clocks from one
accepted command to the next, back to back):

| Access | Read | Write |
|---|---|---|
| One word, `BURST_LEN=1` | 8 clocks | 6 clocks |
| 8-word burst (`BURST_LEN=8`) | 15 clocks (≈1.9 per word, 4.3×) | 13 clocks (≈1.6 per word, 3.7×) |
| One word with `BURST_LEN=8` | 15 clocks | 13 clocks |

A single word with `BURST_LEN=8` costs a whole burst at the pins, but through the 25 MHz APB
and the CDC the per-command register writes, crossing and polling dominate, and a burst pays
them once per 8 words instead of once per word.

**Register map (Gate 2)**, additive to the `apb_sdram` map when `BURST_LEN > 1`:
- `0x04 STATUS` — bit4 `WBUF_FULL` (`BURST_LEN` words written since the last start), bit5
  `RBUF_EMPTY` (every word of the last read burst read), bits[11:8] `WCOUNT`, bits[15:12]
  `RLEFT` (words of the last read not yet read).
- `0x08 CTRL` — bits[3:2] `LEN_LOG2` (0..3 → 1/2/4/8 words, stored clamped to
  `log2(BURST_LEN)`); bit0 start / bit1 write unchanged.
- `0x10 WDATA` — push: keeps the last `BURST_LEN` words written; a write of `L` words writes
  the last `L` pushed, oldest first, to `ADDR`, `ADDR+1`, ... (`WSTRB` applies to each).
  Reads back the newest word.
- `0x18 RDATA` — each read returns the next word of the last read burst; the last word
  repeats once all are read.

With `L = 1` both behave as the old single registers (the last `WDATA` write is the one
written, `RDATA` repeats), so single-word software runs unchanged. A burst write is `ADDR`,
`WSTRB`, `L` × `WDATA`, `CTRL = LEN_LOG2 << 2 | 3`, then poll `STATUS.cmd_pending`; a burst
read is `ADDR`, `CTRL = LEN_LOG2 << 2 | 1`, poll, then `L` × `RDATA`. Do not write `ADDR`,
`WDATA`, `WSTRB` or `CTRL` while `cmd_pending`: they are the crossing's payload.

---

## Timing Closure Results

**Constraint File:** `syn/fpga_top.sdc`
- Main CPU clock: 40 ns (25 MHz)
- FPU multi-cycle paths: 25 setup / 24 hold
- CP0 read path is registered at the RD/EX boundary; no false path is applied

**Timing Analysis (post-fit; `make bit`, 2026-12-25 at `main` with `mips32_1x4`'s instruction arbiter as `ahb_n_to_1_arbiter` (CHANGELOG 7.47), Quartus Prime 18.0.0 Build 614, `DCACHE_ENABLE = 1`, `DEBUG_ENABLE = 1`):**

| Corner | CPU setup / hold | SDRAM #2 setup / hold | JTAG TCK setup / hold | CPU TNS | Status |
| --- | --- | --- | --- | --- | --- |
| **Slow 1200mV 100C** (worst setup) | +4.540 / +0.245 ns | +14.529 / +0.395 ns | +46.197 / +0.398 ns | 0.000 | PASS |
| Slow 1200mV -40C | +8.311 / +0.255 ns | +15.067 / +0.325 ns | +46.646 / +0.327 ns | 0.000 | PASS |
| Fast 1200mV -40C (worst hold) | +23.113 / +0.075 ns | +17.437 / +0.167 ns | +48.683 / +0.170 ns | 0.000 | PASS |

The CPU clock has an Fmax of 28.2 MHz (Slow 1200mV 100C), SDRAM #2's clock 182.78 MHz and
`altera_reserved_tck` 105.83 MHz. The fit uses 123,513 LEs (82 %), 37,772 registers, 96 9-bit
multipliers, 73 M9Ks and 110 of 426 pins. The worst CPU path runs from core 2's CP0 EntryHi to its
ALU result `ex_c_dat` (+4.540 ns), as on 2026-12-01. The one critical warning is the PLL's input from `Pin_B14`, a
pin that is not a dedicated clock input, so the PLL cannot fully compensate it.

Earlier, on 2026-12-01 (`c58c5482`, before the FPU constraint of 2026-12-22 and the 7.47 arbiter): the CPU clock (`clk[2]`) has a fitted Fmax of 29.19 MHz (Slow 1200mV 100C)
against its 25 MHz target; SDRAM #2's 50 MHz controller clock (`clk[1]`) has
an Fmax of 165.73 MHz, and the USB-Blaster's `altera_reserved_tck` (constrained
at 10 MHz, asynchronous to the PLL clocks) 121.91 MHz. The fit uses 104,300 LEs
(70 %), 32,327 registers, 96 9-bit multipliers, 73 M9Ks and 118 of 426 pins; the
debug block is 551 LEs, the five-master data arbiter 728 and the SLD hub 132
(1,205 LEs more than without them). The worst CPU path starts at a core's CP0
EntryHi and ends at its ALU result `ex_c_dat` (slack +5.743 ns); before the debug
block it ran from `coprocessor_1` `fcsr[1:0]` to the same ALU result (+6.107 ns),
so the difference is placement. FCSR paths are timed as single-cycle paths,
because the FPU multi-cycle constraint covers paths from the
FP registers and the `ex_fp_*`/`ex_cp1_*` registers, not from FCSR. Per core,
`coprocessor_1` is 10,707 LEs, of which `floating_point` is 3,704 and its
divider 2,067. That fit still had ports with no location assignment
(`O_LEDS[3:2]`, `I_CKEY[3:0]`, `O_BEEP`, `I_IR`); they were removed from `fpga_top` on
2026-12-08 (`O_LEDS` is now the two core-board LEDs), so every port has a pin.

Earlier on 2026-12-01, at `a3444433` with the FPU's 52-bit divider (7,533 LEs per
core): 125,318 LEs (84 %), worst setup +5.545 ns at Slow 1200mV 100C, hold
+0.081 ns at Fast 1200mV -40C, CPU Fmax 29.02 MHz.

The 2026-11-19 results, kept for reference (`make bit`, before `BUG-066`,
`DCACHE_ENABLE = 0`): worst setup +5.513 ns at Slow 1200mV 100C, hold +0.110 ns
at Fast 1200mV -40C, CPU Fmax 29.0 MHz, 105,567 LEs (70 %), 29,256 registers,
53 M9Ks.

The 2026-11-01 results, kept for reference: worst setup -0.065 ns (FAIL) at
Slow 1200mV 100C, CPU Fmax 24.96 MHz, 99,295 LEs (66 %), 30,022 registers.
That critical CPU path started at CP0 `EntryHi`, traversed the DMMU lookup and
data path, and ended at the ALU.

The 2026-11-01 rebuild retains the APB bridge and peripheral logic: the previous
always-ready handshake could assert and clear `PENABLE` on the same edge, so no
APB access phase reached the slaves. The bridge now waits until `PENABLE` is
already high before accepting `PREADY`. The final fit retains the bridge and
peripheral logic. TimeQuest's -0.065 ns worst setup path is CP0 `EntryHi` through
the DMMU to the ALU, not the AHB changes; the other listed corners pass. It also
reports unconstrained paths and unmatched reset/PS2 filters, so this is not full
I/O timing sign-off, and the 25 MHz clock has not been validated on hardware.

---

## Build Instructions

### Prerequisites

Tool discovery is shared through [`../../../inc/tools.mk`](../../../inc/tools.mk).
Set `ALTERA_HOME`, `QUARTUS_BIN`, or `QUARTUS` for the local Quartus 18.0
installation when it is not found automatically.

### Full Build (Synthesis → Fit → Asm → STA)

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150
make clean
make bit
```

**Expected output:** `syn/fpga_top.sof` (4.8 MB SRAM bitstream)

### Individual Phases
```bash
make synth          # Analysis & Synthesis (quartus_map)
make fit            # Place & Route (quartus_fit)
make asm            # Assembler (quartus_asm) → generates .sof
make sta            # Static Timing Analysis (quartus_sta)
```

### SDRAM Refresh Check

```bash
make sdram_refresh_check
```

Simulates each SDRAM controller with Verilator at the clock the board runs it at, under
back-to-back random reads and writes, and timestamps every AUTO REFRESH after init
([`hvl/sdram_refresh_tb.sv`](hvl/sdram_refresh_tb.sv)). A row is refreshed once per
8,192 refreshes (4,096 for the HY57V641620 engine), so the bench fails if any 8,192
consecutive refreshes span more than the parts' 64 ms. Both 256 Mbit parts need 8,192
refreshes per 64 ms (7,812.5 ns on average); SDRAM #1 is a Winbond W9825G6KH-6.

Results on 2026-10-24 (Verilator 5.048):

| Controller | Used for | Clock | Average interval | Longest 8,192-refresh span | Longest gap |
|------------|----------|-------|------------------|----------------------------|-------------|
| `sdram_256m16_controller` | SDRAM #1 (core board) | 20 MHz | 7,800 ns | 63,897.8 µs | 8,050 ns |
| `sdram_512m16_controller` | SDRAM #2 (`apb_sdram`, slot 6) | 50 MHz | 7,800 ns | 63,897.7 µs | 7,900 ns |
| `sdram_hy57v641620_controller` | board copy of the engine | 20 MHz | 15,600 ns | 63,897.8 µs (4,096) | 15,850 ns |

Current board-clock run (2026-11-01, Verilator 5.052): all five configurations pass.
At SDRAM #1's 25 MHz, the longest gap is 7,960 ns with BL1 and 8,280 ns with BL8;
at SDRAM #2's 50 MHz, it is 7,900 ns with BL1 and 8,040 ns with BL8. Every 8,192-refresh
span is at most 63,898 µs (the HY57V641620's 4,096-refresh span is 63,898 µs).

The refresh timer is free running and the FSM serves a request within a few clocks, so the
average interval is exactly `T_REFI_NS` and an access that delays one refresh shortens the
next gap. Before 2026-10-24 the timer wrapped after `C_REFI + 1` clocks: 7,850 ns at 20 MHz
and 7,820 ns at 50 MHz, so 8,192 refreshes took 64.31 ms and 64.06 ms. The HY57V641620
engine's default `T_REFI_NS = 15_625` equals that part's limit, so it has no margin of its
own: it passes at 20 MHz with 102 µs to spare per window but only 20 µs at 50 MHz.

### Stage-0 Boot Check

```bash
make stage0_boot_check        # boot ROM decode on both CPU ports
make stage0_boot_check_cpu    # boot the cores from the stage-0 image
make uart_echo_check          # stage-0 banner and echo over the UART pins at 9600 8N1
make dcache_board_check       # sw/src/dctest.c on four cores, D-caches on and off
make fetchcpi_board_check     # sw/src/fetchcpi.c in fpga_top: kernel and SDRAM cycles
make perfcnt_board_check      # sw/src/perfcnt.c: CP0 performance counters and PRId/Config, D-caches on and off
make dport_apb_path_check     # exercise data port through the APB bridge at 0x1000_0080
make -C ../../../../iadtm_ip/units/cpu/mips32_1/instruction_memory verilator_phase_smoke
make -C ../../../../iadtm_ip/units/cpu/mips32_1/data_memory verilator_phase_smoke
```

[`hvl/stage0_boot_tb.sv`](hvl/stage0_boot_tb.sv) builds `fpga_top` under Verilator from the
QSF's source list, with [`hvl/sys_pll_model.sv`](hvl/sys_pll_model.sv) in place of the
ALTPLL and `hvl/sdram_model.sv` on SDRAM #1 and SDRAM #2, and loads the stage-0 image into both boot ROM
copies. `stage0_boot_check` holds the cores off the buses and drives the CPU-side
instruction and data nets with bus-functional models of `instruction_memory` and
`data_memory`, using accepted address phases followed by data phases. It checks ROM line
refills and SDRAM fetches on the instruction port, ROM reads of every size, SDRAM writes
and reads, and an APB UART BAUD write/read round trip. Every ROM read must return the image
word and every other read the SDRAM sequencer's read register. On 2026-11-01 (Verilator
5.052, 25 MHz): 243 line refills, 67 SDRAM fetches, 228 data-port ROM reads, 192 SDRAM
writes and 180 SDRAM reads, PASS with zero stale reads. The BFM now fails if a read does not
return bytes last written, including during simultaneous instruction/data requests. The
separate instruction- and data-memory phase smokes also pass with injected address/data wait
states.

The same run then checks SDRAM #2 as main memory (`FEAT-012`): data-port writes and reads
of every size and instruction fetches at the edges of each region (`0x01FF_FFFC`,
`0x0200_0000`, `0x03FF_FFFC`, `0x0400_0000`, `0x05FF_FFFC`, `0x0600_0000`, ...) and at random,
against the two models' memories (a write must change exactly its bytes, in the model its
address selects; a read must return the model's bytes), and that traffic to one SDRAM leaves
the other's memory alone. Consecutive transfers are issued without idle spacing.
On 2026-11-01: 31 data-port writes/reads and 10 fetches in SDRAM #2, PASS; 19 mutants of the
decode, command steering, response mux and `apb_sdram` arbiter/payload mux are all caught.

`stage0_boot_check_cpu` runs core 0 alone, core 1 alone, and
`sw/src/bootrom_dport_test.c` on core 0 through the normal arbiters, and all three pass
(2026-11-07). A four-core run (`+MODE=stage0 +CORES=f`) also passes, though no make target runs
it. These are simulations; the image has not run on the board.

`make dcache_board_check` (`+MODE=dcache +CORES=f`) runs `sw/src/dctest.c` (`FEAT-015`)
twice, with the bench parameter `DCACHE_ENABLE` at 0 and 1. Core 0 tests cached and uncached
reads and stores, byte and halfword lanes and same-index conflicts, then releases cores 1-3
through `START_PC`/`CORE_RUN` for message passing and two counters (LL/SC, and a plain
counter under an LL/SC lock) through cached memory. The run passes when the program reports
0 errors, every core-0 read outside the shared window returns the bytes last written, the
secondaries end in `park`, and, with the D-caches on, warm cached loads beat cold and uncached
ones. On 2026-11-21 both builds pass (64-line loop cycles, off / on: warm cached LW 6,554 /
2,193, uncached 6,546 / 6,509). Since 2026-11-21 the D-caches are on by default
(`fpga_top` and `mips32_1x4` `DCACHE_ENABLE = 1`), so `make bit` builds them. For comparison,
the Quartus revision `syn/fpga_top_nodc.qsf` is `fpga_top.qsf` plus `DCACHE_ENABLE = 0`:
`make bit REV=fpga_top_nodc` writes `syn/fpga_top_nodc.sof` (`syn/fpga_top_dc.qsf` sets 1,
the same as `fpga_top`; regenerate both after a `fpga_top.qsf` change). Quartus adds the
revision to `syn/fpga_top.qpf` as the first (default) one; `git checkout syn/fpga_top.qpf`
afterwards keeps `fpga_top` the default.

`make fetchcpi_board_check` (`+MODE=fetchcpi +CORES=1`) runs `sw/src/fetchcpi.c` on core 0
and prints the call overhead, each kernel's cold and warm cycles (the words the program
stores after `DONE_MAGIC`) and the SDRAM sequencer's cycles per transaction. Each
instruction word core 0 refills from SDRAM must match the code it wrote there. On 2026-11-21
it reproduces the board's figures (K4 warm 6,209, K5 5,618, K6 17,487 cycles) and shows a
word read costs 19 CPU cycles (22 with a refresh): two halfword commands in turn, each with
its own ACTIVATE and auto-precharge in the 25 MHz SDRAM #1 controller (`FEAT-043`). With one
burst of two per word (`FEAT-043` step 1) a word read takes 11 cycles (14 with a refresh), and
K5 and K6 take 3,508 and 11,089 cycles (13.6 and 18.4 CPI). With the line buffer and chained
line reads (step 2) an instruction read averages 3.3 cycles, and K5 and K6 take 1,487 and
4,871 cycles (5.8 and 8.1 CPI).

`make perfcnt_board_check` (`+MODE=perfcnt +CORES=f`) runs `sw/src/perfcnt.c` (`FEAT-026`,
`FEAT-044`) on all four cores, with the D-caches on and off. It checks the CP0 performance
counters:
- nothing counts while Status.ERL = 1;
- event 0 against Count;
- exactly 64 more instructions for 64 more NOPs;
- the K/U mode gate;
- cycles = instructions + stalls + empty-EX cycles;
- D-cache load misses and hits over 64 lines (64/192, then 0/256);
- 32 I-cache fills for 32 new lines of code, then 0;
- exactly N + 1 events for core 1's N + 1 stores;
- the overflow interrupt, through a handler the program writes at EBase + 0x180.

Then it checks how the cores identify themselves:
- PRId, Config and Config1 on all four cores (cores 1-3 store theirs). Config1 carries both
  caches, but no D-cache fields when the D-caches are built as wires. Each core's
  EBase.CPUNum is its core number;
- with Config.K0 = 2, kseg0 loads give no D-cache hits or misses and kseg0 code takes no
  I-cache fills. With K0 = 3, the misses and fills come back.

Core 0 may take that interrupt (ExcCode 0) and no other exception.

The bus-functional mode also checks `BUG-052`: an SDRAM fetch with a boot ROM address in its
data phase, and an SDRAM write with a UART address in its data phase, as another core's
address phase would arrive. Both must complete with their own data.

`make uart_echo_check` (`+MODE=uart +CORES=1`) runs `sw/src/main.c` end to end over the UART
pins. A CP2102 model in the bench decodes `O_UART_TXD` at 9600 8N1 (start bit, eight data
bits LSB first, stop bit) and drives `I_UART_RXD`. The run passes when the received text is
exactly the banner, then, after the model types `mips32_1x4\r` back to back, exactly
`mips32_1x4\r\n`. On 2026-11-18 (Verilator 5.052): 113 bytes, 0 framing errors, PASS, in
122 ms simulated (about 75 s wall time).

### Programming
```bash
# List available JTAG cables
jtagconfig

# Auto-detect the current USB-Blaster path, validate the chain, and program
make quartus_check_ep4cgx150
make program
```

**JTAG debug (`HW-017`, not yet run on the board):** the image carries
`mips32_1x4_debug` on virtual JTAG node 0, on the same USB-Blaster that programs it.
With the image loaded (on the Windows host, attach the blaster to WSL first):

```bash
cd ../../../../iadtm_ip/units/cpu/mips32_1x4/host
./mips32_1x4_dbg.py status                     # hold/run state, each core's fetch address
./mips32_1x4_dbg.py read 0x1FC00000 4          # boot ROM words
./mips32_1x4_dbg.py load prog.bin 0x00100000   # into SDRAM #1, verified
./mips32_1x4_dbg.py run 0 0x80100000           # core 0 restarts there (crt0 START_PC)
```

`crt0.S` jumps every core, core 0 included, to a nonzero `START_PC[CPUNum]`;
`START_PC[0]` resets to 0 and stage-0 never writes it, so only the debugger
starts core 0 elsewhere. Commands and status are in the unit README's
**JTAG Debug** section.

**Hardware status (2026-11-19):** power the board from its **DC5V POWER** barrel jack.
The USB-C connector marked "USB POWER & USART" (an on-board CH340, `1a86:7523`) does not
power the FPGA core by itself: with only that cable, `jtagconfig` reports a broken chain and
OpenOCD reads TDO as all zeros (FPGA held in reset), which is also how the 2026-08-05
attempt ended with `CONF_DONE` low (`HW-004`). With 5 V on the jack, `jtagconfig` reads
`028040DD EP4CGX150` at USB-Blaster `4-2.4` and `quartus_pgm` reports "Configuration
succeeded" (image `07adc2b7`, loaded twice).

**First program run on hardware (2026-11-19):** with the UART on the on-board CH340, the
stage-0 image (BUG-043 reset path) prints its banner on `/dev/ttyUSB0` at 9600 8N1 and
echoes typed text exactly, so core 0 boots from the ROM, runs C with its stack in SDRAM, and
both UART directions work. D1 (A25) blinks with the heartbeat. A stray `Z` every 0.671 s was
`apb_uart`'s debug TX ping, switched off (`BUG-051`, closed). In that image cores 1-3
polled the boot ROM in `park`; since run control (below) they stay in reset until core 0
releases them.

This board is a newer revision than the V01 schematic and manuals in `doc/`: it has the
CH340 USB UART, labelled `V21_TX` and `W22_RX` beside U7, and the DC5V barrel jack.

---

## Design Files

| File | Purpose |
|------|---------|
| `hdl/fpga_top.sv` | Top-level wrapper (clock, reset, SDRAM arbiter, I/O) |
| `iadtm_ip/units/peripheral/sdram/hdl/sdram_256m16_controller.sv`, `sdram_512m16_controller.sv` | SDRAM #1 and SDRAM #2 controller engines (shared IP; the board's `hdl/` keeps its own `sdram_hy57v641620_controller.sv`) |
| `hvl/sdram_refresh_tb.sv` | SDRAM refresh-interval bench (`make sdram_refresh_check`) |
| `hvl/stage0_boot_tb.sv`, `hvl/sys_pll_model.sv` | `fpga_top` boot bench and its ALTPLL stand-in (`make stage0_boot_check`) |
| `sw/` | Stage-0 boot ROM image (`sw/src/main.c`, `sw/startup/crt0.S`, `sw/linker.ld`) and the bench's `sw/src/bootrom_dport_test.c` |
| `hdl/sys_pll.v` | System PLL: one `altpll`, 100, 50 and 25 MHz from the 50 MHz oscillator |
| `syn/fpga_top.sdc` | Timing constraints (clocks, multi-cycle paths, false paths) |
| `syn/fpga_top.qsf` | Quartus project settings |
| `syn/fpga_top.qpf` | Quartus project file |

**Generated Artifacts (ignored by .gitignore):**
- `syn/db/` — Quartus build cache (34 MB)
- `syn/incremental_db/` — Incremental build database
- `syn/output_files/` — Report and compile output
- `syn/fpga_top.sof` — SRAM bitstream (4.8 MB, regenerated each build)
- `syn/*.rpt` — Reports (MAP, FIT, ASM, STA)
- `obj_refresh_*/`, `sdram_refresh.log` — `make sdram_refresh_check` output
- `obj_stage0_boot/`, `obj_stage0_boot.log`, `stage0_boot_check.log` — `make stage0_boot_check` output
- `sw/out/`, `sw/program.hex` — stage-0 build output

---

## Known Issues & Limitations

- The board must be powered from the DC5V barrel jack; USB alone holds the FPGA in reset.
- The UART moved to the on-board CH340 (`V21_TX`, `W22_RX`) on 2026-11-19; banner and echo
  work on the board.
- Silkscreen order is D3, D2, D1 from the SW1 end: D1 = A25 (heartbeat), D2 = A24, D3 = power.
- The microSD controller is implemented but has not been validated with a
  physical card.
- SDRAM #2 (`0x0200_0000`) is reached with two halfword commands over the 25/50 MHz
  CDC per word, so it is slower than SDRAM #1; it has not been run on hardware.
- Header VIN capacity, J4/J5 mechanical spacing and the fitted EPCS density
  require physical verification before carrier fabrication or Active Serial
  deployment.

Resolved and benign-by-design items, with rationale, remain in the
**Revision History** at the bottom of this document.

---

## Future Work

1. **Memory:**
   - SDRAM #2 speed: one 2-beat burst command per CPU word instead of two halfword
     commands, and burst line fills once the caches exist
   - Validate `apb_sdcard` against a physical microSD (CRC/timing, R2/R3 cases, multi-block)
   - Optional: SDRAM streaming / DMA engine — Gate 5 in the **SDRAM Burst Support** section above
   - Per-core instruction caches in M9K (`icache_4kb` is a passthrough today; `FEAT-015`)

2. **Debug Features:**
   - JTAG UART (`altera_avalon_jtag_uart` / virtual-JTAG) — serial console over the USB-Blaster
   - Signal Tap real-time analyzer (logic analyzer via JTAG)
   - JTAG bus access, core hold and fetch samples: built (`HW-017`, virtual JTAG node 0);
     run it on the board. Halt/step/register access is not built

---

## References

- **Quartus Prime 18.0:** Intel/Altera official documentation
- **TimeQuest STA:** `syn/fpga_top.sta.rpt` (full timing report)
- **Cyclone IV GX Datasheet:** Altera document cv_51002.pdf
- **MIPS32 ISA:** MIPS Technologies MIPS32 Instruction Set Manual
- **SDC (Synopsys Design Constraints):** IEEE-1801 standard

---

## Detailed Board Bring-Up and Pinout Reference

The following consolidated planning material is retained as the detailed
electrical, mechanical and pin-assignment reference. It describes the passive
power carrier used by this image, not the separate experimental KiCad
daughterboard project.

### Bare Core Board + Direct-Plug Modules — Planning Spec

> **Status note (updated 2026-07-24):** the design targets the **bare QMTECH core board**; every
> peripheral is a **stock module that plugs directly onto the J4/J5 headers** through a passive
> **power carrier** (see the *Carrier Board* section) — there is no custom daughterboard PCB. The
> fast-RAM tier is a **2nd SDRAM on J5/CONN B** (Sipeed Tang PMOD SDRAM), giving **two SDRAM
> interfaces** (core-board bank 6 + J5); **UART** is the core board's **on-board CH340**
> (V21 TX, W22 RX; it was a CP2102 module on J4/CONN A pins 19–27), 2-wire, `apb_uart` at slot 2. The CONN A/B pinout
> section below is the authoritative pin map.


**Project:** Custom MIPS-I (32-bit) Linux machine on the EP4CGX150 GX core board
**Board:** Stock Pmod/SDRAM modules direct-plugged onto the core board's J4/J5 (HDR_32×2) headers via a passive power carrier — no custom daughterboard PCB
**Status:** Pinout assigned (pre-schematic). J4/J5 map extracted & verified; `fpga_top.qsf` filled.
**Date:** 2026-06-04
**Core board:** QMTECH EP4CGX150DF27 (github.com/ChinaQMTECH/EP4CGX150DF27_CORE_BOARD) — schematic + vendor QSF are the authoritative pin source.
**Related files:** `fpga_top.sv`, `fpga_top.qsf` (assigned), `sdram_256m16_controller.sv`, `j4j5_pinout.md` (verified connector map)

---

#### 1. System context

| Element | Where | Notes |
|---|---|---|
| FPGA | core board | EP4CGX150DF27I7 (Cyclone IV GX, 672-FBGA, ind, −7) |
| Clock | core board | 50 MHz osc (Y1, B14); CPU/APB run at 25 MHz and SDRAM #1 runs at 25 MHz (`sys_pll`, ÷2) |
| Main RAM | core board | 256 Mbit SDR SDRAM = **32 MB** (bank 6) |
| Config | core board | EPCS / Active-Serial; JTAG header |
| Expansion | **J4 / J5** | two HDR_32×2 (128 pins) — the entire interface to this board |
| CPU | RTL | fully-compliant MIPS-I 32-bit (R3000-class, TLB/MMU) |
| OS target | — | **Linux (MMU)**; rootfs on microSD |

The core board is FPGA + clock + SDRAM only. Every peripheral and the fast-RAM tier is a
module that plugs onto J4/J5 (through the passive power carrier), reached solely through
those two headers.

---

#### 2. Pin budget vs J4/J5

J4/J5 = two HDR_32×2 (128 pins). Per the verified map, each carries **54 user I/O** on pins 7–60 (1–2, 5–6 and 61–62 = GND, 3–4 = 3V3, 63–64 = VIN) → **108 usable single-ended I/O total**, all 3.3 V. Each module footprint below counts *header positions consumed* — a module's power/GND/NC pins land on balls too, but those route to the carrier rather than to FPGA I/O, so the FPGA-I/O count is lower.

| Module | Header pins | Where |
|---|---:|---|
| SDRAM #2 (Tang SDRAM V1.1, 2×20) | 40 | CONN B 7–46 |
| microSD (iCESugar Pmod-SDCARD, 2×6) | 12 | CONN B 49–60 |
| SPI-NOR (Pmod SF3, 2×6) | 12 | CONN A 7–18 |
| UART (CP2102, 1×5 on odd row) | 5 | CONN A 19–27 |
| VGA (iCESugar Pmod-VGA, 2× 2×6) | 24 | CONN A 29–52 |
| **Placed subtotal** | **93** | 52 on CONN B + 41 on CONN A |
| LEDs[3:2] + buttons[3:0] | ~6 | *unplaced (Future Work)* |

**93 of 108 header positions placed → 15 spare** (before the low-speed LEDs and buttons). SDRAM #2 + VGA dominate. The FPGA-I/O actually driven is fewer — 38 SDRAM + 14 VGA + 6 SF3 + 6 SD + 2 UART data + 1 UART GND, plus LEDs/buttons — the remainder of each footprint is power/GND/NC routed to the carrier.

**Assignment (in `fpga_top.qsf`):** SDRAM #2's 38 signals sit contiguously on **CONN B (J5)** alongside microSD (CONN B 49–60) — the single-connector placement its SI wants. **CONN A (J4)** carries SF3 (7–18), the CP2102 UART (19–27), and VGA (29–52). The carrier's CN1 lands on J5 and CN2 on J4 (see the carrier README), which is why the Tang SDRAM and microSD use J5's balls. The CONN A/B pinout section below is the authoritative map.

---

#### 3. Bank / VCCIO grouping — RESOLVED

**All FPGA VCCIO banks on this core board are 3.3 V** (QMTECH user manual: *"all the FPGA banks IO power level is 3.3V because bank power supply is 3.3V"*). The earlier "2.5/3.3 V mix" worry is **gone** — every header pin is 3.3 V, so there are no voltage-grouping constraints and no level-shifting between FPGA and any 3.3 V part.

Connector → bank mapping (from `j4j5_pinout.md`):

| Connector | Silk | FPGA banks | Balls | User I/O |
|---|---|---|---|---|
| CONN A | J4 | 7 & 8 | low-column (A/B/C/D/E) | 54 |
| CONN B | J5 (U5 on sch) | 3 & 4 | high-column (AA–AF) | 54 |

SDRAM #2 lands entirely on **CONN B (banks 3 & 4)** — the contiguous single-connector placement its SI wants; this is no longer an open question.

---

#### 4. Power

Local regulators from **VIN** (raw); treat the header's 3V3 as reference/pull-up only — don't pull board load through header pins from the core board's FPGA-sized 3.3 V.

| Rail | Source | Load | Notes |
|---|---|---|---|
| 3.3 V | buck from VIN | SDRAM #2, SPI-NOR, microSD, VGA buffers, LEDs, logic | dominant rail; good local decoupling (CP2102 self-powers from USB) |
| 5 V | VIN passthrough (+ polyfuse) or buck | *(unused — no 5 V peripheral)* | drop this rail unless a 5 V device is re-added |
| 3.3 V (alt) | LDO from 5 V | — | option if isolating logic from the buck |

- SDRAM #2 switching at speed: per-device **0.1 µF** + shared bulk; size the 3.3 V rail with margin.
- Add bulk input decoupling at the VIN entry.
- **>>VERIFY<<:** VIN is actually on the header and what current the path can carry.

---

#### 5. Mechanical (rigid stacked)

- Geometry locked by J4/J5: **>>VERIFY<< pitch (likely 2.54 mm)**, opposite gender, and the **exact spacing + orientation** between J4 and J5 — measure off the board or it won't seat.
- One rigid connector + one with slight compliance to absorb tolerance; **standoffs** to take strain off pins; **pin-1 keying**.
- **SDRAM #2 placement:** keep the device close to the J5 crossing and **length-match `CLK`** to the data/address group; the SDR bus is far more tolerant than DDR, so this is routine.

---

#### 6. Signal integrity

- **SDRAM #2** is the highest-bandwidth net class, but SDR at 50 MHz is undemanding: **length-match `CLK`** to the data/address group and add light series R on `CLK`; the header crossing is well within margin. **Return-path caveat:** CONN A grounds only pins 59–62, so carry a solid ground plane right up to the J4 crossing and keep the carrier traces short/controlled. The connector crossing is the one discontinuity to manage.
- **microSD** (4-bit, ≤50 MHz), **SPI-NOR** (≤50–100 MHz): moderate, header-fine.
- **VGA:** analog out of the ladder — header-indifferent; just keep the DAC summing node clean.
- **UART:** 2-wire to the CP2102 USB-TTL module — slow, header-fine.

---

#### 7. Downstream RTL / QSF implications

New / changed vs the rzrd bring-up SoC:
- `sdram_512m16_controller` (ported from [LicheeTang25k_SDRAM](https://github.com/ZiyangYE/LicheeTang25k_SDRAM)) drives the full 64 MB. Memory-map decode `0x0200_0000–0x05FF_FFFF` makes it contiguous main RAM (also still an APB register window).
- 12-bit VGA peripheral (widen from 3-bit).
- `apb_uart` (slot 2) served by the core board's on-board CH340 (V21 TX, W22 RX); formerly a CP2102 module on CONN A pins 19–27.
- `apb_sdram` (SDRAM #2, slot 6) + `apb_sdcard` (disk, slot 7) + `apb_spi_nor` (BIOS, slot 3
  — `apb_spi` master driving the Pmod SF3 NOR) all implemented.
- **Removed:** both I²C buses (incl. the I²C-expander route for 7-seg/LCD) and the HD44780 LCD.
- `fpga_top.qsf`: **I/O-board pin locations assigned** ✅ (was blocked on the J4/J5 map; map now extracted). SDRAM #2 (`u_sdram2_controller`) instantiated in `fpga_top.sv`, held idle pending memory-map integration.

---

#### 8. Open / blocking items

| # | Item | Blocks |
|---|---|---|
| 1 | VIN presence + current capability on header | power tree |
| 2 | J4/J5 mechanical (pitch, spacing, gender, J4↔J5 spacing) | board outline / mating |
| 3 | EPCS density (config device) — set in QSF | AS boot / BIOS-in-EPCS option |

**Resolved** (no longer blocking): fast-RAM tier (2nd SDRAM on J5/CONN B — Sipeed Tang PMOD); J4/J5 ball↔pin↔bank map (extracted → `j4j5_pinout.md`); bank VCCIO (all 3.3 V); SDRAM BA0/BA1 (J25/J26) and clock ball (**E22**, was wrongly J20) — both confirmed against the QMTECH vendor QSF.

---

## J4/J5 Expansion Header Pinout

### QMTECH EP4CGX150 Core Board - J4/J5 Expansion Header Pinout

Extracted from QMTECH-EP4CGX150GX-CORE-BOARD-V01-20220207.pdf (schematic, page 2),
cross-checked against high-DPI renders. Net naming convention: schematic net `IO_<ball>` = FPGA ball.

**All VCCIO banks are 3.3 V** (per CoreBoard user manual: "all the FPGA banks IO power level is 3.3V").
Two HDR_32x2 connectors, 54 user-I/O pins each = **108 usable 3.3 V I/O total**.
Pins 1–2, 5–6 and 61–62 = GND, 3–4 = 3V3 and 63–64 = VIN on both, per the QMTECH schematic
(U4/U5, core-board manual Figure 2-9); the user IO is on pins 7–60.

**Column key:** *CONN Pin* = J4/J5 header pin (this board); *PMOD Pin* = the plugged-in
module's own pin — `J1.n` for the Digilent Pmods (microSD, SF3), `PINn` for the CP2102 UART;
blank = header rail / unconnected. **SDRAM #2** is the Sipeed **Tang SDRAM V1.1** (connector
`P1`, 2×20): it plugs onto CONN B pins **7–46** (module pin N → CONN B pin N+6), so its VIN/GND
(`P1.11`/`P1.12`) land on CONN B pins 17/18 (balls AF20/AF21) — those FPGA balls are **unused**; power comes from the carrier. *The Tang module is **not**
pin-compatible with MiSTer SDRAM V3.0 — pins 29–32 differ; this map is for the V1.1 module.*

The iCESugar modules (Pmod-SDCARD J1, Pmod-VGA J2/J3) number their second row backwards: pin 12
is across from pin 1 and pin 7 across from pin 6, so both rows end in GND and 3V3. The tables place
each `J1.n`/`J2.n`/`J3.n` where that module pin physically lands (pin 12 opposite pin 1), and
`fpga_top.qsf` puts each signal on that ball.

#### CONN A - low-column balls, FPGA banks 7 & 8  (J4, schematic U4; carrier CN2: SF3, CP2102, VGA)

| CONN Pin | PMOD Pin | Ball | Bank | Signal | Description | CONN Pin | PMOD Pin | Ball | Bank | Signal | Description |
|--:|:--|:--|:--:|:--|:--|--:|:--|:--|:--:|:--|:--|
| 1 |  | GND | NA | GND | ground | 2 |  | GND | NA | GND | ground |
| 3 |  | 3V3 | NA | 3V3 | 3.3 V supply | 4 |  | 3V3 | NA | 3V3 | 3.3 V supply |
| 5 |  | GND | NA | GND | ground | 6 |  | GND | NA | GND | ground |
| 7 | J1.1 | C21 | 7 | O_FLASH_CS_N | SF3 ~CS (chip select) | 8 | J1.7 | B22 | 7 | T_FLASH_IO3 | SF3 DQ3 / HOLD# (high in single-lane phases) |
| 9 | J1.2 | B23 | 7 | T_FLASH_IO0 | SF3 DQ0 / MOSI | 10 | J1.8 | A23 | 7 | T_FLASH_IO2 | SF3 DQ2 / WP# (high in single-lane phases) |
| 11 | J1.3 | B21 | 7 | T_FLASH_IO1 | SF3 DQ1 / MISO | 12 | J1.9 | A22 | 7 |  | SF3 NC (unused) |
| 13 | J1.4 | C19 | 7 | O_FLASH_CLK | SF3 SCK (clock) | 14 | J1.10 | B19 | 7 |  | SF3 NC (unused) |
| 15 | J1.5 | A21 | 7 | (SF3 GND) | SF3 GND → carrier (FPGA ball unused) | 16 | J1.11 | A20 | 7 | (SF3 GND) | SF3 GND → carrier (FPGA ball unused) |
| 17 | J1.6 | A19 | 7 | (SF3 VCC) | SF3 VCC → carrier (FPGA ball unused) | 18 | J1.12 | A18 | 7 | (SF3 VCC) | SF3 VCC → carrier (FPGA ball unused) |
| 19 | PIN1 | C17 | 7 | (CP2102 3V3) | module 3V3 out → FPGA unused input (reserved; do not drive) | 20 |  | B18 | 7 |  |  |
| 21 | PIN2 | C16 | 7 | — | unassigned (was I_UART_RXD; UART moved to the on-board CH340) | 22 |  | B17 | 7 |  |  |
| 23 | PIN3 | A17 | 7 | — | unassigned (was O_UART_TXD; UART moved to the on-board CH340) | 24 |  | A16 | 7 |  |  |
| 25 | PIN4 | B15 | 7 | O_UART_GND | CP2102 GND — FPGA drives low (module PIN4) | 26 |  | A15 | 7 |  |  |
| 27 | PIN5 | C15 | 7 | (CP2102 +5V) | module +5V out → do not insert (NC) | 28 |  | C14 | 7 |  |  |
| 29 | J2.1 | C13 | 8 | O_VGA_R[0] | VGA R0 | 30 | J2.12 | B13 | 8 | O_VGA_B[0] | VGA B0 |
| 31 | J2.2 | C12 | 8 | O_VGA_R[1] | VGA R1 | 32 | J2.11 | C11 | 8 | O_VGA_B[1] | VGA B1 |
| 33 | J2.3 | A13 | 8 | O_VGA_R[2] | VGA R2 | 34 | J2.10 | A12 | 8 | O_VGA_B[2] | VGA B2 |
| 35 | J2.4 | B11 | 8 | O_VGA_R[3] | VGA R3 | 36 | J2.9 | A11 | 8 | O_VGA_B[3] | VGA B3 |
| 37 | J2.5 | B10 | 8 | (VGA GND) | VGA GND → carrier (FPGA ball unused) | 38 | J2.8 | A10 | 8 | (VGA GND) | VGA GND → carrier (FPGA ball unused) |
| 39 | J2.6 | C10 | 8 | (VGA 3V3) | VGA 3V3 → carrier (FPGA ball unused) | 40 | J2.7 | B9 | 8 | (VGA 3V3) | VGA 3V3 → carrier (FPGA ball unused) |
| 41 | J3.1 | A9 | 8 | O_VGA_G[0] | VGA G0 | 42 | J3.12 | A8 | 8 | O_VGA_HSYNC | VGA HSYNC |
| 43 | J3.2 | A7 | 8 | O_VGA_G[1] | VGA G1 | 44 | J3.11 | A6 | 8 | O_VGA_VSYNC | VGA VSYNC |
| 45 | J3.3 | B7 | 8 | O_VGA_G[2] | VGA G2 | 46 | J3.10 | B6 | 8 |  | VGA NC (unused) |
| 47 | J3.4 | B5 | 8 | O_VGA_G[3] | VGA G3 | 48 | J3.9 | A5 | 8 |  | VGA NC (unused) |
| 49 | J3.5 | B4 | 8 | (VGA GND) | VGA GND → carrier (FPGA ball unused) | 50 | J3.8 | A4 | 8 | (VGA GND) | VGA GND → carrier (FPGA ball unused) |
| 51 | J3.6 | C5 | 8 | (VGA 3V3) | VGA 3V3 → carrier (FPGA ball unused) | 52 | J3.7 | C4 | 8 | (VGA 3V3) | VGA 3V3 → carrier (FPGA ball unused) |
| 53 |  | A3 | 8 |  |  | 54 |  | A2 | 8 |  |  |
| 55 |  | B2 | 8 |  |  | 56 |  | B1 | 8 |  |  |
| 57 |  | D1 | 8 |  |  | 58 |  | C1 | 8 |  |  |
| 59 |  | E2 | 8 |  |  | 60 |  | E1 | 8 |  |  |
| 61 |  | GND | NA | GND | ground | 62 |  | GND | NA | GND | ground |
| 63 |  | VIN |  | VIN | VIN (raw input supply) | 64 |  | VIN |  | VIN | VIN (raw input supply) |

#### CONN B - high-column balls, FPGA banks 3 & 4  (J5, schematic U5; carrier CN1: Tang SDRAM, microSD)
| CONN Pin | PMOD Pin | Ball | Bank | Signal | Description | CONN Pin | PMOD Pin | Ball | Bank | Signal | Description |
|--:|:--|:--|:--:|:--|:--|--:|:--|:--|:--:|:--|:--|
| 1 |  | GND |  | GND | ground | 2 |  | GND |  | GND | ground |
| 3 |  | 3V3 |  | 3V3 | 3.3 V supply | 4 |  | 3V3 |  | 3V3 | 3.3 V supply |
| 5 |  | GND |  | GND | ground | 6 |  | GND |  | GND | ground |
| 7 | P1.1 | AF24 | 4 | T_SDRAM_D0 | SDRAM #2 data bit 0 (bidir) | 8 | P1.2 | AF25 | 4 | T_SDRAM_D1 | SDRAM #2 data bit 1 (bidir) |
| 9 | P1.3 | AC21 | 4 | T_SDRAM_D2 | SDRAM #2 data bit 2 (bidir) | 10 | P1.4 | AD21 | 4 | T_SDRAM_D3 | SDRAM #2 data bit 3 (bidir) |
| 11 | P1.5 | AE23 | 4 | T_SDRAM_D4 | SDRAM #2 data bit 4 (bidir) | 12 | P1.6 | AF23 | 4 | T_SDRAM_D5 | SDRAM #2 data bit 5 (bidir) |
| 13 | P1.7 | AE22 | 4 | T_SDRAM_D6 | SDRAM #2 data bit 6 (bidir) | 14 | P1.8 | AF22 | 4 | T_SDRAM_D7 | SDRAM #2 data bit 7 (bidir) |
| 15 | P1.9 | AD20 | 4 | T_SDRAM_D15 | SDRAM #2 data bit 15 (bidir) | 16 | P1.10 | AE21 | 4 | T_SDRAM_D14 | SDRAM #2 data bit 14 (bidir) |
| 17 | P1.11 | AF20 | 4 | (SDRAM VIN) | Tang VIN → carrier (FPGA ball unused) | 18 | P1.12 | AF21 | 4 | (SDRAM GND) | Tang GND → carrier (FPGA ball unused) |
| 19 | P1.13 | AE19 | 4 | T_SDRAM_D13 | SDRAM #2 data bit 13 (bidir) | 20 | P1.14 | AF19 | 4 | T_SDRAM_D12 | SDRAM #2 data bit 12 (bidir) |
| 21 | P1.15 | AC19 | 4 | T_SDRAM_D11 | SDRAM #2 data bit 11 (bidir) | 22 | P1.16 | AD19 | 4 | T_SDRAM_D10 | SDRAM #2 data bit 10 (bidir) |
| 23 | P1.17 | AE18 | 4 | T_SDRAM_D9 | SDRAM #2 data bit 9 (bidir) | 24 | P1.18 | AF18 | 4 | T_SDRAM_D8 | SDRAM #2 data bit 8 (bidir) |
| 25 | P1.19 | AC18 | 4 | O_SDRAM_A12 | SDRAM #2 address bit 12 | 26 | P1.20 | AD18 | 4 | O_SDRAM_CLK | SDRAM #2 clock |
| 27 | P1.21 | AE17 | 4 | O_SDRAM_A9 | SDRAM #2 address bit 9 | 28 | P1.22 | AF17 | 4 | O_SDRAM_A11 | SDRAM #2 address bit 11 |
| 29 | P1.23 | AC17 | 4 | O_SDRAM_A7 | SDRAM #2 address bit 7 | 30 | P1.24 | AD17 | 4 | O_SDRAM_A8 | SDRAM #2 address bit 8 |
| 31 | P1.25 | AF15 | 4 | O_SDRAM_A5 | SDRAM #2 address bit 5 | 32 | P1.26 | AF16 | 4 | O_SDRAM_A6 | SDRAM #2 address bit 6 |
| 33 | P1.27 | AC16 | 4 | O_SDRAM_WE_N | SDRAM #2 write enable (active-low) | 34 | P1.28 | AD16 | 4 | O_SDRAM_A4 | SDRAM #2 address bit 4 |
| 35 | P1.29 | AE14 | 4 | O_SDRAM_LDM | SDRAM #2 lower-byte data mask | 36 | P1.30 | AE15 | 4 | O_SDRAM_UDM | SDRAM #2 upper-byte data mask |
| 37 | P1.31 | AC15 | 4 | O_SDRAM_CAS_N | SDRAM #2 column-addr strobe (active-low) | 38 | P1.32 | AD15 | 4 | O_SDRAM_RAS_N | SDRAM #2 row-addr strobe (active-low) |
| 39 | P1.33 | AC14 | 4 | O_SDRAM_CS0_N | SDRAM #2 chip select (active-low; single CS — module has no CS1) | 40 | P1.34 | AD14 | 4 | O_SDRAM_BA0 | SDRAM #2 bank select 0 |
| 41 | P1.35 | AF11 | 3 | O_SDRAM_BA1 | SDRAM #2 bank select 1 | 42 | P1.36 | AF12 | 3 | O_SDRAM_A10 | SDRAM #2 address bit 10 |
| 43 | P1.37 | AC10 | 3 | O_SDRAM_A0 | SDRAM #2 address bit 0 | 44 | P1.38 | AD10 | 3 | O_SDRAM_A1 | SDRAM #2 address bit 1 |
| 45 | P1.39 | AE9 | 3 | O_SDRAM_A2 | SDRAM #2 address bit 2 | 46 | P1.40 | AF9 | 3 | O_SDRAM_A3 | SDRAM #2 address bit 3 |
| 47 |  | AF7 | 3 |  |  | 48 |  | AF8 | 3 |  |  |
| 49 | J1.1 | AE7 | 3 | T_SD_CARD_DAT3 | SD-card DAT3 (SD_D3) | 50 | J1.12 | AF6 | 3 | T_SD_CARD_DAT2 | SD-card DAT2 (SD_D2) |
| 51 | J1.2 | AE5 | 3 | O_SD_CARD_CLK | SD-card clock (SD_CLK) | 52 | J1.11 | AE6 | 3 | T_SD_CARD_CMD | SD-card command (SD_CMD) |
| 53 | J1.3 | AD5 | 3 | T_SD_CARD_DAT1 | SD-card DAT1 (SD_D1) | 54 | J1.10 | AD6 | 3 | T_SD_CARD_DAT0 | SD-card DAT0 (SD_D0) |
| 55 | J1.4 | AF4 | 3 |  | SD-card NC (unused) | 56 | J1.9 | AF5 | 3 |  | SD-card NC (unused) |
| 57 | J1.5 | AD3 | 3 | (SD GND) | SD-card GND → carrier (FPGA ball unused) | 58 | J1.8 | AE3 | 3 | (SD GND) | SD-card GND → carrier (FPGA ball unused) |
| 59 | J1.6 | AC4 | 3 | (SD 3V3) | SD-card 3V3 → carrier (FPGA ball unused) | 60 | J1.7 | AD4 | 3 | (SD 3V3) | SD-card 3V3 → carrier (FPGA ball unused) |
| 61 |  | GND |  | GND | ground | 62 |  | GND |  | GND | ground |
| 63 |  | VIN |  | VIN | VIN (raw input supply) | 64 |  | VIN |  | VIN | VIN (raw input supply) |

---

## Module Wiring & Power Map

An at-a-glance view of what plugs onto J4/J5 and where the power comes from. The
authoritative pin-by-pin map is the **J4/J5 Expansion Header Pinout** tables above; the
connector / gender / BOM detail is in the **Carrier Board** section.

### Connector map — what docks where

J4/J5 are 2×32 **female** headers on the side opposite the FPGA: pins 1–2, 5–6 and 61–62 = GND,
3–4 = 3V3, 63–64 = VIN; pins 7–60 are FPGA I/O. Bracket width is illustrative, not to scale.

```
CONN A (J4, carrier CN2) · banks 7 & 8
  [1–2 GND] [3–4 3V3] [5–6 GND] [7–18 SF3 NOR] [19–27 CP2102 UART*] [29–40 VGA J2] [41–52 VGA J3] [53–60 —] [61–62 GND] [63–64 VIN]

CONN B (J5, carrier CN1) · banks 3 & 4
  [1–2 GND] [3–4 3V3] [5–6 GND] [ 7–46  Tang SDRAM V1.1  (~38 sig) ] [47–48 —] [49–60 microSD 4-bit] [61–62 GND] [63–64 VIN]
  * CP2102 is a 1×5 module on the ODD row only (pins 19/21/23/25/27)
```

### Power — where you provide it, and from what

**You energize exactly one thing: the core board's own DC input.** Everything else derives
from it — nothing draws power through an FPGA I/O pin.

| Domain | Powered from | What you do |
|---|---|---|
| FPGA + on-board SDRAM #1 | the core board's own regulators | power the board normally |
| Tang SDRAM, SF3, microSD, VGA | a **3V3 buck on the carrier**, fed from **VIN (J4/J5 pins 63–64)** | provide the carrier buck |
| CP2102 UART | **USB (self-powered)** | wire only TXD / RXD / GND |

```
Rail A — board & FPGA   (the core board handles this)
   DC input ──▶ core-board buck (→3V3) ──▶ FPGA + SDRAM #1

Rail B — plug-on modules   (the carrier's job)
   VIN (J4/J5 p63–64) ──▶ carrier 3V3 buck ──▶ Tang · SF3 · microSD · VGA   (module VCC/GND)

Rail C — CP2102 UART   (self-powered, isolated)
   USB ──▶ CP2102 ──▶ TXD / RXD / GND only          (+5V pin NOT connected)
```

**Hard rules**
- **Never power a module from an FPGA I/O pin** — an output sources only ~8–24 mA with a droopy V<sub>OH</sub>; that is the whole reason the carrier exists.
- **Don't pull module load through the 3V3 end-rail (pins 1–4)** — it is the core board's FPGA regulator. Regulate fresh 3V3 on the carrier from VIN.
- **CP2102 +5V: do not insert** — 5 V on a 3.3 V ball is damage. Bend the pin out / leave it unseated.
- **Verify before fab:** the core-board DC input voltage/connector and the J4↔J5 spacing (QMTECH manual); size the carrier buck to whatever VIN actually is.

### Module wiring summary

| Module | Connector | FPGA signals | Power | Mating |
|---|---|---|---|---|
| Sipeed Tang SDRAM V1.1 | CONN B 7–46 | ~38 — D[15:0], A[12:0], BA[1:0], CLK/CS#/RAS#/CAS#/WE#, LDQM/UDQM | VIN=`P1.11`, GND=`P1.12` → carrier | module **female** (carrier male-up) |
| iCESugar Pmod-SDCARD | CONN B 49–60 | 6 — SD_CLK, SD_CMD, SD_D0–3 | `J1.5–8` → carrier | module male |
| Pmod SF3 (NOR) | CONN A 7–18 | 6 — CS#, CLK, DQ0–3 | `J1.5/6/11/12` → carrier | module male |
| CP2102 UART | CONN A 19–27 (odd) | TXD→`I_UART_RXD` (C16), RXD←`O_UART_TXD` (A17) | **self (USB)**; GND=`O_UART_GND` driven (B15) | module male; **+5V do-not-insert** |
| iCESugar Pmod-VGA | CONN A 29–52 | 14 — R/G/B[3:0], HSYNC, VSYNC | J2/J3 pins 5–8 → carrier | module male |

---

## Revision History

Closed/completed items live here (not in the main content). Each row cites the commit it went
in with; rows marked `(pending)` are still in the working tree and get their hash backfilled once
committed (the tracked prepare-commit-msg hook auto-applies only the area tag, not the hash).

| Date | Commit | Change | Author |
|------|--------|--------|--------|
| 2026-12-08 | `0ec31b8b` | **Unpinned ports removed from `fpga_top`.** `O_LEDS` is now `[1:0]` (the core board's D1 and D2; bits 2 and 3 had lost their J4 balls to SDRAM #2), and `I_CKEY[3:0]`, `O_BEEP` and `I_IR` are gone: the core board's only keys are KEY0 (`I_RST_N`) and KEY1, and the carrier has no buzzer or IR receiver. The fitter had been placing them on arbitrary free balls. `fpga_top_tb`, `stage0_boot_tb` and the three `.qsf` files updated. Not yet built or run (`VER-064`). | Kyle D. Gilsdorf |
| 2026-12-01 | `c58c5482` | **JTAG debug (`HW-017`).** `fpga_top` instantiates `sld_virtual_jtag` (node 0) for `mips32_1x4_debug` (`DEBUG_ENABLE = 1`, a new parameter); the SDC constrains `altera_reserved_tck` and makes it asynchronous; the QSFs add `ahb_n_to_1_arbiter.sv` and `mips32_1x4_debug.sv`; `crt0.S` jumps core 0 to a nonzero `START_PC[0]` too; the stage-0 bench builds with an idle `hvl/sld_virtual_jtag_model.sv` and accepts core 0's `START_PC` read. `make bit`: 104,300 LEs (70 %, +1,205), worst setup +5.743 ns at Slow 1200mV 100C (CPU Fmax 29.19 MHz), worst hold +0.104 ns at Fast 1200mV -40C. `stage0_boot_check`, `stage0_boot_check_cpu`, `uart_echo_check`, `dcache_board_check` and `perfcnt_board_check` pass. Updated **FPGA Resources**, **Project Status**, **Timing Closure Results** and **Programming**. | Kyle D. Gilsdorf |
| 2026-12-01 | `65719a14` | **The FPU's divider is 28 steps, not 52 bits: 22,223 fewer LEs.** `floating_point_divide`'s significand divide is now a 28-step restoring recurrence on a 25-bit remainder in place of a 52-bit `fixed_point_divide`: 2,067 LEs per core instead of 7,533. The fit drops from 125,318 LEs (84 %) to 103,095 (69 %); worst setup +6.107 ns at Slow 1200mV 100C (CPU Fmax 29.5 MHz), worst hold +0.088 ns at Fast 1200mV -40C. Updated **FPGA Resources**, **Project Status** and **Timing Closure Results**. | Kyle D. Gilsdorf |
| 2026-12-01 | `c38cf5b0` | **Quad-core fit with the correctly rounded FPU (`BUG-066`).** Quartus 18.0 synthesis, fit and TimeQuest at `a3444433` (`DCACHE_ENABLE = 1`): 125,318 LEs (84 %, from 105,567 on 2026-11-19 with the D-caches off), 31,609 registers, 73 M9Ks, 96 9-bit multipliers. Every corner meets timing: worst setup +5.545 ns at Slow 1200mV 100C (CPU Fmax 29.02 MHz), worst hold +0.081 ns at Fast 1200mV -40C. The worst CPU path now starts at FCSR.RM (`coprocessor_1` `fcsr[1:0]`) and ends at the ALU result. Per core the FPU is 9,160 LEs, 7,533 of them the 52-bit divider. Updated **FPGA Resources**, **Project Status** and **Timing Closure Results**. | Kyle D. Gilsdorf |
| 2026-11-27 | `91b526a7` | **Withdrew `HW-015`: the carrier has no buzzer or IR receiver.** `HW-015` asked to wire the beep and IR footprints, which belonged to the earlier full I/O-board design (`build_io_board.py`). The passive carrier that replaced it (`fd796dd1`) and was built on 2026-11-27 has 15 fitted parts (headers, module sockets, the AMS1117, capacitors, test points) and no such footprints. README no longer lists them as provisioned; `fpga_top`'s unpinned, tied-off `O_BEEP` and `I_IR` ports are unchanged. | Kyle D. Gilsdorf |
| 2026-11-27 | `625995a3` | **Closed `HW-007`: the GX150 I/O carrier is built.** The five carriers ordered from JLCPCB on 2026-11-19 came assembled except the test points; one is built and stacked on the QMTECH core board, which settles the J4/J5 mechanical fit and the sockets-opposite-the-FPGA orientation the 2026-11-18 pinout fix assumes. Closed on the owner's report; the header VIN capacity and the fitted EPCS density were not recorded, and `FABRICATION_SIGNOFF.md`'s checkboxes are unchanged. | Kyle D. Gilsdorf |
| 2026-11-21 | `01fc890f` | **`FEAT-044` on the board.** `sw/src/perfcnt.c` gains P10 (PRId, Config and Config1 on all four cores, EBase.CPUNum) and P11 (Config.K0 = 2 makes kseg0 uncached for loads and fetches). `make perfcnt_board_check` now runs all four cores (`+CORES=f`), and `stage0_boot_tb` prints 30 result words. Build: 113,892 LEs, CPU setup +5.499 ns, worst hold +0.075 ns, every corner passes. On the board `perfcnt` passes all eleven tests, three runs out of three, and its values equal simulation's: PRId `0x0049_0101`, Config `0x8000_0083`, Config1 `0x1E98_4C11`, EBase.CPUNum 1-3, and with K0 = 2 no D-cache events or I-cache fills (64/192 and 32 back at K0 = 3). Stage-0 boots and echoes. Every GX150 bench and the `mips32_1`/`mips32_1x4`/`mips32_1x1`/`mips32_1x2`/CP0 benches pass (the CP0 UVM bench under Questa). | KDG |
| 2026-11-21 | `b1f73fbe` | **`FEAT-026` on the board; closed `BUG-052`.** New `sw/src/perfcnt.c` and `make perfcnt_board_check` (`stage0_boot_tb` mode `perfcnt`) test the CP0 performance counters. BUG-052: `fpga_top` took `HREADY` from the address on the bus, not the data phase in progress. With several cores, another core's boot ROM fetch (`i_`) or peripheral access (`d_`) completed a waiting SDRAM data phase early: the fetch returned the previous read's word, or the sequencer took the next transfer's write data. `perfcnt` found it, when core 0 ran a handler from SDRAM while core 1 fetched from the ROM. `HREADY` now follows the data phase, and the APB bridge's `HSEL` waits for the SDRAM side (the bridge has no `HREADY` input). The bfm mode checks 16 overlaps on each port; the old logic fails them. `stage0_boot_tb` also gains `+SQTRACE` / `+SQCYC` sequencer traces. Build: 113,252 LEs, CPU setup +6.149 ns, worst hold +0.106 ns, every corner passes. On the board `perfcnt` passes all nine tests, three runs out of three, and its values equal simulation's: 64/192 then 0/256 D-cache events, 32 then 0 I-cache fills, 41 other-core stores, and Cause `0x0400_8000` (PCI, IP7) in the handler. Stage-0 boots and echoes. Every GX150 bench, the `mips32_1`/`mips32_1x4`/CP0 benches (the CP0 UVM bench under Questa) and the `mips32_1x1`/`mips32_1x2` builds pass; `mips32_1` `verilator_all`'s program-counter reset `UVM_ERROR` and `os_smoke`'s DDR probe fail on the previous commit too. | KDG |
| 2026-11-21 | `70576bb1` | **`FEAT-043` step 2 (closed): line reads and a line buffer for SDRAM #1.** `sdram_256m16_controller` and `sdram_512m16_controller` gain `READ_BURSTS`: one read chains up to that many bursts in its open row, and the last READ auto-precharges. `fpga_top` builds SDRAM #1 with `BURST_LEN = 2`, `READ_BURSTS = 4`, and serves every read from a one-line buffer: a hit has no wait state; a miss reads the 16-byte line from the requested word, which is returned first while the rest streams in. Writes are merged into the buffer. `hvl/sdram_model.sv` accepts a seamless READ (exactly BL clocks after the last). `fpga_top_tb` gains BL2 x4 configurations of both engines, and a late-chain mutant fails them. `stage0_boot_tb` bfm gains a read, write into the line, read back sequence, which fails a mutant without the merge. The build (111,614 LEs, CPU setup +5.863 ns, worst hold +0.084 ns, every corner passes) runs `dctest` on the board three runs out of three, and its cycle counts equal simulation's: uncached LW 2,651 (6,506 originally), cold cached LW 3,319 (7,316 originally). Every GX150 bench, `apb-lint` and the `apb_sdram` unit bench pass. | KDG |
| 2026-11-21 | `4d98afb0` | **`FEAT-043` step 1: a CPU word to SDRAM #1 is one burst of two.** `fpga_top` builds `sdram_256m16_controller` with `BURST_LEN = 2`. The sequencer issues one command per word (`i_cmd_len = 1`): beat 1's write data is the word's upper half while `o_wr_beat = 1`, and read beat 1 is taken from `o_rd_valid` before the response. Bytes and halfwords stay single beats, and SDRAM #2 is unchanged. A word read takes 11 cycles instead of 19, and SDRAM #1 sees half the ACTIVATEs. Build: 111,005 LEs, CPU setup +5.549 ns, worst hold +0.076 ns, every corner passes. On the board `dctest` passes three runs out of three, and its cycle counts equal simulation's: uncached LW 4,465 (was 6,506), cold cached LW 5,185 (was 7,316), SW 4,651 (was 6,322). The board benches pass: `stage0_boot_check` (0 stale reads over random sub-word traffic on both SDRAMs), `stage0_boot_check_cpu`, `uart_echo_check`, `dcache_board_check`, `fetchcpi_board_check`, `hvl_check`, `dport_apb_path_check` and `sdram_refresh_check`. | KDG |
| 2026-11-21 | `1625002b` | **`FEAT-042` explained in simulation.** `sw/src/fetchcpi.c` stores its cycle counts after `DONE_MAGIC` at `0xA1FE_0000` before printing. New `stage0_boot_tb` mode `fetchcpi` (`make fetchcpi_board_check`) checks core 0's instruction refills from SDRAM against the code written there, and reports the kernel cycles and the SDRAM sequencer's cycles per transaction. The simulation gives the board's counts, and a word read costs 19 cycles. Faster SDRAM transactions are `FEAT-043`. The other `stage0_boot_tb` modes pass. | KDG |
| 2026-11-21 | `14a7a37e` | **The D-caches are on by default.** `fpga_top` and `mips32_1x4` `DCACHE_ENABLE` default to 1, after the board test (row below), so `make bit` builds them; `syn/fpga_top_nodc.qsf` now sets 0 for comparison builds, and `stage0_boot_tb` defaults to 1 (`dcache_board_check` builds 0 as `obj_stage0_boot_nodc`). The default build (111,040 LEs, 73 M9K, CPU setup +5.808 ns, worst hold +0.100 ns, every corner passes) prints the stage-0 banner and echoes on the board. `dcache_board_check`, `stage0_boot_check`, `stage0_boot_check_cpu`, `uart_echo_check`, `hvl_check` and `dport_apb_path_check` pass; `dctest` in simulation now gives the board's cycle counts exactly (cold 7,316, warm 2,193, uncached 6,506). | KDG |
| 2026-11-21 | `f2b2e71a` | **D-cache board test (`FEAT-015`).** New `sw/src/dctest.c`, `fpga_top` parameter `DCACHE_ENABLE` (default 0), Quartus revisions `fpga_top_dc`/`fpga_top_nodc` regenerated from the current `fpga_top.qsf`, `make bit REV=...`, and `make dcache_board_check` (new `stage0_boot_tb` mode `dcache`). The D-cache build (111,040 LEs, 73 M9K, CPU setup +5.808 ns, worst hold +0.100 ns, every corner passes) passes all eight tests on the board, three runs out of three, with all four cores running; warm cached loads cost 8.56 cycles in the loop against 25.41 uncached, matching simulation. | KDG |
| 2026-11-19 | `8b787853` | **Run control: cores 1-3 stay in reset until core 0 releases them.** `fpga_top` builds `mips32_1x4` with `CORE_RUN_RESET = 4'b0001`; core 0 writes `START_PC[n]` (`0xBFFE_0080 + 4n`) and sets bit n of `CORE_RUN` (`0xBFFE_00C0`). `sw/startup/crt0.S` sends a released core to its `START_PC`, or to `park` if it is 0; stage-0 `main` releases nobody, so held cores make no bus requests. `hvl/stage0_boot_tb.sv` checks that a held core never fetches and lets a secondary read only its `START_PC`; `+CORES=2` releases core 1 by forcing `CORE_RUN`. `stage0_boot_check`, `stage0_boot_check_cpu` and `uart_echo_check` pass. The wake-up register TODO in `fpga_top.sv` is removed. | KDG |
| 2026-11-19 | `5f07b0cf` | **Run control on the board.** Rebuilt with it (106,091 LEs, CPU setup +5.862 ns, worst hold +0.072 ns, every corner passes): the stage-0 banner and echo work, and `fetchcpi` gives exactly the same cycle counts as with cores 1-3 in `park`, so the parked cores were not slowing core 0 (`FEAT-042`). | KDG |
| 2026-11-19 | `69a222bf` | **FEAT-039 board test.** New `sw/src/fetchcpi.c`: builds the `mips32_1x4` `fetch_cpi` kernels as machine code in SDRAM (physical `0x0010_0000`, written through kseg1), runs each cold and warm through kseg0 (K1-K4) or kseg1 (K5, K6), times them with CP0 Count and prints CPI on the UART. Build it into the boot ROM with `make bit ROM_PROGRAM=fetchcpi`. Warm cached CPI on the board: K1 1.51, K2 1.49, K3 1.99, matching simulation; K4 2.93 and uncached K5/K6 21.8/29.0 are slower (`FEAT-042`). | KDG |
| 2026-11-19 | `a54a7d5b` | **Closed `BUG-051`: no stray `Z` on the UART.** `apb_peripherals.sv` built `apb_uart` with `TX_HEARTBEAT = 1`, a debug ping that sends `count[7:0] ^ 0xA5` each time a 24-bit counter wraps: 0xFF ^ 0xA5 = 0x5A (`Z`) every 2^24 cycles, 0.671 s at 25 MHz. It is now 0 (the parameter's default). The LED heartbeat has the same period, which first pointed at board coupling; moving it to D2 did not change the Zs, which is how the ping was found. On the board the port now carries only the banner and the echo (20 s checked). 105,863 LEs (71 %), CPU Fmax 29.22 MHz (25 MHz clock), worst hold +0.107 ns, every corner passes; `stage0_boot_check` and `uart_echo_check` pass. | KDG |
| 2026-11-19 | `a3a8b11e` | **Closed `HW-004`: the board needs its DC5V barrel jack.** On the USB-C "USB POWER & USART" connector alone the FPGA stays in reset (broken JTAG chain, TDO all zeros); with 5 V on the jack JTAG reads `028040DD` and image `07adc2b7` configures. This board revision also carries a CH340 USB UART on `V21_TX`/`W22_RX`, which the V01 documents in `doc/` do not show; `apb_uart` moves to it (`O_UART_TXD` V21, `I_UART_RXD` W22 with a pull-up), freeing J4 pins 21/23. The `O_LEDS[0]` heartbeat counter never counted (declared, never incremented); it now counts on the 25 MHz clock. Rebuilt with these and the `mips32_1` BUG-043 reset change (`06a10826`): 105,841 LEs (71 %), CPU Fmax 29.85 MHz (25 MHz clock), worst hold +0.100 ns, every corner passes. **First program run on the board:** the stage-0 banner and echo work over the CH340; a stray `Z` every 0.671 s is open (`BUG-051`). | KDG |
| 2026-11-19 | `30eed91d` | **Closed `HW-023`: the microSD block buffer is one M9K.** `sd_sdio_core` read its 128 x 32 buffer through three asynchronous ports (APB, transmit setup, transmit loop), so Quartus built it from registers. It now has one write port and one registered read port, shared in time: the firmware pointer while idle (it settles a cycle before each APB access phase) and the engine's prefetch address while busy; `ST_DAT_WSETUP` waits until word 0 is on the read port. `sd_sdio_core` drops from 5,329 LEs and 4,364 registers to 466 and 269 plus one simple dual-port M9K; the image is 105,567 LEs (70 %), CPU setup +5.513 ns (Fmax 29.0 MHz), hold +0.110 ns. `apb_sdcard_tb` passes 46/46 (CMD24 write, CMD17 read-back, buffer read-back over APB). Not programmed. | Kyle D. Gilsdorf |
| 2026-11-19 | `07adc2b7` | Rebuilt with the `mips32_1` FP adder fix (`BUG-050`) and SWL/SWR byte beats (`BUG-038`): 110,333 LEs (74 %), CPU setup +5.388 ns (Fmax 28.89 MHz), hold +0.087 ns (Fast 1200mV -40C), default seed, every corner passes. Not programmed. | Kyle D. Gilsdorf |
| 2026-11-19 | `03531744` | Rebuilt with the `mips32_1` FPU fix (`BUG-049`, `de78720c`): 109,936 LEs (73 %), CPU setup +6.052 ns (Fmax 29.46 MHz), hold +0.122 ns, default seed, every corner passes. `hdl/fpga_top.sv` comments now give the 2026-11-18 header map: Pmod SF3 and the CP2102 on J4/CONN A (UART balls A17/C16/B15), Tang SDRAM #2 and the iCESugar microSD on J5/CONN B. Not programmed. | Kyle D. Gilsdorf |
| 2026-11-19 | `5dec9dd2` | **Carrier pin map follows the real headers; iterative divider; board ready to order.** (1) The QMTECH headers carry FPGA I/O on pins 7-60 (1-2, 5-6, 61-62 GND; 3-4 3V3; 63-64 VIN), not 5-58, and the stacked boards put carrier CN1 on J5 (U5) and CN2 on J4 (U4); the iCESugar Pmods number their second row backwards. The FPGA pins moved instead of the PCB: `syn/fpga_top.qsf` (67 locations) and `snes/syn/snes_board_top.qsf` follow the new map, and the J4/J5 tables, the block diagram and `doc/carrier_board_layout.svg` are regenerated. (2) The rebase onto `b20f07f5` (MFHI/MFLO) made the combinational divider live: 84 % LEs, -159.9 ns setup. `mips32_1` now divides in `alu_divide` (one bit per clock, EX held 33 cycles); the fit is back to 109,869 LEs (73 %), CPU setup +5.600 ns (Fmax 29.07 MHz), hold +0.134 ns, default fitter seed. `stage0_boot_check`, `stage0_boot_check_cpu` and `uart_echo_check` pass. (3) The carrier regulator is an AMS1117-3.3 (core-board VIN is 5 V), JLCPCB assembly files are generated, and the release passes ERC/DRC/parity. Not programmed. | Kyle D. Gilsdorf |
| 2026-11-18 | `ca879efb` | **Stage-0 echo no longer traps; UART checked end to end.** `sw/` built `-march=mips32r2`, so GCC compiled the `(char)` cast in `uart_getc_blocking` to `SEB`; `mips32_1` does not implement the Release 2 `SPECIAL3` instructions and raises Reserved Instruction (ExcCode 10) for them, so on the first received byte core 0 went to the BEV general vector and the echo stopped. `sw/` now builds `-march=mips32`; neither image contains a `SPECIAL3` word. New `make uart_echo_check` (see **Stage-0 Boot Check**) decodes the UART pins at 9600 8N1 and found the fault; it passes with the fix, and `stage0_boot_check` and `stage0_boot_check_cpu` still pass. `make bit` rebuilt the SOF with the fixed image: 105,773 LEs, every corner meets timing (setup +6.646 ns, hold +0.144 ns). Not programmed. | Kyle D. Gilsdorf |
| 2026-11-07 | (pending) | `FEAT-003`: `fpga_top.qsf` lists `mips32_1x4_irq_ctrl.sv`, which serves `0x1FFE_0000-0x1FFE_00FF` inside `mips32_1x4`. With the `mips32_1` load and interrupt fixes from the same work, `make stage0_boot_check_cpu` passes all three runs. A Quartus 18.0 fit of this design takes 100,849 LEs, 30,584 registers and 414,720 memory bits, with worst setup slack +4.709 ns and worst hold slack +0.087 ns; it has not been programmed. `stage0_boot_tb` recorded `ex_pc` on bubbles too, so its park check depended on the cycle a run ended; it now records only valid instructions. | KDG |
| 2026-11-01 | (pending) | **BUG-029 resolved:** while the instruction and data ports requested SDRAM in the same idle cycle, the instruction request won but the data port still saw `HREADY=1`; its address was dropped and its data phase could sample the previous read register. `w_d_HREADY` now stays low for the losing data request. The GX150 BFM issues back-to-back concurrent traffic, fails on any SDRAM shadow mismatch, and passes with 0 stale reads and 0 SDRAM protocol violations; SDRAM #2 region tests also pass without idle spacing. | Kyle D. Gilsdorf |
| 2026-11-01 | (pending) | **BUG-026 resolved:** instruction refill address phases now remain asserted until HREADY, while data requests enter their data phase immediately after acceptance. GX150 glue now returns SDRAM and APB readiness/data in the proper response phase and samples SDRAM write payload in the data phase; byte stores use the correct lane bit. Standalone master-phase smokes pass, and `make stage0_boot_check` passes with the UART BAUD APB write/read round trip. The normal single- and four-core arbiter paths capture instruction words without mismatch; software boot remains blocked by BUG-028, with SDRAM replay tracked by BUG-029. | Kyle D. Gilsdorf |
| 2026-11-01 | (pending) | **BUG-023 resolved:** the bridge tested `PREADY` on the first `ST_ENABLE` edge, when registered `PENABLE` was still low; with the APB cluster's always-ready response, the same edge asserted and cleared `PENABLE`, so Quartus removed the APB access logic. Completion now requires `PREADY && r_penable`. The GX150 `dport_apb_path_check` passes through `data_memory`, the four-master arbiter, the peripheral decode and the bridge at `0x1000_0080`. Quartus 18.0 synthesis, fit and STA pass; the fitted design retains 30,031 registers (99,228 LEs), with +0.070 ns worst setup and +0.166 ns worst hold slack. Full core boot remains blocked by `BUG-026`, `BUG-028` and `BUG-029`. `BUG-023` removed from `ISSUES.md`. | Kyle D. Gilsdorf |
| 2026-11-01 | (pending) | **FEAT-023 complete:** registered the CP0 sparse read mux at the RD/EX boundary, preserving MFC0 pipeline latency and forwarding same-edge CP0/TLB updates; parallelized the fully associative MMU match/result reduction after TimeQuest exposed the DMMU path as the new critical path. Restored the PLL CPU output to 25 MHz and updated CPU/APB/SDRAM #1 clocks, UART baud timing, board constraints and simulation models. Four directed CP0 read-path cases pass; `hvl_check`, `stage0_boot_check` and the MMU randomized lookup test pass. Quartus 18.0 post-fit/STA: 25 MHz CPU Fmax 25.5 MHz, worst setup +0.777 ns and minimum hold +0.167 ns; 50 MHz SDRAM #2 setup/hold also pass. TimeQuest still reports unconstrained paths and unmatched reset/PS2 filters; APB logic is absent from the fitted netlist (`BUG-023`), and the clock is not yet hardware-validated. `FEAT-023` removed from `ISSUES.md`. | Kyle D. Gilsdorf |
| 2026-07-03 | `1a906efc` | Created; **reduced the CPU/main clock 25→20 MHz** (50 ns period) to close timing — the ~64 ns combinational MFC0/CP0 read path violated the 40 ns budget at 25 MHz (−25 ns setup); at 20 MHz the worst corner is **+8.4 ns** (Slow 1200mV 100C), all corners PASS (~20% CPU-speed cost; 25 MHz restore = pipeline the CP0 read path, tracked in Future Work); bitstream generated & validated | Kyle D. Gilsdorf |
| 2026-07-21 | `2f21d0f6` | Board-projects documentation refresh (README wording, multi-board commit) | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Consolidated `doc/io_board_plan.md` + `doc/j4j5_pinout.md` into this README (generator retired); removed HyperRAM; added 2nd SDRAM (J4/CONN A, Tang PMOD, **64 MB** dual-particle) via `sdram_512m16_controller` (COL=10, A9 = die-select) behind `apb_sdram` at **slot 6**, clocked at 50 MHz through a toggle-handshake **CDC**; **256 Mbit `sdram_256m16_controller`** (ROW=13, COL=9) done; implemented `apb_sdcard` (**slot 7**, 4-bit SDIO; lint + smoke); `apb_ps2` mouse instantiated; **reordered APB slots** to the intended map (uart=2, i2c0=3, i2c1=4, mouse=5, sdram=6, sdcard=7); **port-map verified** across all 7 `fpga_top` instantiations; SD_CLK ball → **E22**; added **Pmod SF3** flash pins on J5/CONN B (idle-tied); redid the memory map (RTL comments + README) | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Corrected stale 25 MHz → 20 MHz across board HDL + docs; fixed UART baud (`apb_uart` CLK_FREQ 25→20 MHz, target 9600) and SDRAM #1/#2 controller `CLK_HZ` (25→20 MHz — refresh/timing cycle counts); assigned UART TX/RX on J5/CONN B (AE22/AF22) for a USB-UART Pmod | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Added board HVL verification suite — `hvl/sdram_512m16_controller_tb.sv` + `hvl/apb_sdram_cdc_tb.sv` aggregated by `hvl/fpga_top_tb.sv` (11/11 checks PASS; full-SoC smoke gated behind `FPGA_TOP_SMOKE`); documented the **SDRAM Burst Support** design-gate ladder (Gates 1–5, planned) | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Reviewed idle / unconnected I/O — confirmed all such balls are held safe by `RESERVE_ALL_UNUSED_PINS = "AS INPUT TRI-STATED"`; Pmod SF3 flash pins assigned (bank 4) + idle-tied in `fpga_top` (CS# high, CLK low, IO Hi-Z) pending `apb_spi_nor`; LCD/beep/IR footprints tied off (pins unassigned — assignment tracked in Future Work); Warning 15706 confirmed benign (VGA/UART/microSD drive real outputs) | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Trimmed the APB peripheral set: **removed both I²C buses** (`apb_i2c`, slots 3+4) and **scrubbed PS/2** keyboard + mouse (`apb_ps2_controller`, slots 1+5) — dropped the instances, the `fpga_top`/`apb_peripherals` ports, the IRQ sources (`o_irq` now just microSD), and the I²C/PS-2 IP from the QSF source list; reserved slots 1/3/4/5 now return PSLVERR. Documented the **Pmod USBUART** (Digilent 410-212, FT232RQ) as the UART on CONN B pins 11–12 (AE22/AF22) in the pinout table + planning spec. Verilator lint clean | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Removed the HD44780 **LCD** (`fpga_top` ports + tie-offs, QSF/README refs). **Added `apb_spi_nor` at slot 3** — an `apb_spi` master (→ `spi_master`) driving the Pmod SF3 QSPI NOR in single-bit SPI mode (SC=8, SA=32 for 4-byte/32 MB addressing, SD=32, mode 0, **5 MHz SCLK = PCLK/4** — the `spi_master` half-period counter needs SCLK ≤ PCLK/4); replaced the flash idle tie-off in `fpga_top` with real wiring (DQ0=MOSI, DQ1=MISO, DQ2/DQ3=WP#/HOLD# held high); added `apb_spi` + `spi_master` to the QSF source list. Verilator lint clean; checker suite 11/11 PASS | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Doc reorg: pulled the planning-spec "Peripheral set" up to a top-level **Peripheral Set** section immediately after the **Peripheral Address Map** (so addresses and per-peripheral descriptions read together), tagged each APB peripheral's heading with its slot, dropped the removed-PS/2 narrative from the main content (now only in this history), and renumbered the remaining planning-spec sections §4–§10 → §3–§9 (fixing the one `see §N` cross-ref) | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Unified the address map: merged the planning-spec "Memory hierarchy & physical map" (target contiguous layout, BW/latency tier table, ~96 MB total, R3000 kseg note) into the board **Memory Address Map**, making current (SDRAM #2 = APB slot-6 window) vs. target (SDRAM #2 @ `0x0200_0000`) explicit; created a top-level **Address Map** section with **Memory Address Map** + **Peripheral Address Map** subsections (Peripheral Set stays its own section); removed the redundant planning-spec memory section and renumbered §3–§9 → §2–§8 (cross-ref → §3) | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Corrected the UART adapter: it is a **CP2102 USB-to-TTL serial module** (Silicon Labs CP2102, common "STC"-type), **not** the Digilent Pmod USBUART (FT232RQ) previously documented. Updated the peripheral map, §UART (USB-powered → only TXD/RXD/GND wired, VCC left open; 3.3 V logic — watch 5 V-jumper variants), status note, pin budget, SI note, CONN B pinout, and the QSF/`fpga_top` comments. No RTL or pin change (still `O_UART_TXD`=AE22, `I_UART_RXD`=AF22, slot 2) | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Mapped the CP2102 UART — a **5-pin single-row module `[3V3, TXD, RXD, GND, +5V]`** — onto **one side (odd row) of CONN B: pins 11/13/15/17/19**. USB-powered (3V3/+5V are module *outputs*): PIN2 TXD → `I_UART_RXD` (AD20), PIN3 RXD → `O_UART_TXD` (AF20), PIN4 GND → **`O_UART_GND`=0** (AE19 — the shared-ground path, since the ball isn't a GND rail), PIN1 3V3 → AE22 (unused input), PIN5 +5V → AC19 **no-connect / DO NOT INSERT** (5 V would damage the 3.3 V ball). Added the `O_UART_GND` port + tie-off; set the QSF locations + reserve notes; updated §UART + the CONN B pinout. Slot 2 unchanged. | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | CONN A/B pinout tables: renamed the **Pin** column → **CONN Pin** and added a **PMOD Pin** column (the plugged-in module's own pin), populated from the module-pin text in each description (`J1.n` for the microSD/SF3 Pmods, `PINn` for the CP2102) and pulled out of the descriptions. SDRAM #2 (Tang PMOD) module-pin cells left blank pending that module's pinout | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Filled the SDRAM #2 PMOD Pin cells from the **Tang SDRAM V1.1** module pinout (connector `P1`, 2×20): it plugs onto CONN A pins **5–44** with module pin N → CONN A pin N+4 (verified signal-by-signal). Confirms VIN (`P1.11`) → pin 15/`O_CA_VIN` and GND (`P1.12`) → pin 16/`O_CA_GND`; clarified those two row descriptions. Flagged that the module is **not** MiSTer-SDRAM-V3.0-compatible (pins 29–32 differ) | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Re-mapped the **Pmod SF3** as its true **12-pin 2×6** on CONN B **pins 5–16** (J1.1→pin 5, top row odd): CS/DQ0/DQ1/CLK = J1.1–4, DQ3/HOLD# = J1.7, DQ2/WP# = J1.8; **VCC (J1.6/12) + GND (J1.5/11) → carrier 3V3/GND** (not FPGA I/O); J1.9/10 = NC. Flash balls moved (CLK AF25→AE22, DQ1→AE23, DQ2→AD21, DQ3→AF25). **Relocated the CP2102** to pins 17–25 to clear the overlap (`I_UART_RXD`→AC19, `O_UART_TXD`→AE18, `O_UART_GND`→AC18). Updated `fpga_top`, QSF, and the CONN B pinout | Kyle D. Gilsdorf |
| 2026-07-23 | `7933274b` | Reviewed Quartus Warning 10850 (boot-ROM init file shorter than memory) — confirmed benign/intentional: the stage-0 program is 114 words in a 16,384-word (16 KB) ROM sized with headroom; unused words initialize to zero and are never executed (`0x0` = MIPS NOP); no action taken (padding the init file to full depth or suppressing the message ID would add bloat / hide a message class for no functional gain) | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Finalized the direct-plug module set and mapped the two iCESugar Pmods. **microSD** is now the **iCESugar Pmod-SDCARD v1.0** (4-bit SD, no card-detect) on CONN A pins **47–58** — re-mapped the QSF microSD block + CONN A pinout to its J1 pinout (DAT3/CLK/DAT1/DAT0/CMD/DAT2) and removed `I_SD_CARD_CD` (tied present in `fpga_top`/`apb_peripherals`, `apb_sdcard` slot 7). **VGA** is now the **iCESugar Pmod-VGA v1.1** (74HCT245-buffered 12-bit R-2R ladders → DE-15) on CONN B pins **27–50** (J2 = R/B on 27–38, J3 = G/HS/VS on 39–50) — added the 14 `O_VGA_*` QSF locations + CONN B pinout rows. Verilator lint clean; checker suite 11/11 PASS | Kyle D. Gilsdorf |
| 2026-07-24 | `7933274b` | Reframed the board model from "custom I/O daughterboard" → **bare QMTECH core board + direct-plug modules + passive power carrier**. Removed the CONN A hard power-drive balls (`O_CA_VIN`/`O_CA_GND`/`O_SD_VCC`/`O_SD_GND`) from `fpga_top`, the QSF, and the smoke TB — module VCC/GND now come from the carrier (3V3 regulated locally from VIN), not FPGA I/O; dropped the stale lowercase QSF aliases. Added a **Carrier Board** section (CN1–CN8 connector map, gender adaptation — J4/J5 female ↔ male Pmods + female Tang, power distribution), reframed the title / planning-spec heading / status note / §1 / §4, and rebuilt the pin budget (**93/108 header positions placed → 15 spare**). Title + narrative no longer reference a daughterboard PCB | Kyle D. Gilsdorf |
| 2026-07-24 | `0d7ac12f` | Added a **Module Wiring & Power Map** section (before Revision History): an ASCII connector map of what docks on which J4/J5 pins, a power-routing table + Rail A/B/C flow diagram answering where power comes from (core-board DC input → on-board regulators for FPGA/SDRAM #1; VIN pins 63–64 → carrier 3V3 buck for the modules; CP2102 self-powered over USB), the hard-rules callouts (no module power from FPGA pins, don't load the 3V3 end-rail, CP2102 +5V do-not-insert), and a per-module wiring summary table | Kyle D. Gilsdorf |
| 2026-07-24 | `0d7ac12f` | Added a to-scale carrier-board layout drawing (`doc/carrier_board_layout.svg`, SVG) — top view with CN1/CN2 mating J4/J5, every module socket placed at its true header pin range, power rails, and the VIN→3V3 buck + distribution bus — and embedded it in the **Carrier Board** section. Geometry is to scale (67.1 × 84.1 mm, 2.54 mm pitch); power routing, mounting holes, and module-body depths are indicative pending fab | Kyle D. Gilsdorf |
| 2026-07-24 | `2022e7cc` | Added a top-level **`fpga_top` block diagram** (`doc/fpga_top_diagram.svg` + rasterized `.png`) generated from the RTL — quad-core `mips32_1x4` (i_/d_ AHB-Lite), boot ROM, SDRAM #1 sequencer + `sdram_256m16_controller`, AHB→APB bridge, and the `apb_peripherals` cluster (slots 0/2/3/6/7) fanning out to the external devices, with `sys_pll` clock domains (20 MHz / 50 MHz CDC) color-coded — and embedded the PNG at the top of the README | Kyle D. Gilsdorf |
| 2026-10-24 | (pending) | **SDRAM refresh interval verified (`VER-004`).** The refresh timer in `sdram_256m16_controller`, `sdram_512m16_controller` and the board copy of `sdram_hy57v641620_controller` wrapped after `C_REFI + 1` clocks, so the average interval was 7,850 ns for SDRAM #1 at 20 MHz and 7,820 ns for SDRAM #2 at 50 MHz, over the 7,812.5 ns that 8,192 refreshes per 64 ms allow; it now wraps after `C_REFI` clocks (7,800 ns). Added `hvl/sdram_refresh_tb.sv` and `make sdram_refresh_check`, which fails the old timer and passes the new one under back-to-back traffic. Fixed the Makefile's `tools.mk`, boot-ROM and OpenOCD paths, which were one directory short after the move to `cyclone_iv/`. | Kyle D. Gilsdorf |
| 2026-10-27 | (pending) | **Quad-I/O SPI NOR path (`FEAT-011`).** `apb_spi_nor` (slot 3) now drives all four SF3 DQ lanes through per-lane tristates in `fpga_top` (weak pull-ups on in the QSF). Out of reset it is single-lane SPI as before. Its QSPI register (`0x1000_00E4`) selects 1-1-4 and 1-4-4 reads, 0-31 dummy clocks and a held-CS burst, in which each start reads one more word: a held 1-4-4 burst reads 4 KB in about 1.6 ms of SCLK time at 5 MHz, against 14.7 ms one word at a time. See the SPI-NOR flash section for the stage-0 sequence. Verified with a pin-level flash model in `spi_master_tb` and `apb_spi_tb`. Quartus cannot build the project in place (`BUG-020`); a scratch copy with the source paths resolved and `math_common_pkg.sv` added meets timing at every corner (worst setup +3.822 ns Slow 1200mV 100C, hold +0.166 ns; 96,488 LEs, 64%). Removed the QSPI item from Future Work. | Kyle D. Gilsdorf |
| 2026-10-27 | (pending) | **Burst SDRAM, Gates 1-4 Complete (`FEAT-013`).** Both SDR controllers take `BURST_LEN` (SDRAM #1 stays at 1), and `apb_sdram` exposes bursts of up to 8 words on SDRAM #2 (WDATA push / RDATA pop, `CTRL.LEN_LOG2`, burst STATUS fields; see **SDRAM Burst Support**). New `hvl/sdram_model.sv` (behavioral SDRAM with protocol and timing checks) backs the rewritten `sdram_512m16_controller_tb` and `apb_sdram_cdc_tb`; `fpga_top_tb` runs 11 configurations under Verilator (`make hvl_check`, 165 checks), and `make sdram_refresh_check` adds 8-word bursts. A scratch copy of the Quartus project (the in-place build is `BUG-020`) meets timing at every corner (worst setup +4.742 ns, hold +0.166 ns), but in that netlist the AHB-to-APB bridge's PENABLE is stuck at 0 and every APB slave's register file is removed. So the board build does not yet contain the APB peripheral logic, the new burst buffers included. | Kyle D. Gilsdorf |
| 2026-10-30 | (pending) | **Quartus project builds in place (`BUG-020`).** The QSF source paths were one directory short after the move to `cyclone_iv/` (`20aef757`), so 161 of the 168 file entries were missing; they now point at `../../../../../iadtm_ip/`. The QSF also gains `math_common_pkg.sv`, which 25 of its sources import, and `fpga_top`'s boot-ROM `HEX_FILE`, which Quartus resolves from `syn/`, gains the same missing `../`. `make bit` now completes: 96,578 LEs (64 %), every corner meets timing (worst setup +3.131 ns Slow 1200mV 100C, hold +0.167 ns Fast 1200mV -40C), and the boot ROM loads its 124-word image. The in-place netlist reproduces `BUG-023` (`u_d_bridge|r_penable` stuck at GND). Updated **Timing Closure Results**. | Kyle D. Gilsdorf |
| 2026-10-30 | (pending) | **Boot ROM in M9K (`FEAT-014`).** `boot_rom_ahb` registered the word address with an asynchronous reset and read the array combinationally from it, which Quartus 18.0 does not map to block RAM, so the boot ROM was built in logic (365 LUTs and 10 registers, with the 124-word image folded into them). It now reads the array at the address-phase clock edge into a register with no reset, which Quartus infers as an M9K ROM (`altsyncram`). `fpga_top` sizes it to the documented 16 KB (`DEPTH_WORDS = 4096`, 16 M9K blocks; the module default of 16 K words would take 64), and the instruction-port decode now selects all of 0x1FC0_0000-0x1FC0_3FFF (`HADDR[31:14]`), where `HADDR[31:12]` selected only the first 4 KB. Scratch fit, against a scratch baseline that reproduces the in-place `BUG-020` build exactly: 96,578 to 96,078 LEs, 0 to 16 of 720 M9Ks (131,072 bits), 29,396 to 29,386 registers; every corner still meets timing (worst setup +3.961 ns Slow 1200mV 100C, hold +0.167 ns Fast 1200mV -40C) and the fitter and TimeQuest report no new warnings. New `make boot_rom_check` in `mips32_1x4` checks the ROM against a reference model at 4 K and 16 K words, on a tracked 600-word fixture and on the stage-0 image, and catches 11 of 11 mutants; the old RTL passes it except while reset is asserted, where it returned word 0 (no master samples `HRDATA` then). No cache structure was left in logic: `icache_4kb` has been a passthrough since `7ccc556b`, and `ahb_direct_mapped_cache`, listed in the QSF, is used only by `mips32_1x2`; a block-RAM I-cache moves to `FEAT-015`. Found on the way: `BUG-025` (the stage-0 image cannot run from the ROM) and `HW-023` (the microSD block buffer is built from registers). | Kyle D. Gilsdorf |
| 2026-10-31 | (pending) | **SDRAM engines moved to shared IP (`FEAT-034`).** `sdram_256m16_controller.sv` and `sdram_512m16_controller.sv` moved from `hdl/` to `iadtm_ip/units/peripheral/sdram/hdl/`, where `apb_sdram`'s `SD_256M16`/`SD_512M16` options already expected them, with header fixes only (they no longer point readers at the unit's different, minimal `sdram_hy57v641620_controller`). The QSF, `make hvl_check` and `make sdram_refresh_check` now read them from there; the board keeps its own `hdl/sdram_hy57v641620_controller.sv`. Rerun on Verilator 5.052: `hvl_check` 11 / 11 PASS and `sdram_refresh_check` 5 / 5 PASS, output identical to the runs before the move. | Kyle D. Gilsdorf |
| 2026-10-31 | (pending) | **Stage-0 image built for the boot ROM, ROM decoded on both CPU ports (`BUG-025`).** `sw/` now links at `0xBFC0_0000` with the build-id note discarded, builds `-EL -mno-abicalls -fno-pic -G0` (the core is little-endian and nothing sets `$gp`) and writes little-endian hex words; `crt0.S` parks cores 1-3, sets up core 0's stack, `.data` and `.bss` in the top 64 KB of SDRAM #1 and reserves the BEV vectors; `main.c` uses the UART at slot 2 through kseg1. See **Stage-0 image** under the memory map and [`sw/README.md`](sw/README.md). `fpga_top` adds `u_boot_rom_data`, a second copy of the 16 KB ROM on the data port, and both ports' ROM read data selects are registered at the accepted address phase, because `mips32_1` samples `HRDATA` after the arbiter has dropped `HSEL`: the live select had fed SDRAM data to every instruction fetch from the ROM. New `BOOT_ROM_HEX` parameter for both copies. `make bootrom_sync` now always rebuilds the image. New `make stage0_boot_check` (see **Stage-0 Boot Check**): PASS, six of six decode mutants caught. Scratch Analysis & Synthesis against the same project with the previous `fpga_top`: both copies infer `altsyncram`; 131,072 to 262,144 memory bits, 108,146 to 108,112 LEs, 29,386 to 29,388 registers; not fitted. Booting the cores found `BUG-026`, `BUG-027`, `BUG-028` and `BUG-029` (see **Known Issues**). | Kyle D. Gilsdorf |
| 2026-10-31 | (pending) | **PLL runs with KEY0 released (`BUG-027`).** `fpga_top` drove `sys_pll`'s active-high `areset` straight from `I_RST_N`; KEY0 has a 4.7 kΩ pull-up (R17) and SW1 grounds it, so the PLL, and through `locked` every clock domain, stayed in reset unless KEY0 was held down. `areset` is now `~I_RST_N`: KEY0 resets the design while pressed (see **Reset Structure**). `hvl/stage0_boot_tb.sv` now holds KEY0 for 2 µs from power-up, then releases it, and checks that the PLL stays unlocked while KEY0 is held and is locked at the end; `make stage0_boot_check` passes, and the old polarity fails both checks. | Kyle D. Gilsdorf |
| 2026-12-22 | `312461a6c` | **CP1 multi-cycle constraint limited to the FP arithmetic.** `syn/fpga_top.sdc` gave 25 clocks to every path from `ex_mem_address`, `ex_cp1_*`, `ex_fp_*` and the FPRs, so loads, stores, FP register moves and compares were not checked at one clock. It now names the arithmetic's output nets (552 pins on the four cores), with a critical warning if one is missing. Quartus 18.0 build (not programmed): 123,347 logic elements (82%), worst setup slack +3.952 ns at 25 MHz (27.74 MHz, slow 100C), hold +0.095 ns (fast -40C). On that netlist the worst path from `ex_mem_address` has +3.978 ns; the old constraint reported +963.978 ns. |
| 2026-12-25 | `47822658` | **Built with `mips32_1x4`'s `ahb_n_to_1_arbiter`; `VER-064` closed.** `make bit` at `main` (Quartus 18.0) completes after two `mips32_1` fixes for Quartus 18.0 (CHANGELOG 7.64): 123,513 LEs (82 %), 37,772 registers, worst setup +4.540 ns at Slow 1200mV 100C (CPU Fmax 28.2 MHz), worst hold +0.075 ns at Fast 1200mV -40C. `sdram_refresh_check` (no 64 ms span over) and `stage0_boot_check` (bfm) pass, as does `stage0_boot_check_cpu` (stage0 on core 0 and on core 1, `dport_test`). `VER-064`'s other items had passed before (CHANGELOG 4.29, 4.69, 5.52, 6.50). Not run on the board. Updated **FPGA Resources**, **Project Status** and **Timing Closure Results**. |
