# HVS HYVISION PCIE-OPT01 — Hardware Reference

**Board:** HVS HYVISION PCIE-OPT01 REV F  
**Device:** Xilinx XC7K70T-1FBG676 (or -2) — Kintex-7, 676-ball FBGA  
**Toolchain:** Vivado 2023.2  
**Path:** `iadtm_fpga/Xilinx/XCK70T/`

---

## Directory Layout

```
XCK70T/
├── doc/                    ← this file; board reference and XDC data
├── hdl/                    ← synthesizable RTL (SystemVerilog)
│   ├── fpga_top.sv         ← top-level integration module
│   ├── pcie_bar0_loopback.sv  ← PCIe BAR0 scratchpad (AXI-S 64-bit)
│   └── ddr_arb.sv          ← DDR2 arbiter (3-port: CPU instr/data, PCIe)
├── hvl/                    ← simulation testbenches
│   ├── ddr_arb_tb.sv       ← 21 directed tests (all 8 word_sel lanes)
│   └── fpga_top_tb.sv      ← top-level stub (clock + reset stimulus)
├── ip/                     ← Vivado IP cores (.xci)
│   ├── ddr2/               ← mig_7series_0 v4.2 (import mig_b.prj)
│   ├── pcie/               ← pcie_7x_0 v3.3 (Gen2 ×4)
│   └── sfp/                ← gtwizard_0 (CPRI 2.5 Gbps — disabled)
├── syn/                    ← timing constraints
│   └── fpga_top.xdc        ← pin assignments, IO standards, timing
├── Makefile                ← build targets: synth / pnr / bit / sta
└── build.tcl               ← Vivado Tcl build script
```

---

## 1. Board Overview

The HYVISION PCIE-OPT01 is a PCIe carrier card for the Xilinx Kintex-7 XC7K70T.
It provides a PCIe Gen2 ×4 host interface, 256 MB DDR2 SDRAM, dual SFP optical
cages, and a general-purpose user I/O header.

### 1.1 Component Inventory

| Ref | Component | Details |
|-----|-----------|---------|
| U1 | FPGA | Xilinx XC7K70T-1FBG676 (or -2), Kintex-7, 676-ball FBGA, 1.0 mm pitch |
| U2 | DDR2 SDRAM | 256 MB on-board, 32-bit data bus (4× 64 Mbit ×8 devices), DDR2-800 |
| U3 | SPI Flash | Configuration flash (SPI); stores FPGA bitstream |
| J1 | PCIe edge | PCIe ×4 gold-finger edge connector (half-height, half-length) |
| J2 | SFP upper | SFP/SFP+ cage — linked to GTX Quad 115 channel 0 |
| J3 | SFP lower | SFP/SFP+ cage — linked to GTX Quad 115 channel 1 |
| J4 | JTAG header | **6-pin, 1.25 mm pitch, Molex PicoBlade** on PCIe bracket (signals: VCC 3.3 V, GND, TCK, TMS, TDI, TDO — pin order undocumented, use `doc/jtag_pin_finder.py` or multimeter to identify) |
| J5 | User I/O | 2.54 mm header — UART0 TX/RX and general-purpose I/O |
| SW1 | User switch 1 | Active-high input (D19); currently unconnected in firmware |
| SW2 | System reset | Active-high input (C19); asserts MIG reset + MMCM reset |
| D3 | DIP LED red | E15 — DDR2 calibration complete |
| D4 | DIP LED yellow | E16 — PCIe link up |
| D5 | DIP LED red | E17 — SFP track data |
| D6 | DIP LED yellow | E18 — Heartbeat |
| D7 | SMD LED | F25 — SFP upper cage LOS |
| D8 | SMD LED | G25 — DDR2 calibration watchdog timeout |
| D9 | SMD LED | E25 — SFP lower cage data lock |
| D10 | SMD LED | E26 — SFP upper cage data lock |
| D5 | SMD LED | D26 — DDR2 calibration complete |
| D3 | SMD LED | D25 — PCIe link up |
| D6 | SMD LED | C26 — MIG UI clock out of reset |
| D4 | SMD LED | C21 — Heartbeat (~0.75 Hz) |

---

## 2. Power Supply

The board is powered entirely from the PCIe slot. No external power connector is required.

| Rail | Voltage | Source | Primary Consumer |
|------|---------|--------|-----------------|
| VCCINT | 1.0 V | On-board DC-DC from 12 V PCIe | Kintex-7 FPGA core |
| VCCAUX | 1.8 V | On-board LDO from 3.3 V PCIe | FPGA auxiliary logic, PLLs |
| VCCO | 3.3 V | PCIe slot 3.3 V | FPGA general-purpose I/O banks |
| VCCBRAM | 1.0 V | Same rail as VCCINT | Block RAM |
| VCCGTX | 1.0 V | Dedicated LDO | GTX transceiver channels |
| MGTAVTT | 1.2 V | Dedicated LDO | GTX TX/RX termination |
| MGTAVCC | 1.0 V | Same as VCCGTX | GTX PLL / CDR supply |
| DDR2 VDDQ | 1.8 V | On-board LDO from 3.3 V | DDR2 SDRAM |
| DDR2 VTT | 0.9 V | DDR2 VTT regulator | DDR2 termination |

---

## 3. Clock Architecture

### 3.1 On-Board Clock Sources

| Signal | Pin(s) | Standard | Frequency | Usage |
|--------|--------|----------|-----------|-------|
| `sys_clk_50m` | D24 | LVCMOS33 | 50 MHz | GTX stable/DRP clock for `gtwizard_0` |
| `sys_clk_200m_p/n` | AA10 / AB10 | LVDS | 200 MHz | MIG DDR2 system clock; MMCM input |
| `pcie_refclk_p/n` | D6 / D5 | HCSL (IBUFDS_GTE2) | 100 MHz | PCIe GTX Quad 116 reference |
| `sfp_refclk_p/n` | H6 / H5 | HCSL (in `gtwizard_0`) | 156.25 MHz | SFP GTX Quad 115 reference — **unused** |

### 3.2 Internal Derived Clocks

| Clock Signal | Source | Frequency | Consumers |
|-------------|--------|-----------|-----------|
| `cpu_clk` | MMCME2_BASE (×5 VCO 1000 MHz / ÷10) | 100 MHz | `mips32_1x2`, `ddr_arb`, `periph_top`, `boot_rom_ahb` |
| `pcie_user_clk` | PCIe 7× IP (from GTX Quad 116) | ~100 MHz | `pcie_7x_0`, `pcie_bar0_loopback`, `ddr_arb` Port 2 |
| `mig_ui_clk` | MIG 7-Series DDR2 IP (internal) | variable | MIG internal; no user logic runs here |
| `gtx_stable_clk` | 50 MHz IBUF (sys_clk_50m) | 50 MHz | `gtwizard_0` `STABLE_CLOCK` — unused in current build |

### 3.3 Clock Tree

```mermaid
graph TD
    B200["200 MHz LVDS · AA10/AB10\nIBUFDS + BUFG"]
    B50["50 MHz SE · D24\nIBUF"]
    B100["100 MHz diff · D6/D5\nIBUFDS_GTE2"]
    B156["156.25 MHz diff · H6/H5\nin gtwizard_0 — unused"]

    MMCM["MMCME2_BASE\nVCO = 1000 MHz\n×5 mult / ÷10 div"]
    CPU_CLK["cpu_clk\n100 MHz\n→ MIPS32, periph_top, ddr_arb"]
    MIG_SYS["mig_7series_0\nsys_clk_i = 200 MHz"]
    IDELAY["IDELAYCTRL\nREFCLK = 200 MHz"]
    MIG_UI["mig_ui_clk\nMIG-internal\n(no user logic)"]
    PCIE_REF["pcie_7x_0\nREFCLK = 100 MHz"]
    PCIE_USR["pcie_user_clk\n~100 MHz from GTX\n→ BAR0 loopback"]
    GTX_ST["gtwizard_0\nSTABLE_CLK = 50 MHz\n(unused)"]
    SFP_REF["GTX Quad 115\n156.25 MHz REFCLK\n(unused)"]

    B200 --> MMCM --> CPU_CLK
    B200 --> MIG_SYS --> MIG_UI
    B200 --> IDELAY
    B100 --> PCIE_REF --> PCIE_USR
    B50  --> GTX_ST
    B156 --> SFP_REF

    style CPU_CLK  fill:#e0ffe0,stroke:#33aa33
    style MIG_UI   fill:#fff8e0,stroke:#aa8800
    style PCIE_USR fill:#e0f0ff,stroke:#336699
    style SFP_REF  fill:#f0f0f0,stroke:#999999
    style GTX_ST   fill:#f0f0f0,stroke:#999999
```

---

## 4. FPGA Device Details

| Attribute | Value |
|-----------|-------|
| Family | Kintex-7 |
| Device | XC7K70T |
| Package | FBG676 — FBGA, 676 balls, 27×27 mm, 1.0 mm pitch |
| Speed grade | −1 (standard) or −2 (extended) |
| Logic cells | 65,600 |
| 6-LUTs | 41,000 CLBs (×2 slices ×4 LUTs) |
| Flip-flops | 105,600 |
| DSP48E1 blocks | 240 |
| Block RAM | 4.9 Mb (135 × 36 Kb BRAMs) |
| GTX transceivers | 8 (2 quads: Quad 115 and Quad 116); up to 6.6 Gbps each |
| PCIe Hard Block | 1× Gen1/Gen2 ×1/×2/×4/×8 integrated block |
| XADC | 1× dual 12-bit 1 MSPS ADC |
| User I/O | 300 pins (across HP and HR I/O banks) |
| Configuration | SPI flash (x1/x2/x4); JTAG |

### 4.1 I/O Banks Used in This Design

| Bank | Voltage (VCCO) | Interface | Pins Used |
|------|---------------|-----------|-----------|
| 15 | 3.3 V (HR) | General I/O: sys_clk_50m, LEDs, switches, UART | D24, E15–E18, D19, C19, L24, M24 |
| 16 | 3.3 V (HR) | SMD LEDs, system clock 200 MHz | D25–D26, C21, C26, F25, G25, E25–E26, AA10/AB10 |
| 34 | 1.8 V (HP) | DDR2 data[0:15], DM[0:1], DQS[0:1] | U-series, V-series, W-series, Y-series, AA–AD |
| 35 | 1.8 V (HP) | DDR2 data[16:31], DM[2:3], address, control | AA–AF, AC series |
| GTX Quad 115 | — | SFP transceivers (channel 0, 1) — **disabled** | H6/H5 REFCLK |
| GTX Quad 116 | — | PCIe Gen2 ×4 transceiver lanes 0–3 | D6/D5 REFCLK; PCIe edge lanes |

---

## 5. Memory Subsystem

### 5.1 DDR2 SDRAM

| Parameter | Value |
|-----------|-------|
| Total capacity | 256 MB |
| Data bus width | 32-bit (4× ×8 DDR2 devices) |
| Address bus | 13-bit row / 10-bit column |
| Bank address | 3-bit (8 banks) |
| Type | DDR2-800 (400 MHz clock, 800 MT/s) |
| VDDQ | 1.8 V |
| VTT | 0.9 V |
| tCL | 6 (at DDR2-800) |
| tRCD | 6 |
| tRP | 6 |
| ECC | Not supported |
| MIG interface | Native application interface (not AXI) |
| `ddr_arb` data width | 32-bit (word-per-clock; burst-4 minimum) |
| `ddr_arb` address | 27-bit word address |
| Byte-enable width | 4-bit (`app_wdf_mask[3:0]`, active-low) |

#### DDR2 Signal Groups — Pin Assignment Summary

| Group | Signals | Notes |
|-------|---------|-------|
| Address | `ddr2_addr[12:0]` | AC8, AA7, AA8, AF7, AE7, W8, V9, Y10, Y11, Y7, Y8, W9, W10 |
| Bank address | `ddr2_ba[2:0]` | AC7, AB7, AD8 |
| Command | `ddr2_ras_n`, `ddr2_cas_n`, `ddr2_we_n` | AA9, AB9, AC9 |
| Control | `ddr2_cke`, `ddr2_cs_n[1:0]`, `ddr2_odt[1:0]` | AC12 (+ MIG-internal) |
| Clock | `ddr2_ck_p[1:0]`, `ddr2_ck_n[1:0]` | MIG auto-assigned |
| Data | `ddr2_dq[31:0]` | U–AD series (HP bank 34/35) |
| Data strobe | `ddr2_dqs_p[3:0]`, `ddr2_dqs_n[3:0]` | MIG auto-assigned |
| Data mask | `ddr2_dm[3:0]` | U6, Y3, AB6, AD3 (MIG auto-assigned) |

### 5.2 MIG 7-Series Configuration

```mermaid
graph LR
    APP_CMD["app_cmd[2:0]\napp_addr[26:0]\napp_wdf_data[31:0]\napp_wdf_mask[3:0]"]
    MIG["mig_7series_0\nNative App Interface\nBurst length = 8\n400 MHz DDR clock"]
    PHY["DDR2 PHY\nIBUFDS + ODDR +\nOSERDES + IDELAYCTRL"]
    SDRAM["DDR2 SDRAM\n256 MB · 32-bit\nDDR2-800"]

    APP_CMD -->|"app_en / app_wdf_wren"| MIG
    MIG -->|"app_rd_data[31:0]\napp_rd_data_valid"| APP_CMD
    MIG -->|"app_rdy / app_wdf_rdy\ninit_calib_complete"| APP_CMD
    MIG <--> PHY
    PHY <--> SDRAM

    style MIG   fill:#fff8e0,stroke:#aa8800
    style SDRAM fill:#f9f,stroke:#333
```

---

## 6. PCIe Interface

| Parameter | Value |
|-----------|-------|
| Connector | J1 — PCIe ×4 gold-finger edge (half-height half-length form factor) |
| Active lanes | ×4 (lanes 0–3, GTX Quad 116) |
| Generation | Gen2 (5 GT/s per lane) |
| Reference clock | `pcie_refclk_p/n` — 100 MHz differential, HCSL; pins D6/D5 |
| Hard block | Xilinx 7-Series PCIe integrated block (inside `pcie_7x_0`) |
| AXI-Stream width | 64-bit @ 125 MHz (`pcie_user_clk`) |
| Endpoint BAR0 | 4 KB scratchpad; MRd32/MWr32 intercepted by `pcie_bar0_loopback.sv` |
| PERST# | Not mapped to FPGA GPIO in current XDC (stub comment present) |
| Class code | 0xFF_0000 (Vendor-specific) |

### 6.1 PCIe Lane Map

| GTX Channel | Quad | PCIe Lane | TX Pin (FPGA→Host) | RX Pin (Host→FPGA) |
|-------------|------|-----------|--------------------|--------------------|
| GTX 0 | 116 | Lane 0 | `pcie_txp[0]` / `pcie_txn[0]` | `pcie_rxp[0]` / `pcie_rxn[0]` |
| GTX 1 | 116 | Lane 1 | `pcie_txp[1]` / `pcie_txn[1]` | `pcie_rxp[1]` / `pcie_rxn[1]` |
| GTX 2 | 116 | Lane 2 | `pcie_txp[2]` / `pcie_txn[2]` | `pcie_rxp[2]` / `pcie_rxn[2]` |
| GTX 3 | 116 | Lane 3 | `pcie_txp[3]` / `pcie_txn[3]` | `pcie_rxp[3]` / `pcie_rxn[3]` |

### 6.2 BAR0 Loopback Architecture

```mermaid
graph LR
    HOST["PCIe Host\n(x86)"]
    IP["pcie_7x_0\nGen2 ×4 Hard Block\n64-bit AXI-S @ 125 MHz"]
    LB["pcie_bar0_loopback\n7-state AXI-S router\n256×32 scratchpad (RAMB18)"]
    ARB["ddr_arb\nPort 2 (PCIe)"]
    DDR["mig_7series_0\nDDR2"]

    HOST <-->|"PCIe ×4\n5 GT/s/lane"| IP
    IP -->|"rx_axis_*\nRX TLPs"| LB
    LB -->|"BAR0 MWr32 → scratchpad write\nBAR0 MRd32 → CplD"| LB
    LB -->|"all other TLPs\nfwd to DDR"| ARB
    ARB -->|"Native app"| DDR
    ARB -->|"CplD data"| LB
    LB -->|"tx_axis_*\nTX TLPs"| IP

    style LB   fill:#ffe8e8,stroke:#cc4444
    style DDR  fill:#f9f,stroke:#333
    style HOST fill:#e0f0ff,stroke:#336699
```

---

## 7. SFP Interface

| Parameter | Value |
|-----------|-------|
| Cages | J2 (upper), J3 (lower) — 2× LC duplex SFP |
| GTX Quad | 115 (channels 0 and 1) |
| IP core | `gtwizard_0` — CPRI, 2.5 Gbps line rate |
| Reference clock | `sfp_refclk_p/n` — 156.25 MHz differential; pins H6/H5 |
| Line rate | 2.5 Gbps (CPRI option 7 compatible) |
| Encoding | 8B/10B |
| **Status** | **Disabled** — all SFP ports commented out in `fpga_top.sv`; LEDs driven inactive |

To re-enable the SFP subsystem: uncomment the SFP port declarations and the `gtwizard_0_exdes` instance in `fpga_top.sv`, and ensure `gtwizard_0.xci` is synthesised OOC in Vivado.

---

## 8. User I/O

### 8.1 SMD LEDs (active-high, LVCMOS33)

| Signal | Pin | Designator | Function |
|--------|-----|-----------|---------|
| `led_smd[0]` | D26 | D5 | DDR2 calibration complete |
| `led_smd[1]` | D25 | D3 | PCIe link up (`user_lnk_up`) |
| `led_smd[2]` | C26 | D6 | MIG UI clock out of reset |
| `led_smd[3]` | C21 | D4 | Heartbeat ~0.75 Hz (27-bit counter MSB on `cpu_clk`) |
| `led_smd[4]` | G25 | D8 | DDR2 calibration watchdog timeout (silent fail) |
| `led_smd[5]` | F25 | D7 | SFP upper cage signal present (active: ~LOS) |
| `led_smd[6]` | E26 | D10 | SFP upper cage data lock |
| `led_smd[7]` | E25 | D9 | SFP lower cage data lock |

### 8.2 DIP Panel LEDs (active-low, LVCMOS33)

| Signal | Pin | Color | Function |
|--------|-----|-------|---------|
| `led_red1` | E15 | Red | DDR2 calibration complete |
| `led_yellow1` | E16 | Yellow | PCIe link up |
| `led_red2` | E17 | Red | SFP track data |
| `led_yellow2` | E18 | Yellow | Heartbeat |

### 8.3 Switches (active-high, LVCMOS33)

| Signal | Pin | Function |
|--------|-----|---------|
| `sw1` | D19 | User switch — declared in top-level; unconnected inside design |
| `sw2` | C19 | System reset — asserts `mig_7series_0.sys_rst` and MMCM reset |

### 8.4 UART (LVCMOS33)

| Signal | Pin | Direction | Notes |
|--------|-----|-----------|-------|
| `uart0_txd` | L24 | FPGA → J5 header | UART0 transmit from `periph_top` |
| `uart0_rxd` | M24 | J5 header → FPGA | UART0 receive to `periph_top` |

Default baud rate: programmed via `UART_DIV` register at peripheral bus offset `0x4C` (see §9).

---

## 9. SoC Memory Map

```mermaid
graph TD
    PC["MIPS32 CPU\nVirtual Address Space"]

    K1["kseg1 (uncached) · 0xA000_0000 – 0xBFFF_FFFF"]
    K0["kseg0 (cached) · 0x8000_0000 – 0x9FFF_FFFF"]
    US["useg · 0x0000_0000 – 0x7FFF_FFFF"]

    BOOT["Boot ROM\n0x1FC0_0000 – 0x1FC0_FFFF\n64 KB · AHB decoder"]
    PERIPH["periph_top\n0x1000_0000 – 0x1000_FFFF\nUART0 · Timer0 · GPIO · IRQ"]
    DDR["DDR2 window\n0x8000_0000 – 0x8FFF_FFFF\n256 MB · ddr_arb"]
    PCIE["PCIe BAR0\n0xC000_0000\n4 KB scratchpad · pcie_bar0_loopback"]

    PC --> K1
    PC --> K0
    PC --> US
    US --> BOOT
    US --> PERIPH
    K0 --> DDR
    K1 --> PCIE

    style BOOT   fill:#e0f0ff,stroke:#336699
    style PERIPH fill:#e0ffe0,stroke:#33aa33
    style DDR    fill:#fff8e0,stroke:#aa8800
    style PCIE   fill:#ffe8e8,stroke:#cc4444
```

### 9.1 Peripheral Bus Register Map (`periph_top`)

Base address: `0x1000_0000`

| Offset | Peripheral | Register | Access |
|--------|-----------|---------|--------|
| `0x00` | GPIO | OUTPUT_DATA[31:0] | R/W |
| `0x04` | GPIO | OUTPUT_ENABLE[31:0] | R/W |
| `0x08` | GPIO | INPUT_STATUS[31:0] | R only |
| `0x40` | UART0 | TX_DATA[7:0] | W — write byte to transmit |
| `0x44` | UART0 | RX_DATA[7:0] | R — read received byte |
| `0x48` | UART0 | STATUS[1:0] | R — {rx_valid, tx_busy} |
| `0x4C` | UART0 | UART_DIV[15:0] | R/W — baud divisor (cpu_clk / (DIV+1)) |
| `0x80` | Timer0 | LIMIT[31:0] | R/W — compare value |
| `0x84` | Timer0 | CTRL[2:0] | R/W — {auto_reload, irq_enable, enable} |
| `0x88` | Timer0 | COUNT[31:0] | R only — current counter value |

---

## 10. Reset Architecture

Three independent clock-domain reset trees, each using a 2-FF synchroniser (async assert, synchronous deassert):

```mermaid
graph TD
    SW2["sw2 · D19\nBoard Switch"]
    MMCM_RST["MMCME2_BASE.RST"]
    MIG_SYS_RST["MIG sys_rst"]
    MMCM_LOCKED["cpu_mmcm_locked"]
    MIG_CAL["mig_init_calib_complete"]
    PCIE_IP_RST["pcie_user_reset\nfrom pcie_7x_0"]

    subgraph D0["cpu_clk domain · 100 MHz"]
        CPU_SYNC["2-FF Synchroniser\n(cpu_rstn_sync)"]
        CPU_RSTN["cpu_rstn · active-low\n→ mips32_1x2, periph_top, ddr_arb"]
    end

    subgraph D1["pcie_user_clk domain · ~100 MHz"]
        PCIE_SYNC["2-FF Synchroniser\n(pcie_rstn_sync)"]
        PCIE_RSTN["pcie_rstn · active-low\n→ pcie_bar0_loopback, ddr_arb port 2"]
    end

    subgraph D2["mig_ui_clk domain · variable"]
        MIG_RST_OUT["mig_ui_clk_sync_rst\nMIG-internal · active-high\n(no user logic here)"]
    end

    SW2         -->|"async assert"| MMCM_RST
    SW2         -->|"async assert"| MIG_SYS_RST
    MMCM_RST    -->|"drops locked"| MMCM_LOCKED
    MMCM_LOCKED -->|"negedge → assert"| CPU_SYNC
    MIG_CAL     -->|"deassert gate"| CPU_SYNC
    CPU_SYNC    --> CPU_RSTN

    PCIE_IP_RST -->|"posedge → assert"| PCIE_SYNC
    PCIE_SYNC   --> PCIE_RSTN
```

| Domain | Clock | Assert condition | Deassert condition |
|--------|-------|------------------|--------------------|
| `cpu_clk` | 100 MHz | MMCM loss-of-lock OR `sw2` | `mig_init_calib_complete` through 2-FF |
| `pcie_user_clk` | ~100 MHz | `pcie_user_reset` posedge | 2 `pcie_user_clk` cycles after deassert |
| `mig_ui_clk` | variable | MIG-internal | MIG-internal; no user logic in this domain |

---

## 11. Build System

Prerequisites: Vivado 2023.2 on `PATH` or `export VIVADO=/path/to/vivado`.

| Make target | Action | Output |
|-------------|--------|--------|
| `make synth` | Synthesis only (`Flow_PerfOptimized_high`) | `XCK70T.runs/synth_1/` |
| `make pnr` | Place and route (`Performance_Explore`) | `XCK70T.runs/impl_1/` |
| `make bit` | Full build → bitstream | `XCK70T.runs/impl_1/fpga_top.bit` |
| `make sta` | Static timing report | `impl_1/fpga_top_timing_summary_routed.rpt` |
| `make clean` | Remove all Vivado build artifacts | — |

```mermaid
flowchart LR
    XPR["XCK70T.xpr"]
    OOC["IP OOC Synthesis\nmig / pcie / sfp"]
    SYNTH["synth_1\nFlow_PerfOptimized_high"]
    IMPL["impl_1\nPerformance_Explore\nopt → place → phys_opt → route"]
    BIT["write_bitstream\nfpga_top.bit"]
    STA["report_timing_summary\ntiming_summary.rpt"]

    XPR --> OOC --> SYNTH --> IMPL
    IMPL --> BIT
    IMPL --> STA

    style BIT fill:#2d6a2d,color:#fff
    style STA fill:#1e4060,color:#fff
```

### 11.1 IP Prerequisites

Before running `make synth`, generate the following IPs in Vivado:

| IP | Core | Source | Notes |
|----|------|--------|-------|
| `mig_7series_0` | MIG 7-Series v4.2 | Import `ip/ddr2/mig_b.prj` | DDR2 native interface |
| `pcie_7x_0` | 7-Series PCIe v3.3 | Import `ip/pcie/*.xci` | Gen2 ×4 endpoint |
| `gtwizard_0` | GT Wizard | Import `ip/sfp/gtwizard_0.xci` | CPRI 2.5 Gbps; **disabled** |

---

## 12. Known Issues and Limitations

| Issue | Severity | Notes |
|-------|----------|-------|
| PCIe PERST# board pin unknown | Low | XDC stub commented out; physical PERST# pin not traced on board |
| SFP disabled | Medium | GTX Quad 115 and `gtwizard_0` instantiated but gated off; SFP LEDs driven inactive. Re-enable by uncommenting SFP ports and `gtwizard_0_exdes` in `fpga_top.sv` |
| JTAG header pin order undocumented | High | Manufacturer did not publish pinout. Use `doc/jtag_pin_finder.py` with an Analog Discovery or a multimeter to identify pins before connecting a programmer. See §13. |

---

## 13. JTAG Programming

### 13.1 Header Physical Details

The JTAG programming port is a **6-pin, 1.25 mm pitch, Molex PicoBlade compatible** header mounted on the PCIe bracket.

| Signal | Expected idle level | Notes |
|--------|--------------------|---------|
| VCC | 3.3 V stable high | Board reference voltage for programmer |
| GND | 0 V (ground plane) | |
| TCK | Low (100 kΩ pull-down to GND) | Idle-low when nothing drives it |
| TMS | High (~3.3 V pull-up) | FPGA internal pull-up |
| TDI | High (~3.3 V pull-up) | FPGA internal pull-up |
| TDO | High-impedance (may float or read high) | FPGA output, tristated when not shifting |

> **Voltage compatibility**: The header VCC is 3.3 V. The Analog Discovery DIO (3.3 V) can drive the JTAG pins **directly without a level-shifter**.

### 13.2 Pin Identification Procedure (Multimeter)

1. **Board powered OFF** — set multimeter to continuity mode.  
   Touch one probe to the PCIe bracket metal (guaranteed GND).  
   Touch each of the 6 pins with the other probe.  
   The pin that **beeps** is **GND**.

2. **Board powered ON** — set multimeter to DC voltage.  
   Black probe on bracket metal.  Measure each remaining pin.  
   The one that reads **~3.3 V** is **VCC**.

3. Of the remaining 4 pins:  
   - Two will read **~3.3 V** (internal FPGA pull-ups) → **TMS** and **TDI**  
   - One will read **~0 V or float** → **TCK** (pull-down) or **TDO**  
   - TMS and TDI can be swapped without damage if Vivado does not detect the device on first try.

### 13.3 Automated Pin Identification (Analog Discovery)

The script `doc/jtag_pin_finder.py` automates pin identification using the Digilent Analog Discovery digital I/O pins.

```bash
# Requirements: WaveForms SDK installed (libdwf.so)
# Connect DIO0-DIO5 to the 6 header pins in any order.
# Connect AD GND to board GND (PCIe bracket metal).

# Phase 1 only — passive characterisation and GND identification
python3 doc/jtag_pin_finder.py

# Phase 1 + Phase 2 — active JTAG scan (~48 combinations, completes in seconds)
python3 doc/jtag_pin_finder.py --scan

# After identifying VCC and GND with a multimeter, reduce search space further:
python3 doc/jtag_pin_finder.py --vcc 3 --gnd 0 --scan
```

The Phase 2 scan checks all valid `(TCK, TMS, TDI, TDO)` permutations of the non-power pins and looks for the XC7K70T IDCODE (`0x03728093`).

### 13.4 Physical Adapter Build

To use a standard **Xilinx Platform Cable USB II (DLC10)**:

1. Purchase **Adafruit 4926** (1.25 mm pitch 6-pin PicoBlade cable, ~$1.25).
   Cut it in half to expose bare wires on one end.

2. Using the Platform Cable's flying wire adapter, splice the bare wires to the
   flying leads by signal. Wire colors per Xilinx DS593 Figure 11:

   | Signal | Flying lead color |
   |--------|------------------|
   | VCC | Red |
   | GND | Black |
   | TMS | Green |
   | TCK | Yellow |
   | TDO | Gray / Purple |
   | TDI | White |

3. Connect and open **Vivado → Hardware Manager → Open Target → Auto Connect**.
   The XC7K70T should appear. If not, swap TMS and TDI and retry.

### 13.5 SPI Flash Programming (Alternative — No JTAG Required)

The board boots from a Micron N25Q64 SPI flash (64 Mbit, ×2 mode, 3.3 V).
To program a bitstream persistently without JTAG:

1. In Vivado: **Tools → Generate Memory Configuration File**
   - Format: MCS, Interface: SPIx2, Size: 64 Mbit.
2. In Hardware Manager (once JTAG is working): right-click device →
   **Add Configuration Memory Device → n25q064** → program the `.mcs` file.
3. The board boots the new bitstream from flash on the next power cycle.

```mermaid
graph LR
    subgraph JTAG_connector["J4 — 6-pin PicoBlade 1.25 mm"]
        P1[Pin ?\nVCC 3.3V]
        P2[Pin ?\nGND]
        P3[Pin ?\nTCK]
        P4[Pin ?\nTMS]
        P5[Pin ?\nTDI]
        P6[Pin ?\nTDO]
    end
    AD[Analog Discovery\nDIO0-DIO5] -->|"direct 3.3V\n(no level shifter)"| JTAG_connector
    JTAG_connector --> FPGA[XC7K70T\nDedicated JTAG\nBank 0]
    PlatCable[Platform Cable\nUSB II DLC10] -->|"Adafruit 4926\nadapter"| JTAG_connector
```
