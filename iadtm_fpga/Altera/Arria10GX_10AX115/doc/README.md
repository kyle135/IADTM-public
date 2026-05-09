# Arria 10 GX FPGA Development Kit — Hardware Reference

**Board:** Intel DK-DEV-10AX115ES (Arria 10 GX FPGA Development Kit)  
**Device:** `10AX115S2F45I1SG` — Arria 10 GX 1150, F45 BGA (1517 pins), −1 speed grade  
**Intel Document:** UG-1159 / 683540 (Arria 10 GX FPGA Development Kit User Guide)  
**Toolchain:** Quartus Prime Pro Edition 24.1std (Standard Edition does NOT support Arria 10 GX 1150)  
**Path:** `iadtm_fpga/Altera/Arria10GX_10AX115/`

---

## Directory Layout

```
Arria10GX_10AX115/
├── doc/                    ← this file; reference docs
│   ├── Protocols/          ← Avalon specification (mnl_avalon_spec.pdf)
│   └── ug_ddr_sdram.pdf    ← generic DDR SDRAM reference
├── hdl/                    ← synthesizable RTL (SystemVerilog)
│   ├── fpga_top.sv         ← top-level integration module
│   ├── pcie_bar0_loopback_avst.sv  ← PCIe BAR0 scratchpad (128-bit Avalon-ST)
│   ├── ddr_arb.sv          ← DDR4 arbiter (128-bit Avalon-MM)
│   └── ddr_local_async_bridge.sv   ← CPU↔DDR4 clock-domain crossing
├── hvl/                    ← simulation testbenches
│   ├── ddr_arb_tb.sv       ← 9 directed tests (T01–T09, all 4 qsel quarters)
│   └── fpga_top_tb.sv      ← top-level stub (clock + reset stimulus)
├── ip/                     ← Quartus IP — generate before synthesis
│   └── .gitignore          ← excludes generated RTL; tracks only .qip descriptors
├── syn/                    ← synthesis constraints and project files
│   ├── fpga_top.qpf        ← Quartus project file
│   ├── fpga_top.qsf        ← settings, file lists, IO standards (pin locations TBD)
│   └── fpga_top.sdc        ← TimeQuest timing constraints
└── Makefile                ← build targets: synth / fit / asm / bit
```

---

## Board Features (DK-DEV-10AX115ES)

| Feature | Details |
|---|---|
| FPGA | Arria 10 GX 1150 — 1.15M ALMs, 53 Mb M20K, 1518 DSP blocks |
| DDR4 | 2 GB on-board SODIMM (x64, 128-bit Avalon-MM via EMI IP, ~1600 MT/s) |
| PCIe | Gen2 ×4 edge connector; Hard IP Gen2/Gen3 capable (coreclk up to 250 MHz) |
| QSFP+ | 4× 10G optical transceiver (via separate XCVR lanes) |
| FMC HPC | J5 — 400-pin VITA 57.1; 4× GTX transceiver + full LA/HA/HB LVDS banks |
| FMC LPC | J6 — 160-pin VITA 57.1; LVDS only, no transceivers |
| JTAG | USB Blaster II (on-board), JTAG header |
| Reference clocks | 100 MHz board oscillator; 100 MHz PCIe refclk (differential) |
| User I/O | 4× LEDs, 2× push-buttons, UART header |

---

## 1. Board Overview

The DK-DEV-10AX115ES is Intel's flagship Arria 10 GX development platform. It provides a full-featured evaluation and prototyping environment for the Arria 10 GX 1150 FPGA, the largest device in the Arria 10 GX family.

### 1.1 Component Inventory

| Ref | Component | Details |
|---|---|---|
| U1 | FPGA | Intel Arria 10 GX 1150 — `10AX115S2F45I1SG`, F45 BGA (1517-pin, 45×45 mm), −1 speed grade |
| U2 | DDR4 SDRAM | 2 GB, 64-bit wide (×8 DRAM ×8 devices), DDR4-1600 (800 MHz), on-board SO-DIMM module |
| U3 | EPCQ-L Flash | 512 Mb serial configuration flash (EPCS/EPCQ compatible, AS×1/AS×4 mode) |
| U4 | USB Blaster II | On-board Cypress EZ-USB FX2 — JTAG download and signalTap II |
| U5 | System controller | MAX II CPLD (`EPM2210`) — power sequencing, board management, I2C bus master |
| U6–U9 | QSFP+ cages | 4× QSFP+ optical transceiver modules (J9–J12); up to 40 Gbps aggregate |
| J5 | FMC HPC | 400-pin VITA 57.1 HPC connector — 4× Arria 10 GX transceiver channels + LA/HA/HB banks |
| J6 | FMC LPC | 160-pin VITA 57.1 LPC connector — LVDS only (LA bank), no transceivers |
| J7 | PCIe edge | ×8 physical / ×4 active Gen2 PCIe edge connector (half-length) |
| J8 | DDR4 SO-DIMM | 260-pin SO-DIMM socket |
| J13 | JTAG header | 10-pin (2×5) Altera JTAG header |
| J14 | RS-232 / UART | DB-9 connector (via MAX3232 level shifter) |
| J15 | Power input | 12 V DC barrel jack (center positive, 2.5 mm) |
| J16 | SMA clk in | External reference clock SMA input |
| J17 | SMA clk out | Buffered clock SMA output |
| SW1 | Config DIP | 4-position DIP switch — FPGA configuration mode selection |
| SW2 | User DIP | 4-position DIP switch — general purpose user input |
| SW3 | CPU reset | Pushbutton — active-low CPU/system reset |
| SW4 | User button | Pushbutton — general purpose user input |
| D1–D4 | User LEDs | 4× green LEDs — general purpose user output (active-high) |
| D5 | CONF_DONE LED | Green — lights when FPGA configuration completes successfully |
| D6 | PWR LED | Green — board power good indicator |

---

## 2. Power Supply

The board requires a single **12 V DC** supply (2.5 A minimum, 5 A recommended for fully loaded FMC/QSFP operation) via J15.

### 2.1 On-Board Power Rails

| Rail | Voltage | Primary Consumer | Regulator |
|---|---|---|---|
| VCCA | 3.3 V | Board logic, USB Blaster, MAX II CPLD, FMC VADJ | TPS7A4001 LDO / switcher |
| VCCIO_1V8 | 1.8 V | FPGA I/O banks (non-DDR) | TPS62130 buck |
| VCCIO_1V2 | 1.2 V | DDR4 VDDQ (SSTL12 reference), some FPGA I/O banks | TPS62130 buck |
| VCC_CORE | 0.9 V | Arria 10 GX core (VCC) | IR3840 6-phase buck |
| VCCP | 0.9 V | Arria 10 GX periphery (VCCP) | IR3840 |
| VCCA_PLL | 2.5 V | FPGA analog PLL supply | LDO |
| VCCRT_GXB | 1.1 V | Transceiver PHY supply | Dedicated LDO |
| VCCL_GXB | 1.8 V | Transceiver PLL supply | Dedicated LDO |
| VCCH_GXB | 1.8 V | Transceiver TX buffer supply | Dedicated LDO |
| VTT_DDR4 | 0.6 V | DDR4 termination (VTT = VDDQ/2) | NCP4685 DDR VTT regulator |
| VREF_DDR4 | 0.6 V | DDR4 VREF (= VTT) | Passive divider |

### 2.2 Power Sequencing

Managed by the MAX II CPLD (U5) in hardware. Sequence:

1. 3.3 V (VCCA) — first up
2. 0.9 V (VCC_CORE) — FPGA core
3. 0.9 V (VCCP)
4. 1.8 V (VCCIO_1V8)
5. 1.2 V (VCCIO_1V2 / VDDQ_DDR4)
6. 0.6 V (VTT_DDR4) — last up
7. CONF_DONE asserted → FPGA released from reset

Power-down is the reverse order. The CPLD monitors each rail's PGOOD signal; any rail fault holds the downstream rails in reset.

```mermaid
sequenceDiagram
    participant PSU  as 12 V PSU
    participant CPLD as MAX II CPLD (U5)
    participant FPGA as Arria 10 GX
    participant DDR4 as DDR4 SDRAM

    PSU->>CPLD:  12 V present
    CPLD->>FPGA: 3.3 V VCCA (board logic / USB Blaster)
    CPLD->>FPGA: 0.9 V VCC_CORE (FPGA core)
    CPLD->>FPGA: 0.9 V VCCP (FPGA periphery)
    CPLD->>FPGA: 1.8 V VCCIO_1V8 (general I/O banks)
    CPLD->>DDR4: 1.2 V VCCIO_1V2 / VDDQ_DDR4
    CPLD->>DDR4: 0.6 V VTT_DDR4 (termination)
    CPLD->>FPGA: CONF_DONE asserted → FPGA exits reset
    Note over FPGA,DDR4: FPGA loads bitstream from EPCQ-L flash
    FPGA->>DDR4: DDR4 calibration sequence (EMI IP)
    DDR4-->>FPGA: init_calib_complete
```

---

## 3. Clock Architecture

### 3.1 On-Board Oscillators

| Signal | Frequency | Connector / Source | FPGA Pin | Notes |
|---|---|---|---|---|
| `CLK_100MHZ` | 100 MHz | On-board Si5338 clock synthesizer | see §8 | Primary system reference; drives `I_CLK_100MHZ` in design |
| `PCIE_REFCLK_P/N` | 100 MHz | On-board crystal oscillator to PCIe edge | dedicated REFCLK pair | PCIe hard IP reference; differential, 100-Ω terminated |
| `QSFP_REFCLK_P/N` | 156.25 MHz | Si5338 → QSFP XCVR lanes | dedicated XCVR REFCLK | QSFP+ 10GbE reference |
| `FMC_CLK0_P/N` | Configurable | Si5338 programmable output | J5 pin CLK0_M2C | HPC FMC reference clock to FPGA |
| `FMC_CLK1_P/N` | Configurable | Si5338 programmable output | J5 pin CLK1_M2C | HPC FMC secondary reference |
| `EXT_CLK_IN` | External | J16 SMA | dedicated REFCLK or IOB | Optional external reference; 0–700 MHz |

### 3.2 Si5338 Clock Synthesizer

- **Device:** Silicon Labs Si5338 quad PLL synthesizer
- **I2C address:** 0x70 (7-bit) — controlled by MAX II CPLD or FPGA via I2C
- **Outputs:** 4 configurable differential/LVDS/CMOS outputs
- **Input:** 25 MHz TCXO on-board
- **Default configuration:** loaded from EEPROM at power-on:
  - OUT0: 100 MHz → `CLK_100MHZ` (FPGA system clock)
  - OUT1: 100 MHz → PCIe edge REFCLK
  - OUT2: 156.25 MHz → QSFP+ transceiver REFCLK
  - OUT3: Configurable (FMC or SMA output)

### 3.3 Clock Tree for This Design

```mermaid
graph LR
    TCXO["25 MHz TCXO"]
    SI["Si5338\nQuad PLL\n(I2C config)"]
    CLK100["I_CLK_100MHZ\n(FPGA IOB PIN_AU33)"]
    PCIE_REF["I_PCIE_REFCLK_P/N\n(Hard IP REFCLK)"]
    QSFP_REF["QSFP XCVR REFCLK\n156.25 MHz\n(unused)"]
    PLL["cpu_pll_0\n(Arria 10 fPLL)"]
    CPU_CLK["w_cpu_clk\n100 MHz"]
    DDR_CLK["DDR4 EMI IP\nclock (internal)"]
    PCIE_CLK["PCIe Hard IP\ncoreclk (internal)"]

    TCXO --> SI
    SI -->|"OUT0 100 MHz"| CLK100
    SI -->|"OUT1 100 MHz"| PCIE_REF
    SI -->|"OUT2 156.25 MHz"| QSFP_REF
    CLK100 --> PLL
    PLL -->|"100 MHz"| CPU_CLK
    PLL -->|"DDR4 clock"| DDR_CLK
    PCIE_REF --> PCIE_CLK

    style TCXO     fill:#fff8e0,stroke:#cc9900
    style SI       fill:#fff8e0,stroke:#cc9900
    style PLL      fill:#e0f0ff,stroke:#336699
    style CPU_CLK  fill:#e0ffe0,stroke:#33aa33
    style QSFP_REF fill:#f0f0f0,stroke:#999999
```

---

## 4. FPGA Device Details

| Attribute | Value |
|---|---|
| Family | Arria 10 GX |
| Device | 10AX115S2F45I1SG |
| Package | F45 — FineLine BGA, 1517 balls, 45×45 mm, 1.0 mm pitch |
| Speed grade | −1 (fastest commercial) |
| ALMs | 427,200 (equivalent to ~1.15M 4-LUTs) |
| M20K blocks | 2,713 (53 Mb total) |
| DSP blocks | 1,518 (18×18 or 27×27 mode) |
| Transceivers | 48× GX (up to 12.5 Gbps each; Gen3 PCIe capable) |
| PCIe Hard IP | 2× (Gen1/2/3 ×1/×2/×4/×8) |
| PLLs | fPLL (fractional) and ATX PLL banks |
| I/O pins | ~768 user I/O (depends on bank usage) |
| Configuration | Active Serial ×1/×4 from EPCQ-L; JTAG; FPP ×8/×16/×32 |

### 4.1 I/O Banks Used in This Design

| Bank | Voltage (VCCIO) | Interface | Notes |
|---|---|---|---|
| 3A / 3B | 3.3 V | General I/O (LEDs, buttons, UART) | LVCMOS33 |
| 2A / 2B | 1.8 V | DDR4 address/command, control | SSTL-12 |
| 2C / 2D | 1.2 V | DDR4 data (DQ/DQS/DM) | POD12 |
| 3C (GXB L) | — | PCIe ×4 transceiver TX/RX | Hard IP lanes 0–3 |
| 3D (GXB R) | — | FMC HPC transceivers | lanes 4–7 → J5 |

---

## 5. Memory Subsystem

### 5.1 DDR4 SDRAM

| Parameter | Value |
|---|---|
| Total capacity | 2 GB |
| Organization | 64-bit data bus (8× 8-bit ×8 DRAM devices) |
| Type | DDR4-1600 (800 MHz clock, 1600 MT/s) |
| Interface standard | JEDEC JESD79-4B |
| VDDQ | 1.2 V (POD12 / SSTL-12) |
| VTT | 0.6 V |
| CAS latency | 11 (at DDR4-1600) |
| tRCD | 11 |
| tRP | 11 |
| ECC | Not supported (no ECC DRAM fitted) |
| Avalon-MM data width | 128 bits (via EMI IP, 4-word burst minimum) |
| Avalon-MM address width | 27 bits (`avl_address[26:0]`, word-addressed at 128-bit granularity) |
| Byte-enable width | 16 bits (`avl_byteenable[15:0]`) |

#### DDR4 Signal Groups

| Group | Signals | Count | Notes |
|---|---|---|---|
| Address | `A[16:0]` | 17 | Row/column/bank address |
| Bank group | `BG[1:0]` | 2 | Bank group select |
| Bank address | `BA[1:0]` | 2 | Within-group bank select |
| Command | `RAS_N`, `CAS_N`, `WE_N` (muxed as `A[16:14]` in DDR4) | — | DDR4 command encoding |
| Control | `CS_N`, `CKE`, `ODT`, `RESET_N`, `ACT_N`, `PAR` | 6 | |
| Clock | `CK_P`, `CK_N` | 2 | Differential clock |
| Data | `DQ[63:0]` | 64 | Bidirectional data |
| Data strobe | `DQS_P[7:0]`, `DQS_N[7:0]` | 16 | Differential per-byte lane |
| Data mask | `DM_N[7:0]` | 8 | Write data mask (DBI mode) |
| Alert | `ALERT_N` | 1 | Parity error / CRC alert |

### 5.2 EPCQ-L Configuration Flash

| Parameter | Value |
|---|---|
| Device | EPCQL512 (or compatible W25Q512) |
| Capacity | 512 Mb (64 MB) |
| Interface | Quad SPI (AS×4) |
| Voltage | 3.3 V |
| Max read clock | 80 MHz (SDR), 160 MHz (DDR) |
| Usage | FPGA bitstream storage; loaded on FPGA power-on via DCLK/DATA0/nCSO |

---

## 6. PCIe Interface

| Parameter | Value |
|---|---|
| Connector | J7 — PCIe ×8 edge (×4 active lanes) |
| Physical lanes | ×8 gold fingers; lanes 4–7 unpopulated on FPGA side |
| Active lanes | ×4 (lanes 0–3) |
| Generation | Gen2 (5 GT/s per lane) |
| Hard IP | Arria 10 GX Hard IP for PCI Express (2 hard IP blocks available; block 0 used) |
| Reference clock | `PCIE_REFCLK_P/N` — 100 MHz differential, SSC-capable |
| PERST# | Active-low from PCIe host via edge connector; buffered to FPGA GPIO |
| Avalon-ST data width | 128 bits (Gen2 ×4 = 20 Gbps raw; ~16 Gbps theoretical throughput) |
| BAR0 | 4 KB scratchpad loopback (implemented in `pcie_bar0_loopback_avst.sv`) |
| Wake# | Open-drain to PCIe edge; not connected in this design |
| SMBus | Not connected |

### 6.1 PCIe Transceiver Lanes

| FPGA Transceiver | PCIe Lane | Direction |
|---|---|---|
| GXB_TX[0]_P/N | Lane 0 TX | FPGA → Host |
| GXB_RX[0]_P/N | Lane 0 RX | Host → FPGA |
| GXB_TX[1]_P/N | Lane 1 TX | FPGA → Host |
| GXB_RX[1]_P/N | Lane 1 RX | Host → FPGA |
| GXB_TX[2]_P/N | Lane 2 TX | FPGA → Host |
| GXB_RX[2]_P/N | Lane 2 RX | Host → FPGA |
| GXB_TX[3]_P/N | Lane 3 TX | FPGA → Host |
| GXB_RX[3]_P/N | Lane 3 RX | Host → FPGA |

---

## 7. FMC Connectors

Both FMC slots conform to **VITA 57.1**. The board supports FMC+ (VITA 57.4) mechanical form factor but not the additional LVDS banks.

### 7.1 FMC HPC — J5

| Parameter | Value |
|---|---|
| Connector | Samtec ASP-134488-01 (or equivalent) 400-pin HPC |
| VITA standard | VITA 57.1 HPC |
| VADJ | 1.8 V (board-supplied, adjustable 1.2–3.3 V via I2C VADJ regulator) |
| Transceiver lanes | 4× Arria 10 GX GXB lanes routed to DP[0..3]_M2C/C2M |
| LVDS pairs — LA bank | 34 differential pairs (LA00–LA33) |
| LVDS pairs — HA bank | 24 differential pairs (HA00–HA23) |
| LVDS pairs — HB bank | 22 differential pairs (HB00–HB21) |
| Total LVDS pairs | ~80 |
| Clock pairs | CLK0_M2C, CLK1_M2C (from Si5338 OUT3); CLK0_C2M, CLK1_C2M (from FPGA) |
| GA[1:0] | Geographic address pins — board pulls GA0=0, GA1=0 (I2C address offset = 0) |
| PRSNT_M2C_L | Active-low card present; pull-up on board; FPGA GPIO readable |
| PWR_GOOD | From FMC card PGOOD; monitored by MAX II CPLD |
| I2C | Shared I2C bus (SCL/SDA) to FMC EEPROM and system controller |

#### Transceiver Reference Clocks to J5

| FMC Pin | Signal | Source |
|---|---|---|
| GBT_CLK0_M2C_P/N | XCVR REFCLK 0 | From FMC card to FPGA transceiver |
| GBT_CLK1_M2C_P/N | XCVR REFCLK 1 | From FMC card to FPGA transceiver |

#### FMC HPC Transceiver Channels

| FMC Signal | FPGA GXB Channel | Max Data Rate |
|---|---|---|
| DP0_M2C_P/N (RX) / DP0_C2M_P/N (TX) | GXB lane 4 | 12.5 Gbps |
| DP1_M2C_P/N (RX) / DP1_C2M_P/N (TX) | GXB lane 5 | 12.5 Gbps |
| DP2_M2C_P/N (RX) / DP2_C2M_P/N (TX) | GXB lane 6 | 12.5 Gbps |
| DP3_M2C_P/N (RX) / DP3_C2M_P/N (TX) | GXB lane 7 | 12.5 Gbps |

### 7.2 FMC LPC — J6

| Parameter | Value |
|---|---|
| Connector | Samtec ASP-134486-01 (or equivalent) 160-pin LPC |
| VITA standard | VITA 57.1 LPC |
| VADJ | 1.8 V (same rail as J5) |
| Transceiver lanes | **None** — LPC has no DP (high-speed serial) rows |
| LVDS pairs — LA bank | 34 differential pairs (LA00–LA33) |
| Clock pairs | CLK0_M2C, CLK1_M2C |
| GA[1:0] | GA0=0, GA1=1 (I2C address offset = 2) |

### 7.3 FMC Expansion Card Options

#### HPC (J5) — Requires Transceivers

| Card | Use Case | Transceiver Rate |
|---|---|---|
| Opsero Ethernet FMC (quad 1GbE) | 4× 88E1111 SGMII PHYs; open-source Arria 10 reference design | 1.25 Gbps |
| Numato Ethernet FMC | Same PHYs, lower cost | 1.25 Gbps |
| Analog Devices AD-FMCDAQ2-EBZ | 1 GSPS ADC + 1 GSPS DAC, JESD204B | 6.0 Gbps |
| Analog Devices FMCOMMS3 | AD9361 2×2 MIMO RF (70 MHz–6 GHz), LVDS | LVDS only |
| Analog Devices FMCOMMS5 | Dual AD9361 (4×4 MIMO) | LVDS only |
| HiTech Global FMC-SFP+ | 4× SFP+ cages (10GbE via lanes) | 10.3125 Gbps |
| HiTech Global FMC-PCIe | PCIe Gen2 ×4 fan-out for DUT testing | 5.0 Gbps |
| Faster Technology FM-S14 | 4× SFP+ with on-card CDR | 10.3125 Gbps |
| Xilinx-compatible 10G cards | Most VITA 57.1 HPC cards with SFP/SFP+ | 10.3125 Gbps |

#### LPC (J6) — LVDS / GPIO Only

| Card | Use Case |
|---|---|
| HiTech Global FMC-GPIO | 68× LVDS GPIO breakout for logic analysis or DUT interface |
| Analog Devices AD-FMCINTERPOSER | Adapter for Arduino/Pmod boards |
| Custom breakout board | LPC is a simple 2-row 0.8 mm pitch connector; trivial to fabricate a passive breakout |

---

## 8. User I/O

### 8.1 LEDs

| Ref | FPGA Signal | Active | Function |
|---|---|---|---|
| D1 | `O_LED[0]` | High | User LED 0 — heartbeat or status |
| D2 | `O_LED[1]` | High | User LED 1 — DDR4 calibration done |
| D3 | `O_LED[2]` | High | User LED 2 — PCIe link up |
| D4 | `O_LED[3]` | High | User LED 3 — general purpose |
| D5 | CONF_DONE | High | FPGA configuration complete (not FPGA-driven) |
| D6 | POWER_GOOD | High | Board power good (not FPGA-driven) |

### 8.2 Push-Buttons

| Ref | FPGA Signal | Active | Function |
|---|---|---|---|
| SW3 | `I_CPU_RESET_N` | Low | CPU / system reset (synchronously deasserted in design) |
| SW4 | `I_USER_BTN` | Low | General purpose user input |

### 8.3 DIP Switches

#### SW1 — FPGA Configuration Mode

| SW1 Position | MSEL[4:0] | Config Mode |
|---|---|---|
| 0000 | 01010 | Active Serial ×1 (AS×1 from EPCQ) — **factory default** |
| 0001 | 01110 | Active Serial ×4 (AS×4 from EPCQ) |
| 0010 | 11010 | Fast Passive Parallel ×8 (FPP×8) |
| 0011 | 11110 | Fast Passive Parallel ×16 (FPP×16) |

> JTAG programming always works regardless of SW1. AS×1 is the recommended production mode.

#### SW2 — User DIP (4 bits)

General-purpose; readable as `I_USER_DIP[3:0]` from FPGA GPIO. No reserved bits.

### 8.4 UART / RS-232

| Signal | FPGA Pin | FPGA direction | Connector |
|---|---|---|---|
| TX | `O_UART_TX` | Output | J14 pin 3 (DB-9 RXD) via MAX3232 |
| RX | `I_UART_RX` | Input | J14 pin 2 (DB-9 TXD) via MAX3232 |

Standard configuration: 115200 baud, 8N1. MAX3232 level shifter between FPGA 3.3 V LVCMOS and RS-232 ±12 V.

---

## 9. JTAG and Configuration

### 9.1 On-Board USB Blaster II (U4)

| Parameter | Value |
|---|---|
| Controller | Cypress EZ-USB FX2LP (CY7C68013A) |
| USB connector | USB Type-B or Micro-B (board variant dependent) |
| Protocol | Intel JTAG over USB |
| Speed | ~24 MB/s maximum transfer |
| JTAG chain | FPGA (U1) only — MAX II CPLD has separate dedicated JTAG |
| SignalTap II | Supported (requires JTAG link during operation) |

### 9.2 External JTAG Header (J13)

10-pin (2×5), 2.54 mm pitch:

| Pin | Signal | Direction |
|---|---|---|
| 1 | TCK | Input to FPGA |
| 3 | TDO | Output from FPGA |
| 5 | TMS | Input to FPGA |
| 7 | nTRST | Input (optional reset) |
| 9 | TDI | Input to FPGA |
| 2,4,6,8,10 | GND | — |

External JTAG cable (Intel USB Blaster, Altera ByteBlaster, or compatible) plugged here will bypass the on-board USB Blaster II if the USB cable is disconnected.

### 9.3 JTAG Chain

```
USB Blaster II (CY7C68013A)
    └─► TDI → [Arria 10 GX FPGA U1] → TDO
```

The MAX II CPLD (U5) has a **separate** dedicated JTAG port via a secondary header (not J13). It does not appear in the Arria 10 JTAG chain.

### 9.4 Configuration Flow

1. Apply 12 V power.
2. CPLD completes power-up sequencing (≈50 ms).
3. FPGA releases from reset → begins Active Serial ×1 load from EPCQ-L.
4. CONF_DONE LED (D5) lights when bitstream loads successfully.
5. For JTAG programming: connect USB Blaster II → open Quartus Programmer → select `.sof` file → Program.

---

## 10. QSFP+ Interface

| Parameter | Value |
|---|---|
| Connectors | J9–J12 — 4× QSFP+ (SFF-8436) cages |
| Lanes per port | 4× differential (TX + RX) |
| Total lanes | 16× TX + 16× RX |
| Max data rate | 10.3125 Gbps per lane (40G QSFP+ total per port) |
| Reference clock | 156.25 MHz from Si5338 OUT2 |
| Cage power | 3.3 V from board (3.5 W max per cage per QSFP+ spec) |
| I2C | Each cage has separate I2C address for module management (via CPLD mux) |
| TX disable | FPGA GPIO per cage |
| Module present | FPGA GPIO per cage (active-low) |

> The QSFP+ lanes use separate GXB transceiver channels from the PCIe and FMC channels.

---

## 11. I2C Bus

The board uses a shared I2C bus managed by the MAX II CPLD. FPGA acts as I2C master after configuration.

| Device | Address (7-bit) | Function |
|---|---|---|
| Si5338 | 0x70 | Clock synthesizer |
| DDR4 SPD EEPROM | 0x50 | SO-DIMM serial presence detect |
| FMC HPC EEPROM | 0x50 + GA offset | FMC card VITA 57.1 EEPROM |
| FMC LPC EEPROM | 0x52 | FMC LPC card EEPROM |
| QSFP cage 0 | 0x50 (muxed) | QSFP module management |
| QSFP cages 1–3 | 0x50 (muxed) | QSFP module management |
| MAX II CPLD | 0x34 | Board management registers |
| Voltage monitor | 0x2C | INA230 / LM75 thermal |

---

## 12. Project SoC Architecture

### 12.1 Block Diagram

```
I_CLK_100MHZ ──► cpu_pll_0 (altera_pll) ──► w_cpu_clk (100 MHz)
                                              │
                 ┌────────────────────────────┘
                 │
                 ▼
        mips32_1x2 (4-core MIPS32)
          ├── I-bus AHB ──► ddr_arb Port 0 ─┐
          ├── D-bus AHB ──► ddr_arb Port 1 ─┤──► ddr_local_async_bridge ──► ddr4_0 (EMI)
          └── P-bus AHB ──► periph_top       │         (w_ddr4_phy_clk domain)
                             (UART/Timer/IRQ)│
                                             │
I_PCIE_REFCLK ──► pcie_0 (Hard IP Gen2 x4) ──► pcie_bar0_loopback_avst
                                             │     (BAR0 scratchpad 256×32)
                                             └──► ddr_arb Port 2 (DMA)
```

### 12.2 Clock Domains

| Domain | Source | Frequency | Notes |
|---|---|---|---|
| `w_cpu_clk` | `cpu_pll_0` from `I_CLK_100MHZ` | 100 MHz | CPU + AHB + periph |
| `w_ddr4_phy_clk` | DDR4 EMI IP internal PLL | ~200 MHz | DDR4 Avalon-MM |
| `w_core_clk` | PCIe Hard IP | 125 MHz (Gen2) | Avalon-ST PCIe |

CDC crossings:
- CPU → DDR4: `ddr_local_async_bridge` (FIFO-based, Gray pointer sync)
- CPU → PCIe: false-path (CSR only, slow path)

### 12.3 Address Map

| Region | Base | Size | Target |
|---|---|---|---|
| Boot ROM | `0x1FC0_0000` | 64 KB | `boot_rom_ahb` |
| Peripherals (UART, Timer, GPIO, IRQ) | `0x1000_0000` | 256 MB | `periph_top` |
| DDR4 data window | `0x8000_0000` | 2 GB | `ddr_arb` → DDR4 EMI |
| PCIe BAR0 (scratchpad) | `0xFE00_0000` | 4 KB | `pcie_bar0_loopback_avst` |

### 12.4 DDR4 Arbiter — 128-bit Quarter Addressing

AHB address bits `[3:2]` select which 32-bit quarter of the 128-bit Avalon-MM word:

| `addr[3:2]` | `avl_byteenable[15:0]` | `avl_writedata` bits |
|---|---|---|
| `2'b00` | `16'h000F` | `[31:0]` |
| `2'b01` | `16'h00F0` | `[63:32]` |
| `2'b10` | `16'h0F00` | `[95:64]` |
| `2'b11` | `16'hF000` | `[127:96]` |

---

## 13. IP Generation (Required Before Synthesis)

Open **Quartus Prime Pro 24.1std → Platform Designer** and generate:

| IP Instance | IP Type | Key Parameters | Output Path |
|---|---|---|---|
| `cpu_pll_0` | `altera_pll` (fPLL) | Input: 100 MHz; Output[0]: 100 MHz; Bandwidth: Auto | `ip/cpu_pll_0/` |
| `ddr4_0` | External Memory Interface IP (EMIF) | DDR4-1600, ×64 data, 2 GB, 128-bit Avalon-MM, mem clock 800 MHz | `ip/ddr4_0/` |
| `pcie_0` | Hard IP for PCI Express | Gen2 ×4, 128-bit Avalon-ST, BAR0: 4 KB, Lanes: 4, REFCLK: 100 MHz | `ip/pcie_0/` |

After generation, the `.qip` descriptor files are automatically referenced by `syn/fpga_top.qsf` (stubs already present). Do not commit the generated RTL — see `ip/.gitignore`.

---

## 14. Synthesis

```bash
export LM_LICENSE_FILE=<valid-quartus-pro-license>

cd iadtm_fpga/Altera/Arria10GX_10AX115
make synth   # quartus_map  (Analysis & Synthesis)
make fit     # quartus_fit  (Fitter / Place-and-Route)
make asm     # quartus_asm  (Assembler → .sof bitstream)
make bit     # full flow: synth + fit + asm
```

> **License requirement:** Arria 10 GX 1150 requires **Quartus Prime Pro Edition** (or Standard Edition with Arria 10 device support subscription). The NAS license server `1702@alm8compute` currently serves only Microchip/Actel features and does not include Intel Quartus licenses.
>
> Options to unblock:
> - Intel web license (node-locked, free for eligible development use): https://licensing.intel.com
> - Quartus Prime Pro 24.x 60-day evaluation: https://www.intel.com/quartus-downloads

---

## 15. Pin Assignments (Pending)

All `set_location_assignment` entries in `syn/fpga_top.qsf` are commented out. Populate from the DK-DEV-10AX115ES schematic / UG-1159 pin table.

| Top-Level Port | I/O Standard | Notes |
|---|---|---|
| `I_CLK_100MHZ` | LVDS (LVDS_E_3R) or LVCMOS18 | 100 MHz system clock from Si5338 |
| `I_PCIE_REFCLK_P/N` | PCIe REFCLK (dedicated input) | 100 MHz, AC-coupled |
| `I_PCIE_PERST_N` | LVCMOS33 | From PCIe edge connector |
| `IO_PCIE_TX_P/N[3:0]` | PCIe GXB (dedicated) | Hard IP transceiver lanes 0–3 |
| `IO_PCIE_RX_P/N[3:0]` | PCIe GXB (dedicated) | Hard IP transceiver lanes 0–3 |
| `IO_DDR4_A[16:0]` | SSTL-12 | DDR4 address (1.2 V bank) |
| `IO_DDR4_DQ[63:0]` | POD12 | DDR4 data (1.2 V bank) |
| `IO_DDR4_DQS_P/N[7:0]` | Differential POD12 | DDR4 data strobe |
| `IO_DDR4_DM_N[7:0]` | POD12 | DDR4 write data mask |
| `O_DDR4_CK_P/N` | Differential SSTL-12 | DDR4 clock |
| `O_DDR4_CKE` | SSTL-12 | DDR4 clock enable |
| `O_DDR4_CS_N` | SSTL-12 | DDR4 chip select |
| `O_DDR4_ACT_N` | SSTL-12 | DDR4 activate command |
| `O_DDR4_RAS_N` / `O_DDR4_CAS_N` / `O_DDR4_WE_N` | SSTL-12 | (muxed onto A[16:14] in DDR4) |
| `O_DDR4_ODT` | SSTL-12 | DDR4 on-die termination |
| `O_DDR4_RESET_N` | LVCMOS12 | DDR4 reset |
| `O_DDR4_BG[1:0]` | SSTL-12 | DDR4 bank group |
| `O_DDR4_BA[1:0]` | SSTL-12 | DDR4 bank address |
| `O_UART_TX` | LVCMOS33 | UART TX to J14 pin 3 |
| `I_UART_RX` | LVCMOS33 | UART RX from J14 pin 2 |
| `O_LED[3:0]` | LVCMOS33 | User LEDs D1–D4 (active-high) |
| `I_CPU_RESET_N` | LVCMOS33 | Push-button SW3 (active-low) |
| `I_USER_BTN` | LVCMOS33 | Push-button SW4 (active-low) |

---

## 16. Known Issues

| Severity | Issue |
|---|---|
| Critical | No Quartus Prime Pro license — synthesis blocked. See §14 for resolution options. |
| High | IP not generated: `cpu_pll_0`, `ddr4_0`, `pcie_0`. Must generate in Platform Designer before `make synth`. |
| High | Pin location assignments missing — all `set_location_assignment` commented out in `syn/fpga_top.qsf`. Populate from DK-DEV-10AX115ES schematic (UG-1159). |
| Medium | DDR4 EMI PHY clock frequency confirmed at ~200 MHz (800 MT/s) but EMIF IP calibration timing must be validated on hardware after first bring-up. |
| Medium | `ddr_local_async_bridge` CDC false paths in `syn/fpga_top.sdc` assume 200 MHz DDR4 PHY clock; update if EMI IP generates a different frequency. |
| Low | User LED assignments (D1=heartbeat, D2=DDR4 cal done, D3=PCIe link up) are conventions in `fpga_top.sv` — update if board schematic assigns different physical LEDs. |
