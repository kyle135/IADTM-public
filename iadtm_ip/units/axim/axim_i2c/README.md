# axim_i2c

**Unit path:** `iadtm_ip/units/axim/axim_i2c`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

AXI4-Lite slave I2C master controller. Wraps a reusable multi-byte I2C
core (split into `iadtm_ip/units/peripheral/i2c`) with optional repeated-START, behind a
register file with push/pop FIFOs: software programs a 7-bit device
address and a (TX_LEN, RX_LEN) byte count, pushes the write bytes into
the TX FIFO, kicks the transaction, then either polls STATUS.busy or
services an `o_irq`, and finally pops the read bytes from the RX FIFO.
Both SCL and SDA are open-drain at the boundary; the master honours
slave clock-stretching, detects stuck-low SDA at STOP (bus error), and
provides a bus-recovery sequence (9 SCL pulses + STOP).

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
   - 4.7 [I2C Bus](#47-i2c-bus)
   - 4.8 [AXI-Stream Sideband](#48-axi-stream-sideband)
   - 4.9 [Interrupt](#49-interrupt)
5. [Register Map](#5-register-map)
   - 5.1 [Address Decode](#51-address-decode)
   - 5.2 [DEV_ADDR (0x00)](#52-dev_addr-0x00)
   - 5.3 [WDATA (0x04)](#53-wdata-0x04)
   - 5.4 [RDATA (0x08)](#54-rdata-0x08)
   - 5.5 [CTRL (0x0C)](#55-ctrl-0x0c)
   - 5.6 [STATUS (0x10)](#56-status-0x10)
   - 5.7 [IRQ (0x14)](#57-irq-0x14)
   - 5.8 [LEN (0x18)](#58-len-0x18)
   - 5.9 [ADDR_CFG (0x1C)](#59-addr_cfg-0x1c)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [AXI Write Protocol](#61-axi-write-protocol)
   - 6.2 [AXI Read Protocol](#62-axi-read-protocol)
   - 6.3 [I2C Transaction Sequence](#63-i2c-transaction-sequence)
   - 6.4 [Reset](#64-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Register-Map Generation (PeakRDL)](#8-register-map-generation-peakrdl)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)

---

## 1. Overview

`axim_i2c` exposes a register-mapped front end to a multi-byte I2C
master core. Each launched transaction performs up to two phases on the
wire:

```
(W phase, if TX_LEN > 0):
    START -> ADDR+W -> ACK -> {DATA -> ACK} x TX_LEN

(Repeated-START, if both TX_LEN > 0 and RX_LEN > 0):
    REPSTART ->

(R phase, if RX_LEN > 0):
    [START or REPSTART] -> ADDR+R -> ACK -> {DATA -> M-ACK} x (RX_LEN-1) -> DATA -> M-NACK

STOP
```

This covers the common I2C patterns:

- **Pure write** (`TX_LEN>0, RX_LEN=0`): `START | ADDR+W | data*N | STOP`.
- **Pure read** (`TX_LEN=0, RX_LEN>0`): `START | ADDR+R | data*M | STOP`.
- **Register read** (`TX_LEN=1, RX_LEN>0`): write the register address,
  repeated-START, read `M` bytes.

Software sequence for a register-read of 2 bytes from offset `0x42` of a
slave at address `0x50`:

```
write CTRL     = 0x2            // clear FIFOs
write DEV_ADDR = 0x50
write LEN      = (TX_LEN=1, RX_LEN=2) = 0x0201
write WDATA    = 0x42           // pushes the register-address byte
write CTRL     = 0x1            // start
poll  STATUS until bit 0 = 0    // wait for idle
read  RDATA                     // first byte
read  RDATA                     // second byte
```

The embedded `i2c_master` FSM handles all wire-level sequencing
including the repeated-START transition and per-byte ACK / MNACK logic.
Both SCL and SDA are open-drain at the boundary: the wrapper drives low
via `oen=0` and releases via `oen=1`; external pull-ups return the line
high. Slave clock-stretching is honoured (the master's SCL divider
pauses while `i_scl_in` stays low after the master releases SCL); a
stuck-low SDA at STOP fires the bus-error flag after `STRETCH_TO`
AXI cycles, and `CTRL.recover` triggers a standard 9-pulse SCL + STOP
recovery sequence.

A slave NACK ends the transaction: the master sends a STOP after a NACKed
address byte (`STATUS.addr_ack = 1`) or a NACKed written byte
(`STATUS.data_ack = 1`), and a transaction to an absent device clocks one
address byte, not `TX_LEN` or `RX_LEN` bytes. See
[§6.3](#63-i2c-transaction-sequence).
---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_i2c.sv`         | `axim_i2c`        | **Complete** - AXI4-Lite slave register-file wrapper |
| `../../peripheral/i2c/hdl/i2c_master.sv` | `i2c_master` | **Complete** - Multi-byte I2C master FSM with 7-bit / 10-bit addressing, repeated-START, clock stretching, arbitration-lost detection, and bus recovery |
| `../../peripheral/i2c/hdl/i2c_slave.sv`  | `i2c_slave`  | **Complete** - 7-bit slave with both data directions (write via `o_rx_valid` / `o_rx_data`, read via `o_tx_pop` / `i_tx_data` MSB-first / M-ACK / M-NACK), optional general-call (`0x00`) detector gated on input `i_gen_call_en`, and host-driven clock-stretching (`o_scl_oen` pulled low while `i_stall = 1` at the inter-byte / post-ADDR-ACK checkpoints). The wrapper exposes it via the `SLV_*` registers at `0x20..0x30` — see [§5.1](#51-address-decode). |

---

## 3. Parameters

| Parameter      | Default        | Description |
|----------------|----------------|-------------|
| `A`            | `32`           | AXI address width in bits |
| `D`            | `32`           | AXI data    width in bits |
| `SCL_DIV`      | `4`            | Default AXI clocks per SCL half-period. Used as the fallback for both halves when `SCL_DIV_LOW` / `SCL_DIV_HIGH` are left at their defaults (SCL period = `SCL_DIV_LOW + SCL_DIV_HIGH` AXI cycles). |
| `SCL_DIV_LOW`  | `SCL_DIV`      | AXI clocks while SCL is driven low (tLOW). Set greater than `SCL_DIV_HIGH` for Fast-mode (400 kHz) and Fast-mode-plus (1 MHz) timing, where the spec mandates `tLOW > tHIGH`. |
| `SCL_DIV_HIGH` | `SCL_DIV`      | AXI clocks while SCL is released high (tHIGH). |
| `STRETCH_TO`   | `1024`         | Bus-error timeout in AXI clocks. The master raises `STATUS.bus_err` if SDA stays stuck low for this many cycles after attempting to release it during the STOP-rising-edge step. |
| `FIFO_DEPTH`   | `16`           | TX / RX FIFO depth in bytes. Must be a power of 2. Caps the maximum per-transaction byte count software can push or pop before the master / software has to wait. |

Constraints:

- `SCL_DIV_LOW >= 2` and `SCL_DIV_HIGH >= 2` (otherwise the half-period
  counter is degenerate).
- Leaving `SCL_DIV_LOW` / `SCL_DIV_HIGH` at their defaults gives the legacy
  symmetric behaviour where both halves are `SCL_DIV` AXI cycles wide.
- Typical asymmetric settings at a 100 MHz AXI clock:
  - **Standard mode (100 kHz):** `SCL_DIV_LOW = SCL_DIV_HIGH = 500` (any
    ratio is in spec — symmetric is fine).
  - **Fast mode (400 kHz):** `SCL_DIV_LOW = 144`, `SCL_DIV_HIGH = 106`
    (tLOW = 1.30 µs, tHIGH = 0.60 µs; clamps to ~390 kHz nominal).
  - **Fast-mode-plus (1 MHz):** `SCL_DIV_LOW = 56`, `SCL_DIV_HIGH = 44`
    (tLOW = 0.50 µs, tHIGH = 0.26 µs; clamps to ~1.0 MHz nominal).
- The `i2c_master` parameters `SCL_DIV` / `SCL_DIV_LOW` /
  `SCL_DIV_HIGH` / `STRETCH_TO` are forwarded from the wrapper.
- `TX_LEN` / `RX_LEN` may exceed `FIFO_DEPTH`, but the master will then
  block waiting for software to push more TX bytes (or for software to
  pop RX bytes), which it does not do today — keep transactions to
  `FIFO_DEPTH` bytes for now.

---

## 4. Port Map

All ports follow the IADTM coding standard direction prefix convention
(`i_` = input, `o_` = output, `io_` = bidirectional). See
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
| `i_s_axi_awaddr`  | in  | `[A-1:0]` | Write address (full width decoded - see [§5.1](#51-address-decode)) |

### 4.3 AXI4-Lite Write Data Channel

| Port             | Dir | Width       | Description |
|------------------|-----|-------------|-------------|
| `i_s_axi_wvalid` | in  | 1           | Write data valid |
| `o_s_axi_wready` | out | 1           | Write data ready |
| `i_s_axi_wdata`  | in  | `[D-1:0]`   | Write data |
| `i_s_axi_wstrb`  | in  | `[D/8-1:0]` | Per-byte write strobes (only `wstrb[0]` is honoured) |

### 4.4 AXI4-Lite Write Response Channel

| Port             | Dir | Width | Description |
|------------------|-----|-------|-------------|
| `o_s_axi_bvalid` | out | 1     | Write response valid |
| `i_s_axi_bready` | in  | 1     | Write response ready |
| `o_s_axi_bresp`  | out | 2     | Write response (`2'b00` = OKAY; `2'b10` = SLVERR for unmapped offsets) |

### 4.5 AXI4-Lite Read Address Channel

| Port              | Dir | Width     | Description |
|-------------------|-----|-----------|-------------|
| `i_s_axi_arvalid` | in  | 1         | Read address valid |
| `o_s_axi_arready` | out | 1         | Read address ready |
| `i_s_axi_araddr`  | in  | `[A-1:0]` | Read address |

### 4.6 AXI4-Lite Read Data Channel

| Port             | Dir | Width     | Description |
|------------------|-----|-----------|-------------|
| `o_s_axi_rvalid` | out | 1         | Read data valid |
| `i_s_axi_rready` | in  | 1         | Read data ready |
| `o_s_axi_rdata`  | out | `[D-1:0]` | Read data |
| `o_s_axi_rresp`  | out | 2         | Read response (`2'b00` = OKAY; `2'b10` = SLVERR for unmapped offsets) |

### 4.7 I2C Bus

| Port     | Dir   | Width | Description |
|----------|-------|-------|-------------|
| `io_scl` | inout | 1     | I2C serial clock (open-drain via the wrapper's tri-state driver; needs an external pull-up). Slave clock-stretching supported via the SCL divider. |
| `io_sda` | inout | 1     | I2C serial data  (open-drain via the wrapper's tri-state driver; needs an external pull-up). |

The wrapper drives `io_scl`/`io_sda` as `w_*_oen ? 1'bz : 1'b0` and reads
the bus values back into `i_scl_in` / `i_sda_in` for the embedded
master's stretch detection, ACK capture, and read-data capture.

### 4.8 AXI-Stream Sideband

Optional DMA-friendly byte interfaces parallel to the AXI-Lite WDATA /
RDATA register paths. AXI-Lite WDATA writes and RDATA reads take
priority in the same AXI cycle — the stream sees `TREADY=0` /
`TVALID=0` on those cycles and retries next cycle.

| Port                  | Dir | Width | Description |
|-----------------------|-----|-------|-------------|
| `i_s_axis_tx_tvalid`  | in  | 1     | TX-side AXI-Stream slave: byte presented on `i_s_axis_tx_tdata` is valid. |
| `o_s_axis_tx_tready`  | out | 1     | Asserted while the TX FIFO has room and no AXI-Lite WDATA write is also committing this cycle. |
| `i_s_axis_tx_tdata`   | in  | 8     | Byte to push into the TX FIFO. |
| `o_m_axis_rx_tvalid`  | out | 1     | RX-side AXI-Stream master: head-of-FIFO byte is valid. Asserted while the RX FIFO has data and no AXI-Lite RDATA read is also popping this cycle. |
| `i_m_axis_rx_tready`  | in  | 1     | Downstream consumer is ready to accept the byte; on `TVALID && TREADY` the byte is popped. |
| `o_m_axis_rx_tdata`   | out | 8     | Head of RX FIFO. |

Tie `i_s_axis_tx_tvalid = 0` and `i_m_axis_rx_tready = 0` if the stream
sideband is unused — the AXI-Lite WDATA / RDATA registers continue to
work unchanged.

### 4.9 Interrupt

| Port    | Dir | Width | Description |
|---------|-----|-------|-------------|
| `o_irq` | out | 1     | Level-sensitive interrupt request. Asserted while `IRQ.pending = 1` *and* `IRQ.enable = 1`. See [§5.7](#57-irq-0x14). |

---

## 5. Register Map

**Source of truth:** [`rdl/axim_i2c.rdl`](rdl/axim_i2c.rdl) (SystemRDL 2.0).
This README mirrors the RDL - regenerate the IP-XACT / C-header / HTML
artifacts via the `rdl-*` Makefile targets (see
[§8](#8-register-map-generation-peakrdl)).

### 5.1 Address Decode

The decoder compares the full `A`-bit AXI address against the thirteen
mapped offsets. Unmapped addresses do **not** alias — they return
`2'b10` (SLVERR) on both read and write channels. Master-side registers
live at `0x00..0x1C`; slave-side registers live at `0x20..0x30`.

| Offset | Name          | Access  | Reset         | Description |
|--------|---------------|---------|---------------|-------------|
| `0x00` | `DEV_ADDR`    | R/W     | `0x0000_0000` | Master target — 7-bit (bits `[6:0]`) or 10-bit (bits `[9:0]`) I2C device address. In 7-bit mode (`ADDR_CFG.addr10 = 0`), writes with bit 7 set return SLVERR. |
| `0x04` | `WDATA`       | R/W     | `0x0000_0000` | Push to master TX FIFO (write); last-pushed byte (read). Can also be pushed from the AXI-Stream `s_axis_tx` sideband. |
| `0x08` | `RDATA`       | RO      | `0x0000_0000` | Pop from master RX FIFO. Returns 0 if empty. Writes dropped (OKAY). Can also be drained via the AXI-Stream `m_axis_rx` sideband. |
| `0x0C` | `CTRL`        | W1P     | `0x0000_0000` | bit 0 = start; bit 1 = clear_fifos; bit 2 = recover (all self-clearing). |
| `0x10` | `STATUS`      | RO      | `0x0000_0000` | Master busy / addr_ack / data_ack / bus_err / arb_lost + FIFO counts. |
| `0x14` | `IRQ`         | mixed   | `0x0000_0000` | bit 0 = pending (W1C); bit 1 = enable (R/W). |
| `0x18` | `LEN`         | R/W     | `0x0000_0000` | TX_LEN[7:0], RX_LEN[15:8]. |
| `0x1C` | `ADDR_CFG`    | R/W     | `0x0000_0000` | bit 0 = addr10 (0 = 7-bit addressing, 1 = 10-bit addressing). |
| `0x20` | `SLV_CFG`     | R/W     | `0x0000_007F` | Slave config: bits `[6:0]` = slave's own 7-bit address (defaults to the reserved `0x7F`, so the internal slave is silent until programmed); bit `[8]` = `gen_call_en`. |
| `0x24` | `SLV_TX`      | R/W     | `0x0000_0000` | Byte the slave drives on master-issued reads. Single-register (no FIFO) — software must update before each master read byte. |
| `0x28` | `SLV_RX`      | RO      | `0x0000_0000` | Last byte received from a remote master. Reading clears `SLV_STATUS.rx_pending` and releases the slave's auto-stretch. Writes dropped (OKAY). |
| `0x2C` | `SLV_STATUS`  | RO      | `0x0000_0000` | bit 0 = `addr_match` (live, sticky for current transaction); bit 1 = `gen_call` (live, sticky); bit 2 = `rx_pending` (set on each slave receive, cleared by `SLV_RX` read). |
| `0x30` | `SLV_CTRL`    | R/W     | `0x0000_0000` | bit 0 = `stall` — drives `i_stall` on the slave, stretches SCL at the next ACK checkpoint. |
| other  | —             | —       | —             | Reads return 0 with `rresp = SLVERR`; writes dropped with `bresp = SLVERR`. |

### 5.2 DEV_ADDR (0x00)

I2C device address — 7-bit (bits `[6:0]`) or 10-bit (bits `[9:0]`),
controlled by [`ADDR_CFG.addr10`](#59-addr_cfg-0x1c). The R/W bit is
supplied internally based on TX_LEN / RX_LEN.

- **7-bit mode** (`addr10 = 0`): the master sends `{dev_addr[6:0], R/W}`
  as a single address byte. Writes with bit 7 set return SLVERR.
- **10-bit mode** (`addr10 = 1`): the master sends a two-byte sequence
  `{11110_A9_A8_W} | {A7..A0}` for writes, and prepends a
  repeated-START + `{11110_A9_A8_R}` byte before any read phase. All
  ten address bits in `[9:0]` are valid; no range check is enforced.

Byte-strobes `wstrb[0]` and `wstrb[1]` are honoured on write so that a
single 16-bit AXI write can program the full 10-bit address. The
SLVERR check on bit 7 only fires for `wstrb[0]` writes while
`ADDR_CFG.addr10 = 0`.

| Bits       | Name       | Access | Reset | Description |
|------------|------------|--------|-------|-------------|
| `[D-1:10]` | —          | RO     | `0`   | Reserved. Reads as zero. |
| `[9:7]`    | `dev_addr` | R/W    | `0`   | Upper three address bits — used only in 10-bit mode. |
| `[6:0]`    | `dev_addr` | R/W    | `0`   | Lower seven address bits. In 7-bit mode this is the entire address. |

### 5.3 WDATA (0x04)

Writing pushes the byte to the TX FIFO. Pushes when the FIFO is full
are silently dropped (software should check `STATUS.tx_count` before
pushing more than `FIFO_DEPTH` bytes). Reads return the most recently
pushed byte for debug.

| Bits      | Name    | Access | Reset | Description |
|-----------|---------|--------|-------|-------------|
| `[D-1:8]` | —       | RO     | `0`   | Reserved. Reads as zero. |
| `[7:0]`   | `wdata` | R/W    | `0`   | TX FIFO push byte (write) / last-pushed byte (read). |

### 5.4 RDATA (0x08)

Reading pops the next byte from the RX FIFO. Returns 0 if the FIFO is
empty (software should check `STATUS.rx_count` before reading). Writes
return OKAY and are silently dropped.

| Bits      | Name    | Access | Reset | Description |
|-----------|---------|--------|-------|-------------|
| `[D-1:8]` | —       | RO     | `0`   | Reserved. Reads as zero. |
| `[7:0]`   | `rdata` | RO     | `0`   | RX FIFO pop byte. |

### 5.5 CTRL (0x0C)

Three independent W1P (write-1-pulse) command bits. All read as zero;
each fires once per write with the bit set. Only byte-strobe 0 is
honoured.

| Bits      | Name          | Access | Reset | Description |
|-----------|---------------|--------|-------|-------------|
| `[D-1:3]` | —             | RO     | `0`   | Reserved. |
| `[2:2]`   | `recover`     | W1P    | `0`   | Trigger bus-recovery (9 SCL pulses + STOP). Clears `STATUS.bus_err`. |
| `[1:1]`   | `clear_fifos` | W1P    | `0`   | Clear both TX and RX FIFOs (reset pointers). |
| `[0:0]`   | `start`       | W1P    | `0`   | Launch a transaction using the currently programmed `DEV_ADDR` / `LEN` / TX FIFO. |

### 5.6 STATUS (0x10)

Read-only transaction status plus FIFO fill levels. Writes return OKAY
and are silently dropped.

| Bits        | Name       | Access | Reset | Description |
|-------------|------------|--------|-------|-------------|
| `[D-1:24]`  | —          | RO     | `0`   | Reserved. |
| `[23:16]`   | `rx_count` | RO     | `0`   | Bytes available in the RX FIFO. |
| `[15:8]`    | `tx_count` | RO     | `0`   | Bytes pending in the TX FIFO. |
| `[7:5]`     | —          | RO     | `0`   | Reserved. |
| `[4:4]`     | `arb_lost` | RO     | `0`   | Sticky multi-master arbitration-lost flag. Set when the master detects that another bus participant is driving SDA low while we are trying to drive high during ADDR / TX bits. Cleared on the next `CTRL.start`. |
| `[3:3]`     | `bus_err`  | RO     | `0`   | Sticky bus-error flag. Set on stuck-low SDA at STOP. Cleared by `CTRL.recover` or reset. |
| `[2:2]`     | `data_ack` | RO     | `0`   | Data-phase ACK of the *last* TX byte (writes) or `1` = MNACK (reads). A NACK of a written byte stops the transaction, so `1` after a write means the slave refused that byte. Cleared on the next `CTRL.start`. |
| `[1:1]`     | `addr_ack` | RO     | `0`   | Address-phase ACK. `0` = slave ACK, `1` = NACK; a NACK stops the transaction. Cleared on the next `CTRL.start`. |
| `[0:0]`     | `busy`     | RO     | `0`   | `1` = master busy; `0` = idle / ready. |

### 5.7 IRQ (0x14)

Sticky busy → idle interrupt. The `pending` bit latches on every
busy → idle transition (whether the transaction succeeded or aborted on
bus_err) and is cleared by software writing `1` (write-1-to-clear). The
`enable` bit masks the external `o_irq` line — `pending` still latches
when disabled, so software can switch to interrupt-driven operation
later without missing the edge.

| Bits      | Name      | Access  | Reset | Description |
|-----------|-----------|---------|-------|-------------|
| `[D-1:2]` | —         | RO      | `0`   | Reserved. |
| `[1:1]`   | `enable`  | R/W     | `0`   | `1` = unmask `o_irq`; `0` = mask. |
| `[0:0]`   | `pending` | W1C/RO  | `0`   | Set by HW on busy → idle; write 1 to clear. |

`o_irq` is asserted while `pending & enable` is true. Writing
`pending = 1` in the same cycle that the master returns to idle is a
benign race; the hardware **set** wins so the edge is never lost.

### 5.8 LEN (0x18)

Transaction phase lengths in bytes. `TX_LEN` bytes (from the TX FIFO)
are transmitted in the W phase; `RX_LEN` bytes are received into the
RX FIFO. If both are non-zero the master generates a repeated-START
between phases; if only one is non-zero the other phase is skipped; if
both are zero a `CTRL.start` write is silently ignored.

| Bits      | Name     | Access | Reset | Description |
|-----------|----------|--------|-------|-------------|
| `[D-1:16]`| —        | RO     | `0`   | Reserved. |
| `[15:8]`  | `rx_len` | R/W    | `0`   | Number of bytes to receive. |
| `[7:0]`   | `tx_len` | R/W    | `0`   | Number of bytes to transmit. |

### 5.9 ADDR_CFG (0x1C)

Sticky addressing-mode bit. Resets to 0 (7-bit mode); software writes 1
to switch the wrapper and master FSM into 10-bit addressing for
subsequent transactions. The bit persists across transactions; software
typically programs it once during setup. Only byte-strobe 0 is honoured.

| Bits      | Name     | Access | Reset | Description |
|-----------|----------|--------|-------|-------------|
| `[D-1:1]` | —        | RO     | `0`   | Reserved. |
| `[0:0]`   | `addr10` | R/W    | `0`   | `0` = 7-bit addressing, `1` = 10-bit addressing. |

---

## 6. Protocol Behavior

Timing diagrams below are [WaveDrom](https://wavedrom.com/) JSON. Paste
the fenced block into <https://wavedrom.com/editor.html> for a rendered
waveform, or use a WaveDrom-aware Markdown preview.

### 6.1 AXI Write Protocol

The AW and W channels are accepted independently. `o_s_axi_awready` and
`o_s_axi_wready` are both asserted out of reset; each deasserts when
its handshake completes. The write commits in the cycle after both have
arrived: only `wstrb[0]` is honoured. Writes to mapped RO offsets
(`RDATA`, `STATUS`) are dropped with OKAY. Writes to any other offset
are dropped with `o_s_axi_bresp = 2'b10` (SLVERR). `o_s_axi_awready` and `o_s_axi_wready` rise again at the B handshake, so one
write is in flight at a time (until 2026-12-07 they rose at the commit, and a second
write that committed while the first B was pending lost a response; `BUG-076`).

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p........" },
    { "name": "i_s_axi_awvalid",  "wave": "01...0..." },
    { "name": "o_s_axi_awready",  "wave": "10....1.." },
    { "name": "i_s_axi_awaddr",   "wave": "x3...x...", "data": ["ADDR_DEV_ADDR"] },
    { "name": "i_s_axi_wvalid",   "wave": "0.1..0..." },
    { "name": "o_s_axi_wready",   "wave": "1.0...1.." },
    { "name": "i_s_axi_wdata",    "wave": "x.4..x...", "data": ["WDATA"] },
    { "name": "o_s_axi_bvalid",   "wave": "0....10.." },
    { "name": "i_s_axi_bready",   "wave": "1........" },
    { "name": "o_s_axi_bresp",    "wave": "x....6x..", "data": ["OKAY/SLVERR"] },
    { "name": "r_dev_addr",       "wave": "x....=...", "data": ["committed"] }
  ],
  "head": { "text": "AXI4-Lite write: AW + W → commit → B" },
  "config": { "hscale": 1 }
}
```

### 6.2 AXI Read Protocol

`o_s_axi_arready` is asserted out of reset. On a successful AR
handshake the slave latches the response in the **same cycle**:
`o_s_axi_rvalid` asserts, `o_s_axi_rdata` carries the addressed
register value (or `0` on an unmapped offset), and `o_s_axi_rresp` is
OKAY or SLVERR. `o_s_axi_rvalid` clears and `o_s_axi_arready` reasserts
the cycle after the master accepts the read data.

### 6.3 I2C Transaction Sequence

Once software writes `CTRL[0] = 1`, the wrapper latches the request and
holds the master's `i_i2c_start` high for exactly one cycle on the next
edge where the master is in `S_IDLE`. The master then:

1. **W phase** (if `TX_LEN > 0`): START, send `{DEV_ADDR, W}`, sample
   AACK, then loop `TX_LEN` times sending one byte (popped from the TX
   FIFO) and sampling each DACK into `STATUS.data_ack` (the flag holds
   the last byte's ACK).
2. **Repeated-START transition** (if both `TX_LEN > 0` and `RX_LEN > 0`):
   release SDA → SCL high → SDA falls (START on a held-high SCL).
3. **R phase** (if `RX_LEN > 0`): send `{DEV_ADDR, R}`, sample AACK, then
   loop `RX_LEN` times. The master captures each MISO byte into the RX
   FIFO and drives ACK low between bytes; on the *last* byte it MNACKs
   (releases SDA = high) so the slave releases the bus.
4. **STOP**: SCL high while SDA low, then SDA rises with SCL still high.

**NACK.** A slave NACK on an address byte (`{DEV_ADDR, W}`, the 10-bit
prefix or A7..A0, or `{DEV_ADDR, R}` after a repeated-START) or on a
written data byte ends the transaction with a STOP, as UM10204 §3.1.6
describes. A write stops with the NACKed byte already popped, so the
unsent bytes stay in the TX FIFO (`STATUS.tx_count` counts them); clear
them with `CTRL.clear_fifos` before the next transaction, or the next write
sends them. A write-then-read that is NACKed in its W phase sends no
repeated-START and reads nothing, and a read from an absent device pushes
nothing into the RX FIFO. `STATUS.addr_ack` / `STATUS.data_ack` keep the
NACK until the next `CTRL.start`, and `busy` falls and the IRQ pends as
for any completed transaction.
`o_scl` idles high (`CPOL = 1` for I2C). Both SCL and SDA are open-drain
at the boundary; the master pulls each low via `oen = 0` and releases
via `oen = 1`. **Clock stretching** is honoured by the SCL divider: if
the slave holds SCL low after the master has released it, the divider
pauses (`w_scl_match` gating) and the FSM sits in the current state
until the slave lets the line rise.

The `STATUS.bus_err` flag is set if SDA stays low for `STRETCH_TO` AXI
cycles after the master has attempted to release it at the STOP-rising
step — the canonical "stuck slave" condition. `CTRL.recover` triggers a
9-pulse SCL + STOP sequence (with SDA released throughout) which is the
standard way to free a slave that may have been mid-transaction when
the master / SoC reset; it also clears `STATUS.bus_err`.

### 6.4 Reset

`i_rst_n` is **active-low asynchronous**. All register state, AXI
handshake outputs, the start-request and recover-request latches, the
TX/RX FIFO pointers, and the master's FSM / SCL divider / stretch
counter reset. `o_scl_oen` and `o_sda_oen` reset to 1 (both lines
released; bus high via the pull-ups). `STATUS` resets to all zeros.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/axim_i2c_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

The testbench drives the AXI-Lite slave port for register access, runs
a per-bit I2C bus monitor (records every byte on the wire, tracks
START / repeated-START / STOP events), can hold SCL or SDA low via
side-driver flags (`slave_drive_scl` / `slave_drive_sda`) for the
stretching / bus-error tests, and includes a **fake slave** task
(`slave_response`) that
independently controls SDA: it can ACK or NACK each phase and drive a
caller-specified byte onto SDA during a read.

### 7.2 Test Cases

| Test | Description |
|------|-------------|
| **T1**  | Reset — `STATUS = 0`, `SCL = 1`, `SDA = 1` (pull-ups released) |
| **T2**  | `DEV_ADDR` write / read-back round-trip |
| **T3**  | `DEV_ADDR` out-of-range write (bit 7 set) — `bresp = SLVERR`; value unchanged |
| **T4**  | `LEN` write / read-back round-trip |
| **T5**  | `WDATA` push: write three bytes; verify `STATUS.tx_count = 3` and `WDATA` reads back the last-pushed byte |
| **T6**  | `CTRL.clear_fifos` clears `tx_count` to 0 |
| **T7**  | Single-byte WRITE: `TX_LEN=1`, push 1 byte, start; monitor sees `{addr+W, byte}`; both ACK flags = 0 |
| **T8**  | Multi-byte WRITE: `TX_LEN=3`, push three bytes; monitor captures all three on the wire |
| **T9**  | Pure READ: `TX_LEN=0, RX_LEN=1`; slave drives `0x7C`; verify `RDATA = 0x7C` |
| **T10** | Multi-byte READ: `RX_LEN=3`; slave drives 3 bytes; verify all pop from `RDATA` |
| **T11** | Register-read pattern: `TX_LEN=1, RX_LEN=2`; verify repeated-START + 2-byte read (`mon_start_cnt = 2`); verify both bytes from `RDATA` |
| **T12** | Clock stretching: slave holds SCL low for 50 AXI cycles mid-transaction; verify master pauses and resumes; transaction still completes |
| **T13** | Read unmapped offset (`0x100`); verify `rresp = SLVERR`, `rdata = 0` |
| **T14** | Write unmapped offset (`0x100`); verify `bresp = SLVERR`, `DEV_ADDR` unchanged |
| **T15** | Write to `RDATA` (mapped RO); verify `bresp = OKAY` |
| **T16** | Write to `STATUS` (mapped RO); verify `bresp = OKAY` |
| **T17** | IRQ enabled: pending sets on busy → idle, `o_irq = 1`, W1C clears |
| **T18** | Bus error: hold SDA low across a transaction; verify `STATUS.bus_err = 1` and `STATUS.busy = 0` after timeout |
| **T19** | Bus recovery: `CTRL.recover` drives ≥ 9 SCL pulses + STOP; `STATUS.bus_err` clears |
| **T20** | Asymmetric SCL timing: a second `i2c_master` instantiated with `SCL_DIV_LOW=8, SCL_DIV_HIGH=4` is kicked on a private bus; the TB samples the first complete SCL period and checks `tLOW >= 1.5 × tHIGH` plus absolute-range bounds (80 ns ± 20 ns low, 40 ns ± 20 ns high) |
| **T21** | STOP-time `bus_err`: after a clean ADDR + TX byte the slave pins SDA low so the master cannot release at STOP; verify `STATUS.bus_err = 1` after `STRETCH_TO` timeout, `arb_lost = 0` |
| **T22** | Multi-master arbitration loss: a contending TB process pulls SDA low during the first '1' bit of the ADDR phase; verify `STATUS.arb_lost = 1`, `busy = 0`, `bus_err = 0` |
| **T23** | `ADDR_CFG` (0x1C) read/write round-trip + reset value |
| **T24** | 10-bit addressing — write: program `addr10=1`, `DEV_ADDR=0x2A5`, push 2 data bytes; a fake 10-bit slave (`slave_response_10bit`) ACKs every byte, and the bus monitor captures the four-byte sequence `0xF4, 0xA5, 0x11, 0x22` (W-prefix, A7..A0, data, data) |
| **T25** | 10-bit addressing — register-read with repeated-START: `TX_LEN=1, RX_LEN=2`; bus monitor captures `0xF4, 0xA5, 0x42, 0xF5` (W-prefix, A7..A0, reg-addr, R-prefix) and `mon_start_cnt = 2`; both RX bytes pop from `RDATA` |
| **T26** | AXI-Stream TX-FIFO push: drive three bytes through `s_axis_tx`; verify `STATUS.tx_count = 3` and the bus monitor captures all three on the wire after the address byte |
| **T27** | AXI-Stream RX-FIFO drain: run a 3-byte READ with a fake slave, drain the RX FIFO via `m_axis_rx`, verify all three bytes match |
| **T28** | Slave-mode starter — WRITE direction: `i2c_slave` (DEV_ADDR=0x55) listens on the FM master's bus; the FM master writes one byte (0x99) to 0x55; verify the slave's `o_rx_valid` pulses, `o_rx_data = 0x99`, and the address-match flag was observed |
| **T29** | Slave-mode READ direction (1 byte): a 4-deep TB-side TX register file feeds `slv.i_tx_data`; the FM master issues `TX_LEN=0, RX_LEN=1` to 0x55; verify the master's RX side captures `0x6E`, the slave popped exactly once (`slv_tx_rd_idx = 1`), and the master's `addr_ack = 0` (ACK seen) |
| **T30** | Slave-mode READ direction (3 bytes): same setup but `RX_LEN=3` with the FM master M-ACKing the first two bytes and M-NACKing the last; verify all three bytes (`0xF0, 0x0D, 0xC0`) arrive in order and the slave popped exactly three times |
| **T31** | General-call broadcast: a second slave (`u_slave_gc`, `DEV_ADDR=0x66`, `GEN_CALL_EN=1`) is added to the FM bus; the FM master writes `0x77` to address `0x00`; verify `u_slave_gc` captures the byte and asserts `o_gen_call`, while `u_slave` (`GEN_CALL_EN=0`) stays silent |
| **T32** | Slave clock-stretching: TB pre-asserts `slv.i_stall=1`; the FM master kicks a 1-byte write; verify `fm_scl = 0` and `fm_done = 0` while the slave is stretching after the ADDR ACK; drop `i_stall`; verify the byte is received and `fm_done = 1` |
| **T33** | `SLV_*` register R/W round-trip: `SLV_CFG` (dev_addr + gen_call_en), `SLV_TX`, `SLV_CTRL`, `SLV_STATUS` initial-zero |
| **T34** | Loopback WRITE: master at `DEV_ADDR=0x60` writes one byte (`0xB5`) to the **internal** slave configured via `SLV_CFG`. `SLV_STATUS.rx_pending` sets, `SLV_RX` returns the byte and clears pending, master then completes (auto-stall released on the `SLV_RX` read) |
| **T35** | Loopback READ: master at `0x60` reads one byte from the internal slave; preloaded `SLV_TX = 0xCD` appears in master's `RDATA` |
| **T36** | General-call via `SLV_CFG.gen_call_en`: master broadcasts to `0x00`; the slave (dev_addr `0x60`, `gen_call_en = 1`) captures the byte and `SLV_STATUS.rx_pending` sets |
| **T37** | Software stall via `SLV_CTRL.stall`: master starts a write to the internal slave with stall asserted; `STATUS.busy` stays high; on stall release the byte arrives in `SLV_RX` |
| **T38** | NACK on a 7-bit address, write to an absent device (`TX_LEN=3`): `STATUS.addr_ack = 1`, `data_ack = 0`, `bus_err = 0`, `tx_count = 3` (nothing popped); the monitor sees one byte (`0xA0`) and one STOP |
| **T39** | NACK on a 7-bit address, read from an absent device (`RX_LEN=2`): `addr_ack = 1`, `rx_count = 0`; the monitor sees one byte (`0xA1`) and one STOP |
| **T40** | NACK on the 2nd of 3 written bytes (`slave_nack_at`): the master stops after the NACKed byte (monitor sees `{0xA0, 0x11, 0x22}` and one STOP), `data_ack = 1`, `tx_count = 1` (the 3rd byte is unsent); after `CTRL.clear_fifos` the next write has `addr_ack = data_ack = 0` and reaches the slave |
| **T41** | NACK on the 10-bit W-prefix, write to an absent device: the monitor sees one byte (`0xF4`) and one STOP; `addr_ack = 1`, `tx_count = 1` |
| **T42** | NACK on the 10-bit second address byte (`slave_nack_addr2`): the slave ACKs `0xF4` and withholds the ACK of `0xA5`; the monitor sees `{0xF4, 0xA5}` and one STOP; `addr_ack = 1`, `tx_count = 1` |
| **T43** | One write in flight: with `BREADY` low, a second `WDATA` write's AW/W is not accepted while the first B is pending; both B responses arrive once `BREADY` rises, `tx_count` = 2 and `WDATA` reads back the second byte |

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_i2c
make verilator_all    # Verilator
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 144 PASS, 0 FAIL ===` followed by
`[TEST] PASSED`.

---

## 8. Register-Map Generation (PeakRDL)

The register map is defined once in [`rdl/axim_i2c.rdl`](rdl/axim_i2c.rdl)
and projected into other formats via the Makefile (requires
`pip install peakrdl peakrdl-regblock peakrdl-c peakrdl-html peakrdl-ipxact`):

| Target              | Output                                  | Purpose |
|---------------------|-----------------------------------------|---------|
| `make rdl-regblock` | `rdl/gen/…` regblock SV (`--cpuif axi4-lite`) | Optional generated decode logic |
| `make rdl-header`   | `rdl/gen/axim_i2c_regs.h`               | C header for embedded software |
| `make rdl-html`     | `rdl/gen/docs/`                         | Browsable HTML register reference |
| `make rdl-ipxact`   | `ipxact/memoryMap.xml`                  | IP-XACT memory-map for integration |
| `make rdl-all`      | all of the above                        | One-shot generation |
| `make rdl-clean`    | -                                       | Remove all generated artifacts |

The current `axim_i2c.sv` implements the decode by hand; the regblock
target is provided as a future-proofing option.

---

## 9. Synthesis Results (Yosys)

Quick gate-level sanity check using the open-source
[Yosys](https://github.com/YosysHQ/yosys) flow. These are **not vendor
place-and-route results** - they are technology-independent cell counts
intended to catch unintended latches / inferred memories and to serve
as a regression baseline. Not a sign-off resource estimate.

### 9.1 Flow

This section records the legacy mapped sky130hd synthesis baseline for this
unit.

`hdl/i2c_master.sv` and `hdl/axim_i2c.sv` are converted to plain
Verilog with [`sv2v`](https://github.com/zachjs/sv2v), then driven
through Yosys with the script in [`syn/synth.ys`](syn/synth.ys).
Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → axim_i2c_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters: `A=32`, `D=32`, `SCL_DIV=4`, `STRETCH_TO=1024`,
`FIFO_DEPTH=16`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Numbers come from the final `=== axim_i2c ===` stat
block of the generated `axim_i2c_orfs_synth.log`. Refresh with
`make librelane_synth` after any HDL change.

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 1,681 |
| Chip area (µm²)                                         | 21,023.91 |
| Sequential area (µm² / %)                               | 11,692.46 (55.62%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 462 |
| `sky130_fd_sc_hd__dfstp_2` (posedge, async set-low)     | 5 |
| **Total FFs**                                           | **467** |

Sequential area dominates at ~56% — the FIFO and timing-counter state.

---

## 10. Known Issues / TODO

No known functional issues and no parked enhancements at this time.
Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit
hash after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| 2026-10-31 | `8f19f322` | **`BUG-030`: `i2c_master` stops on a NACK.** The core recorded the ACK bit of an address or written byte and carried on, so a transaction to an absent device clocked every byte and a read pushed `RX_LEN` bytes of `0xFF` into the RX FIFO. A NACK on an address byte or a written byte now ends the transaction with a STOP; the unsent TX bytes stay in the TX FIFO. The wrapper is unchanged. T24 wrote its 10-bit bytes with no slave on the bus and relied on the master going on through NACKs; it now runs `slave_response_10bit`. New T38-T42 cover a NACK on a 7-bit and a 10-bit address (first and second byte), on a read from an absent device, and on the 2nd of 3 written bytes, with the status flags, the TX FIFO fill and the bytes on the wire checked; against the previous core 11 checks fail. Verilator 5.052: 144 PASS, 0 FAIL. | • `BUG-030` |
| 2026-05-18 | `6424c10` | **Slave-side AXI-Lite register-file front end.** Closes the last remaining §10 TODO. `i2c_slave`'s `DEV_ADDR` / `GEN_CALL_EN` parameters become runtime inputs (`i_dev_addr`, `i_gen_call_en`) so the wrapper can program them at run time. [`axim_i2c.sv`](hdl/axim_i2c.sv) gains five new registers at `0x20..0x30` — `SLV_CFG` (dev_addr + gen_call_en, default `0x7F` for silent), `SLV_TX` (single-byte read-response register), `SLV_RX` (RO, latched byte, read clears `rx_pending` and releases auto-stretch), `SLV_STATUS` (live `addr_match` / `gen_call` + `rx_pending`), `SLV_CTRL` (software-driven stall) — and instances `i2c_slave` on the same `io_scl` / `io_sda` boundary as the master via wired-AND of both modules' open-drain oens. Auto-stretch is hard-wired (`i_stall = SLV_CTRL.stall \| rx_pending`) so software-paced single-byte reads can never lose data. Testbench adds **T33** (SLV_* register R/W round-trip), **T34** (loopback WRITE: master→internal slave, rx_pending set, SLV_RX clears it, transaction completes), **T35** (loopback READ: master pulls preloaded SLV_TX into RDATA), **T36** (general-call broadcast via SLV_CFG), **T37** (software stall holds master mid-transaction). Suite at **112 PASS / 0 FAIL**. README §2 / §5.1 / §7.2 / §7.3 / §10 updated; the slave HDL status is bumped from **Starter** to **Complete**. Full-wrapper Yosys synth (master + slave + axim_i2c) shows 0 inferred latches and 0 check problems. | • Last remaining §10 TODO: slave AXI-Lite register-file front end |
| 2026-05-18 | `78de5c1` | **Slave-mode general-call detector + clock-stretching.** Adds two complementary capabilities to [`i2c_slave`](../../peripheral/i2c/hdl/i2c_slave.sv): (1) new parameter `GEN_CALL_EN` (default `0`) + output `o_gen_call`. When enabled, the address-match logic also ACKs the broadcast byte `0x00` (general-call, write-only) and asserts `o_gen_call` for the duration of that transaction without setting `o_addr_match`. (2) new output `o_scl_oen` + input `i_stall` for host-driven clock-stretching. The FSM now has a `S_STALL` state (encoding still fits in 4 bits) that the slave enters at three checkpoints when `i_stall=1`: after the ADDR ACK (for both directions), after every receive byte's ACK, and after the master's M-ACK on transmit. While in `S_STALL` the slave pulls `o_scl_oen` low; on `i_stall` release it transitions to a deferred `r_post_stall_st`. `w_start` / `w_stop` clear stall mid-stretch. Testbench instances a second slave at 0x66 with `GEN_CALL_EN=1`, also drives SCL open-drain from the slave on the FM bus, and adds **T31** (general-call broadcast: 0x66-slave ACKs `0x00`, 0x55-slave silent) and **T32** (slave stretches SCL after ADDR ACK; master pauses with `fm_scl=0` / `fm_done=0`, resumes on stall release). Suite at **98 PASS / 0 FAIL**. README §2 status row, §7.2 test list, §7.3 expected count, and §10 TODO updated. | • General-call (`0x00`) detector TODO<br>• Slave-mode TODO: clock-stretching (AXI-Lite register-file front end is the only remaining sub-item) |
| 2026-05-18 | `0f52bf0` | **Slave-mode READ direction.** Extends [`i2c_slave`](../../peripheral/i2c/hdl/i2c_slave.sv) from a write-only starter into a bidirectional 7-bit slave. Adds new ports `o_tx_pop` (1-cycle pulse) and `i_tx_data[7:0]` (host's TX-buffer head) mirroring the master's controller-interface convention. Adds three new FSM states (`S_TX_BITS`, `S_TX_ACK`, `S_TX_RESUME`) that shift the latched TX byte MSB-first on every SCL falling edge, release SDA after the 8th bit, sample the master's M-ACK / M-NACK on the next SCL rising edge, and either load a fresh byte (M-ACK) or park at `S_DONE` until STOP (M-NACK). State encoding widens from 3 to 4 bits. Testbench adds a 4-byte TB-side TX register file driving `slv.i_tx_data`, an FM-master RX capture buffer, and two new tests — **T29** (1-byte slave-read) and **T30** (3-byte slave-read with M-ACK / M-NACK) — bringing the suite to **88 PASS / 0 FAIL**. README §2 status row, §7.2 test list, §7.3 expected count, and §10 TODO updated. | • Item 2 (slave-mode TODO): read-direction support — clock-stretching and AXI-Lite register-file front end still open |
| 2026-05-18 | `535a8eb` | **Knock down the remaining TODO list: 10-bit addressing, multi-master arbitration, AXI-Stream sideband, and a slave-mode starter.** New `ADDR_CFG` register at `0x1C` (bit 0 = `addr10`) selects 7-bit vs 10-bit addressing; `DEV_ADDR` widens to `[9:0]` with `wstrb[1]` honoured for the upper bits; the master FSM gains `S_ADDR2_LO/HI` / `S_AACK2_LO/HI` states for the second address byte, and `S_REPSTART_SDA_LO` now loads the 10-bit R-prefix `{11110,A9,A8,1}` when `addr10=1`. New `o_i2c_arb_lost` output + `STATUS.arb_lost` (bit 4): the master samples SDA at the end of every `S_ADDR_HI` / `S_ADDR2_HI` / `S_TX_HI` and aborts to `S_ARB_LOST` when it is releasing the line but sees it being pulled low — this also reclassifies the pre-existing "stuck-low SDA on first ADDR bit" scenario (formerly T18's `bus_err`) as the more accurate arbitration loss. New AXI-Stream sideband: `s_axis_tx` (slave-in) pushes bytes into the TX FIFO, `m_axis_rx` (master-out) drains the RX FIFO; both arbitrate with the AXI-Lite WDATA/RDATA path so only one source touches each FIFO per cycle. New starter slave module [`i2c_slave`](../../peripheral/i2c/hdl/i2c_slave.sv): minimal 7-bit receive-only slave (START detect, address match, ACK, N-byte capture, STOP detect) — intended as a foundation for a future register-mapped slave; read direction and clock-stretching are explicit follow-on work. TB grows to **79 PASS, 0 FAIL** via new tests T21 (STOP-time `bus_err`), T22 (single-bit arb loss), T23 (`ADDR_CFG` R/W), T24 (10-bit write), T25 (10-bit register-read with R-prefix), T26 (AXI-Stream TX push), T27 (AXI-Stream RX drain), T28 (slave-mode smoke test). README §2 / §5 / §7 / §10 updated. | • Item 1: 10-bit addressing<br>• Item 2: Slave-mode starter (read-direction + AXI-Lite register-file front-end still open)<br>• Item 3: Multi-master arbitration<br>• Item 4: DMA / AXI-Stream sideband |
| 2026-05-18 | `535a8eb` | **Fast-mode asymmetric SCL timing.** Split the master FSM's single `SCL_DIV` parameter into `SCL_DIV_LOW` and `SCL_DIV_HIGH` (each defaulting to `SCL_DIV` for backwards compatibility). The half-period terminal count now switches on `o_scl_oen`: the LOW half uses `SCL_DIV_LOW`, the HIGH half uses `SCL_DIV_HIGH`. The wrapper forwards both new parameters to the master submodule. New test T20 instantiates a second `i2c_master` with `SCL_DIV_LOW=8, SCL_DIV_HIGH=4` on a private I2C bus, captures the first complete SCL period, and confirms `tLOW >= 1.5 × tHIGH` along with absolute-range bounds (measured: 80 ns low, 40 ns high). Existing T1-T19 unchanged. README §3 expands the parameter table with recommended Fast-mode / Fast-mode-plus divider values at a 100 MHz AXI clock. | • Item 4: Fast-mode (400 kHz) / Fast-mode-plus (1 MHz) timing |
| 2026-05-15 | `d3d7c7f` | **Feature work: items 1-5 of the TODO list.** Refactored the master FSM around a `(TX_LEN, RX_LEN)` byte-count interface with TX/RX FIFOs (default 16 bytes) and added a repeated-START sequence so a single launched transaction can do `CMD+ADR+DATA`-style register reads. Converted SCL to open-drain at the boundary (`io_scl` with internal `o_scl_oen` / `i_scl_in`); the SCL divider now pauses while the slave holds SCL low (clock-stretching). Added a stuck-low-SDA timeout at the STOP-rising step (`STATUS.bus_err`) and a `CTRL.recover` command that drives 9 SCL pulses + STOP to free a stuck slave. Added `DEV_ADDR` range check returning SLVERR on bit 7 set. New `LEN` register (TX_LEN, RX_LEN); expanded `STATUS` (bus_err, tx_count, rx_count); expanded `CTRL` (start, clear_fifos, recover). Direction is now implicit from the lengths instead of a `CTRL.rw` bit. TB extended to 19 directed tests / 42 checks including multi-byte writes / reads, register-read with repeated-START, clock stretching, bus-error detection, and recovery sequence. RDL / README §3 / §4 / §5 / §6 / §7 / §9 / §10 updated. | • Item 1: Multi-byte transactions <br>• Item 2: Repeated-START <br>• Item 3: Clock stretching <br>• Item 4: Bus-error detection + recovery <br>• Item 5: DEV_ADDR range check |
| 2026-05-15 | `efdc5b4` | **Bring unit up to axim_gpio / axim_spi parity.** Renamed `axim_i2_c_master.{sv,_tb.sv,_filelist.mk}` → `axim_i2c{_master.sv,_tb.sv,_filelist.mk}` per the unit-naming convention; split the original monolithic AXI+I2C module into a clean `axim_i2c.sv` AXI-Lite slave wrapper (DEV_ADDR / WDATA / RDATA / CTRL / STATUS / IRQ register file, SLVERR on unmapped offsets) and a `i2c_master.sv` controller-interface FSM with async-reset, ACK-flag capture, READ support (master MNACK + per-bit MISO capture), and open-drain SDA decomposed into `o_sda_oen` / `i_sda_in`. Added `rdl/axim_i2c.rdl` source-of-truth and `make rdl-*` PeakRDL projection targets. Added `syn/synth.ys` and `make yosys-synth` flow. Rewrote the testbench as a 13-step / 30-check directed AXI-Lite TB with an I2C bus monitor and a fake-slave responder (ACK / NACK / drive read data). README rewritten to follow the [README_STANDARD](../../../doc/README_STANDARD.md) template. | • Module name `axim_i2_c_master` had a stray underscore that broke the unit-naming convention <br>• AXI-Lite slave and I2C FSM were in a single file with no clean separation <br>• `I2C_ADDR` was a compile-time parameter, not a register — software couldn't target multiple slaves <br>• Read direction was unimplemented (FSM only ran the write path) <br>• No ACK/NACK capture or status reporting <br>• README claimed "completeness uncertain", testbench was minimal write-only check |
| 2026-05-08 | _initial_ | Initial `axim_i2_c_master.sv` AXI4-Lite-to-I2C bridge (write-only, fixed device address). Directed TB confirms 9 PASS / 0 FAIL on a single hard-coded write transaction. | _n/a_ |

---

## Appendix: Recommended VS Code Extensions for This README

The WaveDrom JSON blocks in [§6 Protocol Behavior](#6-protocol-behavior)
only render when the markdown preview understands the `wavedrom` fenced
code language. Install one of:

| Extension | Marketplace ID | Notes |
|-----------|----------------|-------|
| **Markdown Preview Enhanced** (recommended) | `shd101wyy.markdown-preview-enhanced` | Renders `wavedrom`, `mermaid`, `plantuml`, `graphviz`, KaTeX, and more in a dedicated preview pane. Covers any future diagrams added to IADTM docs. |
| Markdown WaveDrom Preview | `nuko-yokohama.markdown-wavedrom` | Patches the built-in VS Code markdown preview to recognize `wavedrom` fences. Lighter weight; no other diagram tooling. |

Install from the Extensions sidebar (Ctrl+Shift+X). Without one of
these the WaveDrom blocks appear as raw JSON in the preview. As a
no-install fallback, paste the contents of any `wavedrom` fenced block
into <https://wavedrom.com/editor.html> to render it online.
