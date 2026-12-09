# axim_spi

**Unit path:** `iadtm_ip/units/axim/axim_spi`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

AXI4-Lite slave SPI master controller. Wraps an embedded SPI-master FSM
(`spi_master`) behind a small register file: software programs
command/address/data, optionally selects a chip-select and phase mask,
writes a single start bit, polls a busy flag (or services an interrupt),
and reads back the captured MISO data. The SPI clock is derived from the
AXI clock by integer division (`AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ`).
Clock polarity (`CPOL`), sample-edge phase (`CPHA`), and the chip-select
vector width (`NUM_CS`) are compile-time parameters.

Shared core architecture:

- Generic SPI protocol core lives at `iadtm_ip/units/peripheral/spi/hdl/spi_master.sv`.
- `axim_spi` provides the AXI4-Lite register-map front end around that core.
- `apb_spi` provides the APB register-map front end around the same core.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [AXI4-Lite Write Address Channel](#42-axi4-lite-write-address-channel)
   - 4.3 [AXI4-Lite Write Data Channel](#43-axi4-lite-write-data-channel)
   - 4.4 [AXI4-Lite Write Response Channel](#44-axi4-lite-write-response-channel)
   - 4.5 [AXI4-Lite Read Address Channel](#45-axi4-lite-read-address-channel)
   - 4.6 [AXI4-Lite Read Data Channel](#46-axi4-lite-read-data-channel)
   - 4.7 [SPI Bus](#47-spi-bus)
5. [Register Map](#5-register-map)
   - 5.1 [Address Decode](#51-address-decode)
   - 5.2 [CMD (0x00)](#52-cmd-0x00)
   - 5.3 [ADR (0x04)](#53-adr-0x04)
   - 5.4 [WDATA (0x08)](#54-wdata-0x08)
   - 5.5 [RDATA (0x0C)](#55-rdata-0x0c)
   - 5.6 [CTRL (0x10)](#56-ctrl-0x10)
   - 5.7 [STATUS (0x14)](#57-status-0x14)
   - 5.8 [CS_SEL (0x18)](#58-cs_sel-0x18)
   - 5.9 [PHASE_EN (0x1C)](#59-phase_en-0x1c)
   - 5.10 [IRQ (0x20)](#510-irq-0x20)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [AXI Write Protocol](#61-axi-write-protocol)
   - 6.2 [AXI Read Protocol](#62-axi-read-protocol)
   - 6.3 [SPI Transaction Sequence](#63-spi-transaction-sequence)
   - 6.4 [Reset](#64-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Register-Map Generation (PeakRDL)](#8-register-map-generation-peakrdl)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-legacy-mapped-synthesis-sky130hd)
   - 9.3 [FPGA Place and Route](#93-fpga-place-and-route)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)

---

## 1. Overview

`axim_spi` exposes a register-mapped front end to an SPI master core. The
register file holds the command byte, address byte, and write data for the
next transaction, plus a one-shot start bit and a busy status bit.

Software sequence for a write transaction:

```
write CMD    = 0x01
write ADR    = <slave register address>
write WDATA  = <data to send>
write CTRL   = 0x1            // start
poll  STATUS until bit 0 = 0  // wait for idle
```

Software sequence for a read transaction:

```
write CMD    = 0x05
write ADR    = <slave register address>
write CTRL   = 0x1            // start
poll  STATUS until bit 0 = 0  // wait for idle
read  RDATA                   // captured MISO data
```

The embedded `spi_master` FSM runs the seven-state sequence
`IDLE → START → OUT_COMMAND → OUT_ADDRESS → {OUT_DATA | IN_DATA} → STOP →
IDLE`, transmitting MSB-first. The CMD opcode chosen by software selects the
write (`0x01`) or read (`0x05`) data-phase direction.

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_spi.sv`         | `axim_spi`        | **Complete** — AXI4-Lite slave register-file wrapper |
| `../../peripheral/spi/hdl/spi_master.sv`  | `spi_master` | **Complete** — SPI-master FSM with controller (cmd/adr/data/start/done) interface |

---

## 3. Parameters

| Parameter        | Default | Description |
|------------------|---------|-------------|
| `AXI_CLK_IN_MHZ` | `200`   | AXI clock frequency in MHz (drives the SPI clock divider) |
| `SPI_CLK_IN_MHZ` | `10`    | Target SPI clock frequency in MHz |
| `SC`             | `8`     | SPI command field width in bits |
| `SA`             | `8`     | SPI address field width in bits |
| `SD`             | `32`    | SPI data    field width in bits |
| `A`              | `32`    | AXI address width in bits |
| `D`              | `32`    | AXI data    width in bits |
| `CPOL`           | `0`     | SCLK idle polarity. `0` = SCLK idles low; `1` = SCLK idles high. Implemented as an XOR on the output line. |
| `CPHA`           | `0`     | Sample-edge selector. `0` = MISO sampled on the leading edge, MOSI changes on the trailing edge; `1` = MOSI launched on the leading edge, MISO sampled on the trailing edge. See [§6.3](#63-spi-transaction-sequence). |
| `NUM_CS`         | `1`     | Width of the `o_spi_cs` vector. The bit indexed by `CS_SEL` is asserted (active-low) during a transaction; all other bits stay high. |
| `CSW`            | _derived_ | `(NUM_CS > 1) ? $clog2(NUM_CS) : 1` — width of the `CS_SEL` field. Derived from `NUM_CS`; do not override. |

Constraints:

- `SC <= D`, `SA <= D`, `SD <= D` (each SPI field must fit in one AXI word).
- `AXI_CLK_IN_MHZ` must be an even multiple of `SPI_CLK_IN_MHZ` (so the
  half-period count `CD = (AXI_CLK / SPI_CLK) / 2` is non-degenerate).
- `CS_SEL` values larger than `NUM_CS - 1` are out of range. The wrapper
  rejects such writes: the register keeps its previous value and the write
  responds with `bresp = SLVERR`.

---

## 4. Port Map

All ports follow the IADTM coding standard direction prefix convention
(`i_` = input, `o_` = output). See
[`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `i_clk`  | in  | 1     | System clock |
| `i_rst_n` | in  | 1     | Active-low asynchronous reset |

### 4.2 AXI4-Lite Write Address Channel

| Port              | Dir | Width     | Description |
|-------------------|-----|-----------|-------------|
| `i_s_axi_awvalid` | in  | 1         | Write address valid |
| `o_s_axi_awready` | out | 1         | Write address ready |
| `i_s_axi_awaddr`  | in  | `[A-1:0]` | Write address (full width decoded — see [§5.1](#51-address-decode)) |

### 4.3 AXI4-Lite Write Data Channel

| Port             | Dir | Width       | Description |
|------------------|-----|-------------|-------------|
| `i_s_axi_wvalid` | in  | 1           | Write data valid |
| `o_s_axi_wready` | out | 1           | Write data ready |
| `i_s_axi_wdata`  | in  | `[D-1:0]`   | Write data |
| `i_s_axi_wstrb`  | in  | `[D/8-1:0]` | Per-byte write strobes (honoured) |

### 4.4 AXI4-Lite Write Response Channel

| Port             | Dir | Width | Description |
|------------------|-----|-------|-------------|
| `o_s_axi_bvalid` | out | 1     | Write response valid |
| `i_s_axi_bready` | in  | 1     | Write response ready |
| `o_s_axi_bresp`  | out | 2     | Write response (`2'b00` = OKAY, `2'b10` = SLVERR for unmapped offsets or an out-of-range `CS_SEL` value) |

### 4.5 AXI4-Lite Read Address Channel

| Port              | Dir | Width     | Description |
|-------------------|-----|-----------|-------------|
| `i_s_axi_arvalid` | in  | 1         | Read address valid |
| `o_s_axi_arready` | out | 1         | Read address ready |
| `i_s_axi_araddr`  | in  | `[A-1:0]` | Read address (full width decoded — see [§5.1](#51-address-decode)) |

### 4.6 AXI4-Lite Read Data Channel

| Port             | Dir | Width     | Description |
|------------------|-----|-----------|-------------|
| `o_s_axi_rvalid` | out | 1         | Read data valid |
| `i_s_axi_rready` | in  | 1         | Read data ready |
| `o_s_axi_rdata`  | out | `[D-1:0]` | Read data |
| `o_s_axi_rresp`  | out | 2         | Read response (`2'b00` = OKAY, `2'b10` = SLVERR for unmapped offsets) |

### 4.7 SPI Bus

| Port         | Dir | Width        | Description |
|--------------|-----|--------------|-------------|
| `o_spi_cs`   | out | `[NUM_CS-1:0]` | SPI chip-select vector (active-low). The bit indexed by `CS_SEL` asserts during a transaction; all others stay high. |
| `o_spi_sclk` | out | 1            | SPI serial clock (free-runs only during the data-shift states). Idle level set by `CPOL`. |
| `o_spi_mosi` | out | 1            | Master out, slave in (MSB first) |
| `i_spi_miso` | in  | 1            | Master in, slave out (sampled MSB first during IN_DATA) |
| `o_spi_dir`  | out | 1            | 3-wire direction (`1` = output / `0` = input) for half-duplex pads |

### 4.8 Interrupt

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `o_irq`  | out | 1     | Level-sensitive interrupt request. Asserted while `IRQ.pending = 1` *and* `IRQ.enable = 1`. See [§5.10](#510-irq-0x20). |

---

## 5. Register Map

**Source of truth:** [`rdl/axim_spi.rdl`](rdl/axim_spi.rdl) (SystemRDL 2.0).
This README mirrors the RDL — regenerate the IP-XACT / C-header / HTML
artifacts via the `rdl-*` Makefile targets (see
[§8](#8-register-map-generation-peakrdl)).

### 5.1 Address Decode

The decoder compares the full `A`-bit AXI address against the nine mapped
offsets. Unmapped addresses do **not** alias — they return `2'b10` (SLVERR)
on both read and write channels.

| Offset | Name       | Access  | Reset         | Description |
|--------|------------|---------|---------------|-------------|
| `0x00` | `CMD`      | R/W     | `0x0000_0000` | SPI command byte (lower `SC` bits) |
| `0x04` | `ADR`      | R/W     | `0x0000_0000` | SPI address byte (lower `SA` bits) |
| `0x08` | `WDATA`    | R/W     | `0x0000_0000` | SPI write data (lower `SD` bits) |
| `0x0C` | `RDATA`    | RO      | `0x0000_0000` | Captured MISO read data |
| `0x10` | `CTRL`     | W1S/RO0 | `0x0000_0000` | Bit 0 = start (self-clearing); reads as 0 |
| `0x14` | `STATUS`   | RO      | `0x0000_0000` | Bit 0 = busy (1 = transaction in progress) |
| `0x18` | `CS_SEL`   | R/W     | `0x0000_0000` | Chip-select index, `[CSW-1:0]`. Upper bits read as 0. Writes of a value `>= NUM_CS` return `bresp = SLVERR` and are dropped. |
| `0x1C` | `PHASE_EN` | R/W     | `0x0000_0003` | Bit 0 = `adr_en`, bit 1 = `dat_en`. Default = full transaction (both enabled). |
| `0x20` | `IRQ`      | mixed   | `0x0000_0000` | Bit 0 = `pending` (W1C), bit 1 = `enable` (R/W) |
| other  | —          | —       | —             | Reads return 0 with `rresp = SLVERR`; writes are dropped with `bresp = SLVERR` |

### 5.2 CMD (0x00)

SPI command byte transmitted first in every transaction (MSB-first). The
master compares this value against its internal `WRITE_CMD = 0x01` and
`READ_CMD = 0x05` constants to choose the data-phase direction.

Only byte-strobe 0 is honoured on write (the upper bytes of `i_s_axi_wdata`
are ignored). Upper bits read as zero.

| Bits      | Name  | Access | Reset | Description |
|-----------|-------|--------|-------|-------------|
| `[D-1:SC]` | —    | RO     | `0`   | Reserved. Reads as zero. |
| `[SC-1:0]` | `cmd` | R/W   | `0`   | SPI command byte (`0x01` = write, `0x05` = read). |

### 5.3 ADR (0x04)

SPI address byte transmitted after CMD. Only byte-strobe 0 is honoured on
write; upper bits read as zero.

| Bits      | Name  | Access | Reset | Description |
|-----------|-------|--------|-------|-------------|
| `[D-1:SA]` | —    | RO     | `0`   | Reserved. Reads as zero. |
| `[SA-1:0]` | `adr` | R/W   | `0`   | SPI address byte. |

### 5.4 WDATA (0x08)

Write data transmitted on MOSI during the data phase of a write transaction
(`CMD == 0x01`). Ignored for read transactions. Byte-lane strobes are
honoured on AXI write.

| Bits       | Name    | Access | Reset | Description |
|------------|---------|--------|-------|-------------|
| `[D-1:SD]` | —       | RO     | `0`   | Reserved (if `SD < D`). |
| `[SD-1:0]` | `wdata` | R/W    | `0`   | SPI write data, MSB-first. |

### 5.5 RDATA (0x0C)

Last captured MISO read data. Updated by hardware during the data phase of a
read transaction (`CMD == 0x05`). Read-only; writes return OKAY and are
silently dropped (no register state changes).

| Bits       | Name    | Access | Reset | Description |
|------------|---------|--------|-------|-------------|
| `[D-1:SD]` | —       | RO     | `0`   | Reserved (if `SD < D`). |
| `[SD-1:0]` | `rdata` | RO     | `0`   | Captured MISO data from the most recent read transaction. |

### 5.6 CTRL (0x10)

Writing bit 0 = 1 launches a SPI transaction using the currently programmed
`CMD`, `ADR`, and (for writes) `WDATA`. The bit is self-clearing in hardware
and always reads as zero. Only byte-strobe 0 is honoured. Writing bit 0 = 0
is a no-op.

The wrapper latches the start request and gates it with the master's
`done` signal, so the master only sees a one-cycle pulse on the next cycle
where it is in `S_IDLE`. Issuing a start while the master is busy is a
software error and will be ignored once the master returns to idle (the
latched request is consumed by the first idle cycle the master sees).

| Bits     | Name    | Access | Reset | Description |
|----------|---------|--------|-------|-------------|
| `[D-1:1]` | —      | RO      | `0`   | Reserved. Writes ignored; reads as zero. |
| `[0:0]`   | `start` | W1S/RO0 | `0`   | Write 1 to start a transaction. Self-clearing. |

### 5.7 STATUS (0x14)

Read-only transaction status. Software polls bit 0 (busy) after starting a
transaction; bit 0 clears when the SPI master returns to `S_IDLE`. Writes
return OKAY and are silently dropped.

| Bits     | Name   | Access | Reset | Description |
|----------|--------|--------|-------|-------------|
| `[D-1:1]` | —     | RO     | `0`   | Reserved. Reads as zero. |
| `[0:0]`   | `busy` | RO    | `0`   | `1` = SPI master busy; `0` = idle / ready. |

### 5.8 CS_SEL (0x18)

Chip-select index for multi-slave buses. The bit of `o_spi_cs` indexed by
`CS_SEL` asserts (active-low) during a transaction; all other bits remain
high. Only byte-strobe 0 is honoured on write. Upper bits read as zero.

| Bits        | Name     | Access | Reset | Description |
|-------------|----------|--------|-------|-------------|
| `[D-1:CSW]` | —        | RO     | `0`   | Reserved (if `CSW < D`). |
| `[CSW-1:0]` | `cs_sel` | R/W    | `0`   | Chip-select index, `0 .. NUM_CS-1`. |

A write whose value is `>= NUM_CS` (compared over the full write word, so
`4` on a four-line bus does not alias to `0`) is rejected: `CS_SEL` keeps its
previous value and the write responds with `bresp = SLVERR`. A write with no
byte strobes is a no-op and returns OKAY. With `NUM_CS = 1` (default) the only
valid value is `0` and `CSW = 1`.

### 5.9 PHASE_EN (0x1C)

Per-phase enables for variable-length transactions. The CMD phase is
always transmitted (the command opcode also selects write vs read
direction). Setting `adr_en = 0` skips the address phase; setting
`dat_en = 0` skips the data phase. Only byte-strobe 0 is honoured on
write.

| Bits      | Name     | Access | Reset | Description |
|-----------|----------|--------|-------|-------------|
| `[D-1:2]` | —        | RO     | `0`   | Reserved. |
| `[1:1]`   | `dat_en` | R/W    | `1`   | `1` = include DATA phase (OUT_DATA or IN_DATA); `0` = skip. |
| `[0:0]`   | `adr_en` | R/W    | `1`   | `1` = include ADR phase; `0` = skip. |

Combinations:

- `adr_en=1, dat_en=1` → full `CMD + ADR + DATA` transaction (default).
- `adr_en=0, dat_en=1` → `CMD + DATA` (e.g. flash WRSR).
- `adr_en=1, dat_en=0` → `CMD + ADR` (status pulse / address-only ping).
- `adr_en=0, dat_en=0` → `CMD`-only (e.g. flash WREN).

### 5.10 IRQ (0x20)

Sticky busy → idle interrupt. The `pending` bit latches on every SPI
master idle-rising-edge and is cleared by software writing `1`
(write-1-to-clear). The `enable` bit masks the external `o_irq` line —
`pending` still latches when disabled, so software can switch to
interrupt-driven operation later without missing the edge.

| Bits      | Name      | Access  | Reset | Description |
|-----------|-----------|---------|-------|-------------|
| `[D-1:2]` | —         | RO      | `0`   | Reserved. |
| `[1:1]`   | `enable`  | R/W     | `0`   | `1` = unmask `o_irq`; `0` = mask. |
| `[0:0]`   | `pending` | W1C/RO  | `0`   | Set by HW on busy → idle; write 1 to clear. |

`o_irq` is asserted while `pending & enable` is true. Writing `pending = 1`
in the same cycle that the master returns to idle is a benign race; the
hardware **set** wins so the edge is never lost.

---

## 6. Protocol Behavior

Timing diagrams below are [WaveDrom](https://wavedrom.com/) JSON. Paste the
fenced block into <https://wavedrom.com/editor.html> for a rendered waveform,
or use a WaveDrom-aware Markdown preview.

### 6.1 AXI Write Protocol

The AW and W channels are accepted independently. `o_s_axi_awready` and
`o_s_axi_wready` are both asserted out of reset; each deasserts when its
handshake completes and the captured value is latched (into `r_aw_done` /
`r_w_done`). The write commits in the cycle after both have arrived: byte
lanes selected by `r_wstrb` update the addressed register; writes to mapped
RO offsets (`RDATA`, `STATUS`) are ignored (OKAY); writes to **any other
offset** are dropped with `o_s_axi_bresp = 2'b10` (SLVERR).
`o_s_axi_bvalid` then asserts and clears the cycle after the master
accepts the response. `o_s_axi_awready` and `o_s_axi_wready` rise again at the B handshake, so one
write is in flight at a time (until 2026-12-07 they rose at the commit, and a second
write that committed while the first B was pending lost a response; `BUG-076`).

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p........" },
    { "name": "i_s_axi_awvalid",  "wave": "01...0..." },
    { "name": "o_s_axi_awready",  "wave": "10....1.." },
    { "name": "i_s_axi_awaddr",   "wave": "x3...x...", "data": ["ADDR_CMD"] },
    { "name": "i_s_axi_wvalid",   "wave": "0.1..0..." },
    { "name": "o_s_axi_wready",   "wave": "1.0...1.." },
    { "name": "i_s_axi_wdata",    "wave": "x.4..x...", "data": ["WDATA"] },
    { "name": "i_s_axi_wstrb",    "wave": "x.5..x...", "data": ["WSTRB"] },
    { "name": "o_s_axi_bvalid",   "wave": "0....10.." },
    { "name": "i_s_axi_bready",   "wave": "1........" },
    { "name": "o_s_axi_bresp",    "wave": "x....6x..", "data": ["OKAY/SLVERR"] },
    { "name": "r_cmd",            "wave": "x....=...", "data": ["committed"] }
  ],
  "head": { "text": "AXI4-Lite write: AW + W → commit → B" },
  "config": { "hscale": 1 }
}
```

Commit semantics (cycle marked “commit”):

- `CMD`, `ADR`: byte 0 update when `r_wstrb[0] = 1`; upper bytes ignored.
- `WDATA`: byte lanes where `r_wstrb[i] = 1` update.
- `CTRL`: if `r_wstrb[0] = 1` and `r_wdata_axi[0] = 1`, latch a start request.
- `CS_SEL`: if `r_wstrb[0] = 1` and `r_wdata_axi < NUM_CS`, update; if the value
  is `>= NUM_CS`, leave the register unchanged and return `bresp = SLVERR`.
- `RDATA`, `STATUS`: data dropped; `bresp = OKAY`.
- Anything else: data dropped; `bresp = SLVERR`.

### 6.2 AXI Read Protocol

`o_s_axi_arready` is asserted out of reset. On a successful AR handshake the
slave latches the response in the **same cycle**: `o_s_axi_rvalid` asserts,
`o_s_axi_rdata` carries the addressed register value (or `0` on an unmapped
offset), and `o_s_axi_rresp` is `OKAY` (mapped) or `SLVERR` (unmapped).
`o_s_axi_rvalid` clears and `o_s_axi_arready` reasserts the cycle after the
master accepts the read data.

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p......" },
    { "name": "i_s_axi_arvalid",  "wave": "01.0..." },
    { "name": "o_s_axi_arready",  "wave": "10..1.." },
    { "name": "i_s_axi_araddr",   "wave": "x3.x...", "data": ["ADDR"] },
    { "name": "o_s_axi_rvalid",   "wave": "0.10..." },
    { "name": "i_s_axi_rready",   "wave": "1......" },
    { "name": "o_s_axi_rdata",    "wave": "x.4x...", "data": ["RDATA"] },
    { "name": "o_s_axi_rresp",    "wave": "x.6x...", "data": ["OKAY/SLVERR"] }
  ],
  "head": { "text": "AXI4-Lite read: AR handshake → R same cycle" },
  "config": { "hscale": 1 }
}
```

### 6.3 SPI Transaction Sequence

Once software writes `CTRL[0] = 1`, the wrapper latches the request and
holds the master's `i_spi_start` high for exactly one cycle on the next
edge where the master is in `S_IDLE`. The master then walks through the
seven-state FSM (see `spi_master.sv`):

```wavedrom
{ "signal": [
    { "name": "i_clk",           "wave": "p..............." },
    { "name": "ctrl_write",      "wave": "010............." },
    { "name": "r_start_request", "wave": "0.1.0..........." },
    { "name": "w_spi_start",     "wave": "0..10..........." },
    { "name": "r_state",         "wave": "3...456=========", "data": ["IDLE","START","CMD","ADR","DATA(W or R)"] },
    { "name": "o_spi_cs",        "wave": "1...0.........1." },
    { "name": "o_spi_sclk",      "wave": "0.....p.p.p.p..." },
    { "name": "o_spi_mosi",      "wave": "x...===========x", "data": ["c7","c6","..","a7","..","d31","d30","..","d0"] },
    { "name": "w_spi_done",      "wave": "1...0.........1." },
    { "name": "STATUS.busy",     "wave": "0...1.........0." }
  ],
  "head": { "text": "Start pulse → FSM walk → idle (busy clears)" },
  "config": { "hscale": 1 }
}
```

For a **write** transaction (`CMD == 0x01`), `OUT_DATA` shifts `WDATA` out
on MOSI. For a **read** transaction (`CMD == 0x05`), `IN_DATA` captures
MISO into a register that `RDATA` returns. The captured value persists
until the next read transaction overwrites it.

`PHASE_EN` may skip the ADR and/or DATA phases — the FSM jumps directly
from `OUT_COMMAND` (or `OUT_ADDRESS`) to `STOP` when both are disabled,
or to the next enabled phase otherwise. CMD is always transmitted.

`o_spi_cs[CS_SEL]` is idle-high; it asserts on the `START → OUT_COMMAND`
transition and deasserts on `STOP → IDLE`. All other `o_spi_cs` bits stay
high throughout. `o_spi_dir = 1` while transmitting (CMD, ADR, OUT_DATA),
and `0` during IN_DATA — useful for 3-wire half-duplex pads.

**CPOL / CPHA.** The internal SCLK divider always idles low and toggles
every `CD = (AXI_CLK / SPI_CLK) / 2` AXI cycles. `o_spi_sclk` is the
internal SCLK XOR'd with `CPOL`, so the externally visible line idles
low for `CPOL=0` and high for `CPOL=1`. The *leading* edge is the first
toggle away from idle and the *trailing* edge the toggle back, whatever
`CPOL` is. Shifting and sampling are on opposite edges, half a period apart:

| `CPHA` | MOSI changes (launch) | MOSI sampled by slave | MISO sampled by master |
|--------|-----------------------|-----------------------|------------------------|
| `0`    | trailing edge (first bit is on the line before the first leading edge) | leading edge | leading edge |
| `1`    | leading edge          | trailing edge         | trailing edge |

With `CPHA=1`, CS and MOSI are held for one more half period after the last
trailing edge before CS is released, so the slave's last sample has hold time.
The four modes are checked against strict-timing slave models in the
`spi_master` testbench (see
[`peripheral/spi`](../../peripheral/spi/README.md)).

### 6.4 Reset

`i_rst_n` is **active-low asynchronous**. Sensitivity is
`@(posedge i_clk, negedge i_rst_n)` per
[§6 / §11 of the coding standard](../../../doc/CODING_STANDARDS.md). All
register state, all AXI handshake outputs, the AW/W capture flags, the
start-request latch, and the master's FSM/counters/shift register clear to
the values shown in [§5](#5-register-map).

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/axim_spi_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

The testbench drives the AXI-Lite slave port for register access and snoops
the SPI bus directly: a MOSI shift register accumulates transmitted bits on
every posedge of `o_spi_sclk`, and a `inject_miso` task drives MISO during
the `IN_DATA` phase to verify the captured `RDATA`.

### 7.2 Test Cases

| Test | Description |
|------|-------------|
| **T1**  | Reset — confirm `STATUS = 0` (idle) after reset release |
| **T2**  | Write `CMD` (`0x00`); read back; verify round-trip |
| **T3**  | Write `ADR` (`0x04`); read back; verify round-trip |
| **T4**  | Write `WDATA` (`0x08`); read back; verify round-trip |
| **T5**  | WRITE transaction (`CMD = 0x01`): program CMD/ADR/WDATA, write CTRL, poll STATUS until idle, snoop MOSI; verify `{cmd, adr, wdata}` matches |
| **T6**  | READ transaction (`CMD = 0x05`): program CMD/ADR, fork `inject_miso(0xCAFE_BABE)`, write CTRL, poll STATUS, read `RDATA`; verify captured value |
| **T7**  | Read unmapped offset (`0x20`); verify `rresp = 2'b10` (SLVERR) and `rdata = 0` |
| **T8**  | Write unmapped offset (`0x20`); verify `bresp = 2'b10` (SLVERR) and `CMD` unchanged |
| **T9**  | Write to `RDATA` (mapped RO); verify `bresp = OKAY` and `CMD` unchanged |
| **T10** | Write to `STATUS` (mapped RO); verify `bresp = OKAY` and `CMD` unchanged |
| **T11** | Partial-strobe write to `WDATA` (`wstrb = 4'b0001`); verify only byte 0 changes |
| **T12** | Read `CTRL`; verify it reads back as 0 (self-clearing start bit) |
| **T13** | `CS_SEL` write/read-back round-trip |
| **T14** | Multi-slave CS: with `CS_SEL = 2`, launch a transaction; verify the observed `o_spi_cs` pattern is `4'b1011` while busy and `4'b1111` at idle |
| **T15** | `PHASE_EN = 0x2` (skip ADR): verify exactly `SC + SD` SCLK edges fire and MOSI is `{cmd, wdata}` |
| **T16** | `PHASE_EN = 0x1` (skip DATA): verify exactly `SC + SA` SCLK edges fire and MOSI is `{cmd, adr}` |
| **T17** | `PHASE_EN = 0x0` (CMD-only): verify exactly `SC` SCLK edges fire and MOSI is `{cmd}` |
| **T18** | IRQ enabled: clear pending, enable, run a transaction; verify `o_irq` rises on idle, `IRQ` reads `0x3`, write 1 clears `pending`, `o_irq` falls |
| **T19** | IRQ disabled: pending still latches but `o_irq` stays 0; enabling later asserts `o_irq` from the already-set pending bit |
| **T20** | `CS_SEL` out-of-range writes (`NUM_CS`, `0x102`, `0xFFFF_FFFF`): `bresp = SLVERR` and `CS_SEL` unchanged; a write with no byte strobes is a no-op; the surviving selection still drives `o_spi_cs` |
| **T21** | One write in flight: with `BREADY` low, a second `CMD` write's AW/W is not accepted while the first B is pending; both B responses arrive once `BREADY` rises and `CMD` holds the second value |

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_spi
make verilator_all    # Verilator
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 48 PASS, 0 FAIL ===` followed by
`[TEST] PASSED`. The TB instantiates the DUT with `NUM_CS = 4` so the
multi-CS test (T14) can verify the active-low pattern across four lines.
`CPOL` / `CPHA` are parameters, so this TB (default `CPOL=0`, `CPHA=0`)
exercises mode 0 only; the MISO model launches each bit on the trailing edge.
All four SPI modes are covered with strict-timing slaves in the
`spi_master` testbench.

---

## 8. Register-Map Generation (PeakRDL)

The register map is defined once in [`rdl/axim_spi.rdl`](rdl/axim_spi.rdl)
and projected into other formats via the Makefile (requires
`pip install peakrdl peakrdl-regblock peakrdl-c peakrdl-html peakrdl-ipxact`):

| Target              | Output                                  | Purpose |
|---------------------|-----------------------------------------|---------|
| `make rdl-regblock` | `rdl/gen/…` regblock SV (`--cpuif axi4-lite`) | Optional generated decode logic |
| `make rdl-header`   | `rdl/gen/axim_spi_regs.h`               | C header for embedded software |
| `make rdl-html`     | `rdl/gen/docs/`                         | Browsable HTML register reference |
| `make rdl-ipxact`   | `ipxact/memoryMap.xml`                  | IP-XACT memory-map for integration |
| `make rdl-all`      | all of the above                        | One-shot generation |
| `make rdl-clean`    | —                                       | Remove all generated artifacts |

The current `axim_spi.sv` implements the decode by hand; the regblock target
is provided as a future-proofing option.

---

## 9. Synthesis Results (Yosys)

Quick gate-level sanity check using the open-source [Yosys](https://github.com/YosysHQ/yosys)
flow. These are **not vendor place-and-route results** — they are
technology-independent cell counts intended to catch unintended latches /
inferred memories and to serve as a regression baseline. Not a sign-off
resource estimate. FPGA place-and-route results are in
[§9.3](#93-fpga-place-and-route).

### 9.1 Flow

This section records the legacy mapped sky130hd synthesis baseline for this
unit.

`../../peripheral/spi/hdl/spi_master.sv` and `hdl/axim_spi.sv` are converted to plain
Verilog with [`sv2v`](https://github.com/zachjs/sv2v), then driven through
Yosys with the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → axim_spi_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters at the time: `AXI_CLK_IN_MHZ=300`, `SPI_CLK_IN_MHZ=10`, `SC=8`,
`SA=8`, `SD=32`, `A=32`, `D=32`. The sky130 numbers in §9.1 and §9.2 predate the
2026-11-01 restructure of `spi_master` and the 200 MHz default (§9.3) and were not
rerun.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Numbers come from the final `=== axim_spi ===` stat
block of the generated `axim_spi_orfs_synth.log`. Refresh with
`make librelane_synth` after any HDL change.

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 873 |
| Chip area (µm²)                                         | 10,283.61 |
| Sequential area (µm² / %)                               | 6,187.18 (60.17%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 242 |
| `sky130_fd_sc_hd__dfstp_2` (posedge, async set-low)     | 5 |
| **Total FFs**                                           | **247** |

Sequential area is ~60% of the chip — the shift register, transfer counter,
and CSR state. The 5 `dfstp_2` (reset-to-1) flops are the AXI handshake
outputs called out in the mapped netlist.

### 9.3 FPGA Place and Route

Run with `make xilinx_impl` (Vivado) and `make ice40_impl` (Lattice iCE40):
the shared `iadtm_ip/inc/tools.mk` targets synthesize, place and route the
unit with the single-clock constraints in `syn/axim_spi.xdc` and
`syn/axim_spi.pcf`, and write the timing and utilization reports with a
one-file summary to `.xilinx_impl/` and `.ice40_impl/`. `ice40_impl` converts
the sources with sv2v, then runs Yosys `synth_ice40`, nextpnr-ice40
(timing-driven, with its own timing analysis) and icetime (an independent
analysis of the routed `.asc`, register to register); `make xilinx_synth`
runs Vivado synthesis only. Default parameters (`AXI_CLK_IN_MHZ = 200`,
`SPI_CLK_IN_MHZ = 10`, `NUM_CS = 1`); I/O are placed by the tools and not
timed, so the results cover the register-to-register paths. The top has 154
ports, more than the 106 user I/O of the flow's default `xc7a35tcpg236-1`, so
the Makefile places the same die in its 324-ball package; the iCE40 target is
the HX8K in the CT256 package (206 user I/O).

| | Vivado 2024.2 | Yosys 0.30, nextpnr-ice40 0.1, icetime (IceStorm 2022-01-02) |
|-|---------------|--------------------------------------------------------------|
| Device | Artix-7 `xc7a35tcsg324-1` | iCE40 `hx8k`, `ct256` package |
| Constraint | 200 MHz (the default `AXI_CLK_IN_MHZ`) | 80 MHz |
| Result | Met | Met |
| Clock (`i_clk`) | WNS +0.161 ns (Fmax 206.7 MHz), WHS +0.133 ns | nextpnr Fmax 113.6 MHz; icetime 8.66 ns (115.4 MHz) |
| Resources | 224 LUTs, 233 registers | 526 of 7,680 logic cells (389 LUT4, 40 carry, 233 flip-flops), 4 of 8 global buffers |

The default was 300 MHz until 2026-11-01 (`HW-024`), which the Artix-7 missed
with WNS −1.756 ns (Fmax 196.5 MHz): the worst path ran inside `spi_master`, from
the half-period counter `r_clk_cnt` through the edge-point compare and the
next-state logic to the load of the output shift register `r_out_sr` (five LUT
levels, 78 % routing). Three changes, each checked cycle for cycle against the
previous RTL by running both side by side under random stimulus and comparing
every output every cycle, shortened it:

- `spi_master` keeps `r_clk_cnt == CD-1` and each phase's last-bit compare
  (command, address, data, in single and quad form) as flags registered a cycle
  ahead, set with their counters, instead of comparing the counters each cycle.
- Its shift register and counters load and shift on phase entries decoded from
  `r_state` and those flags, not from the next state `c_state`.
- `axim_spi` decodes the write address, and the `CS_SEL` range check
  ([§5.8](#58-cs_sel-0x18)), when AW and W are accepted, so a write commits on
  flops instead of comparing the full address and data.

Constrained at 300 MHz, the unit then reaches about 240 MHz (WNS −0.80 to
−0.88 ns over four runs). The worst path starts at the `CMD` register and runs
through `spi_master`'s decode of its live transaction inputs (write command,
dummy count, phase enables) into the enable of the 32-bit `r_out_sr`. Removing
that decode would mean latching those inputs at the start of each transaction,
which changes what a mid-transaction register write does, so the default became
200 MHz instead. Integrations set `AXI_CLK_IN_MHZ` to their own clock, which only
changes the divider's terminal count.

On the HX8K the worst path now also runs inside `spi_master`, from `r_state`
through the phase-done decode into the address counter and shift register (six
logic levels). The `CS_SEL` check, which Yosys builds as a 32-bit carry chain and
which was the worst path before, now sits on the write data as it is accepted,
where the I/O are not timed. The PCF still asks for 80 MHz.

---

## 10. Known Issues / TODO

No known functional issues. The unit meets timing at the default
`AXI_CLK_IN_MHZ = 200` on an Artix-7 `-1` part and reaches about 240 MHz there
([§9.3](#93-fpga-place-and-route)).

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit hash
after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| 2026-11-01 | `56ba1931` | **Artix-7 timing (HW-024).** `spi_master` registers the SCLK edge-point compare and each phase's last-bit compares a cycle ahead and decodes its shift-register and counter loads from `r_state` rather than the next state; `axim_spi` decodes the write address and the `CS_SEL` range check when AW and W are accepted. Both are cycle-for-cycle identical to the previous RTL (side-by-side random-stimulus comparison of every output). Fmax on the `xc7a35tcsg324-1` rises from 196.5 MHz to about 240 MHz, short of 300 MHz, so the default `AXI_CLK_IN_MHZ` (and `syn/axim_spi.xdc`, and the bench) is now 200 MHz, met with WNS +0.161 ns. The HX8K reaches 113.6 MHz (was 87.7 MHz). 224 LUTs and 233 registers on the Artix-7 (were 250 and 252). Benches: `axim_spi` 48 PASS, `apb_spi` 48 PASS, `spi_master` 629 PASS. | • HW-024: misses timing at the default 300 MHz on Artix-7 |
| 2026-10-31 | `c8f87cf6` | **FPGA place and route (HW-011).** New `syn/axim_spi.xdc` (300 MHz, the default `AXI_CLK_IN_MHZ`) and `syn/axim_spi.pcf` (80 MHz) wire the unit into the shared `make xilinx_impl` and the new `make ice40_impl` (sv2v, Yosys `synth_ice40`, nextpnr-ice40, icetime) targets; Vivado places on the `xc7a35tcsg324-1` for the 154 ports, nextpnr on the iCE40 HX8K-CT256. The HX8K meets 80 MHz (Fmax 87.7 MHz, 504 logic cells). The Artix-7 misses 300 MHz (Fmax 196.5 MHz, path `r_clk_cnt` → `r_out_sr` in `spi_master`) and meets 200 MHz by 0.005 ns; `HW-024` opened (§9.3). §9.1 names `spi_master.sv` at its `peripheral/spi` path. | • HW-011: no iCE40 or Xilinx place-and-route/timing targets |
| 2026-10-09 | `de8327a5` | **Separate SPI shift and sample edges.** `spi_master` now shifts MOSI on the trailing edge and samples MISO on the leading edge for `CPHA=0`; for `CPHA=1` it launches MOSI on the leading edge, samples MISO on the trailing edge, and holds CS/MOSI a half period after the last bit. This also fixes `CPHA=1`, which previously lost the first MOSI bit. The MISO helper in `axim_spi_tb` launches on the trailing edge; the new four-mode strict-timing check is in the `spi_master` bench. | • BUG-003: shift and sample on the same edge (no strict mode-0 interoperability) |
| 2026-10-09 | `6dc44736` | **`CS_SEL` range check.** A `CS_SEL` write whose value is `>= NUM_CS` (compared over the full write word, so values that would alias through `[CSW-1:0]` are caught) now leaves the register unchanged and returns `bresp = SLVERR`. Added test T20 (48 checks total); README §3 / §5.1 / §5.8 / §7 / §10 and the RDL description updated. | • BUG-004: out-of-range `CS_SEL` silently folded onto another chip-select line |
| _pending_  | _TBD_     | **Feature work: items 1-4 of the TODO list.** Added `CPOL` / `CPHA` parameters (XOR on output SCLK; shift edge selected by `CPHA`). Added `NUM_CS` parameter; vectorised `o_spi_cs[NUM_CS-1:0]` with `CS_SEL` register selecting which line asserts. Added `PHASE_EN` register (independent `adr_en` / `dat_en` enables) and FSM transitions for ADR-skip and DATA-skip, supporting CMD-only / CMD+ADR / CMD+DATA / full transactions. Added `o_irq` output plus `IRQ` register (sticky `pending` W1C set on busy → idle, separate `enable` mask). Extended testbench to 19 directed tests / 36 checks (`NUM_CS=4`); renamed internal SCLK to `r_sclk_int`. RDL / README §3 / §4 / §5 / §6.3 / §7 / §10 updated. | • Item 1: CPOL/CPHA <br>• Item 2: Variable-length (phase-skip) <br>• Item 3: Multi-slave chip-select <br>• Item 4: Interrupt output |
| _pending_  | _TBD_     | **Bring unit up to axim_gpio parity.** Added AXI4-Lite slave wrapper `axim_spi` around the existing `spi_master` FSM, with a six-register file (CMD/ADR/WDATA/RDATA/CTRL/STATUS) and `AXI_RESP_SLVERR` on unmapped offsets. Added `rdl/axim_spi.rdl` as the register-map source of truth and the `make rdl-*` PeakRDL projection targets. Added `syn/synth.ys` and the `make yosys-synth` flow. Renamed TB and filelist (`*_master_tb.sv` → `*_tb.sv`, `*_master_filelist.mk` → `*_filelist.mk`) to match the unit directory name; rewrote the testbench as a 12-step directed self-checking AXI4-Lite TB with MOSI snoop + MISO injection. Rewrote README to follow the axim_gpio template (port-map / register-map / WaveDrom timing / synth results). | • Unit had no AXI4-Lite slave port — could not be integrated as a peripheral on the AXI bus <br>• No register map, no PeakRDL source-of-truth, no IP-XACT projection <br>• File names did not match the unit directory (broke filelist / find / grep assumptions per the unit-naming convention) <br>• TB tested the controller interface only — no AXI-slave coverage <br>• README claimed "Write/read operations are not fully implemented" — out of date |
| _pending_  | _TBD_     | **`inside`-operator portability** in `spi_master.sv`: replaced `r_state inside { … }` with an explicit OR comparison so the unit elaborates under Icarus Verilog 11.x; also split the `c_state = (i_spi_cmd == WRITE_CMD) ? S_OUT_DATA : S_IN_DATA` ternary into an if/else to avoid iverilog's "assignment requires an explicit cast" error on enum-typed ternary results. | • iverilog failed to elaborate `spi_master.sv` (`sorry: "inside" expressions not supported yet`) <br>• iverilog rejected the ternary-into-enum assignment without an explicit cast |
| 2026-05-01 | `524207f` | Last revision of standalone `spi_master` (no AXI wrapper). FSM fixes for address-phase counter compare, read-data shift-register loading, and final-MISO-bit capture. Added a directed `axim_spi_master_tb.sv` that snoops MOSI and injects MISO. | _n/a_ |
| 2025-07-24 | _initial_ | Initial `spi_master.sv` SPI master implementation (no testbench, controller-interface only). | _n/a_ |

---

## Appendix: Recommended VS Code Extensions for This README

The WaveDrom JSON blocks in [§6 Protocol Behavior](#6-protocol-behavior)
only render when the markdown preview understands the `wavedrom` fenced
code language. Install one of:

| Extension | Marketplace ID | Notes |
|-----------|----------------|-------|
| **Markdown Preview Enhanced** (recommended) | `shd101wyy.markdown-preview-enhanced` | Renders `wavedrom`, `mermaid`, `plantuml`, `graphviz`, KaTeX, and more in a dedicated preview pane. Covers any future diagrams added to IADTM docs. |
| Markdown WaveDrom Preview | `nuko-yokohama.markdown-wavedrom` | Patches the built-in VS Code markdown preview to recognize `wavedrom` fences. Lighter weight; no other diagram tooling. |

Install from the Extensions sidebar (Ctrl+Shift+X). Without one of these the
WaveDrom blocks appear as raw JSON in the preview. As a no-install fallback,
paste the contents of any `wavedrom` fenced block into
<https://wavedrom.com/editor.html> to render it online.
