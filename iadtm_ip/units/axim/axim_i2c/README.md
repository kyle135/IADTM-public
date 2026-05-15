# axim_i2c

**Unit path:** `iadtm_ip/units/axim/axim_i2c`

AXI4-Lite slave I2C master controller. Wraps an embedded single-byte I2C
master FSM (`axim_i2c_master`) behind a small register file: software
programs a 7-bit device address, a write byte, and a direction, writes a
single start bit, then polls a busy flag (or services an interrupt) and
reads back the captured read byte plus ACK flags. SCL is divided from the
AXI clock by an integer parameter; SDA is open-drain with the master
driver decomposed into `o_sda_oen` / `i_sda_in` internally and presented
as the canonical `inout io_sda` at the wrapper boundary.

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
   - 4.8 [Interrupt](#48-interrupt)
5. [Register Map](#5-register-map)
   - 5.1 [Address Decode](#51-address-decode)
   - 5.2 [DEV_ADDR (0x00)](#52-dev_addr-0x00)
   - 5.3 [WDATA (0x04)](#53-wdata-0x04)
   - 5.4 [RDATA (0x08)](#54-rdata-0x08)
   - 5.5 [CTRL (0x0C)](#55-ctrl-0x0c)
   - 5.6 [STATUS (0x10)](#56-status-0x10)
   - 5.7 [IRQ (0x14)](#57-irq-0x14)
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
   - 9.2 [Generic Mapping](#92-generic-mapping)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)

---

## 1. Overview

`axim_i2c` exposes a register-mapped front end to a single-byte I2C master
core. Each launched transaction consists of:

```
START -> ADDR[6:0] + R/W -> ADDR_ACK -> DATA[7:0] -> DATA_ACK -> STOP
```

Software sequence for a write transaction:

```
write DEV_ADDR = <7-bit slave address>
write WDATA    = <byte to send>
write CTRL     = 0x1            // start (rw=0 = write)
poll  STATUS until bit 0 = 0    // wait for idle
read  STATUS                    // STATUS[1] = addr ACK, STATUS[2] = data ACK
```

Software sequence for a read transaction:

```
write DEV_ADDR = <7-bit slave address>
write CTRL     = 0x3            // start (bit 0) + rw=1 (bit 1)
poll  STATUS until bit 0 = 0    // wait for idle
read  RDATA                     // captured slave-driven byte
read  STATUS                    // STATUS[1] = addr ACK (data ACK = MNACK = 1)
```

The embedded `axim_i2c_master` FSM walks the 24-state transaction. SCL is
push-pull (no clock-stretching support). SDA is open-drain: the master
pulls SDA low via `o_sda_oen = 0` and releases via `o_sda_oen = 1`; an
external pull-up returns the line high. During AACK and (on reads) the
DATA phases the master keeps SDA released so the slave can drive the bus.

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_i2c.sv`         | `axim_i2c`        | **Complete** - AXI4-Lite slave register-file wrapper |
| `hdl/axim_i2c_master.sv`  | `axim_i2c_master` | **Complete** - Single-byte I2C master FSM with controller (start/done/rw/dev_addr/wdata/rdata/ack) interface |

---

## 3. Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A`       | `32`    | AXI address width in bits |
| `D`       | `32`    | AXI data    width in bits |
| `SCL_DIV` | `4`     | AXI clocks per SCL half-period (SCL period = 2 * SCL_DIV AXI cycles) |

Constraints:

- `SCL_DIV >= 2` (otherwise the half-period counter is degenerate).
- The `axim_i2c_master` parameter `SCL_DIV` is forwarded from the wrapper.

---

## 4. Port Map

All ports follow the IADTM coding standard direction prefix convention
(`i_` = input, `o_` = output, `io_` = bidirectional). See
[`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `i_clk`  | in  | 1     | System clock |
| `i_rstn` | in  | 1     | Active-low asynchronous reset |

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
| `o_scl`  | out   | 1     | I2C serial clock (push-pull; idles high). No clock-stretching support. |
| `io_sda` | inout | 1     | I2C serial data (open-drain via the wrapper's tri-state driver; needs an external pull-up). |

The wrapper drives `io_sda` as `w_sda_oen ? 1'bz : 1'b0` and reads the
bus value back into `i_sda_in` for the embedded master's ACK / read-data
capture.

### 4.8 Interrupt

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

The decoder compares the full `A`-bit AXI address against the six mapped
offsets. Unmapped addresses do **not** alias - they return `2'b10`
(SLVERR) on both read and write channels.

| Offset | Name       | Access  | Reset         | Description |
|--------|------------|---------|---------------|-------------|
| `0x00` | `DEV_ADDR` | R/W     | `0x0000_0000` | 7-bit I2C device address (`[6:0]`) |
| `0x04` | `WDATA`    | R/W     | `0x0000_0000` | Byte to write (`[7:0]`) |
| `0x08` | `RDATA`    | RO      | `0x0000_0000` | Captured read byte (`[7:0]`) |
| `0x0C` | `CTRL`     | mixed   | `0x0000_0000` | bit 0 = start (W1S, self-clearing; reads 0); bit 1 = rw (R/W) |
| `0x10` | `STATUS`   | RO      | `0x0000_0000` | bit 0 = busy; bit 1 = addr_ack; bit 2 = data_ack |
| `0x14` | `IRQ`      | mixed   | `0x0000_0000` | bit 0 = pending (W1C); bit 1 = enable (R/W) |
| other  | -          | -       | -             | Reads return 0 with `rresp = SLVERR`; writes are dropped with `bresp = SLVERR` |

### 5.2 DEV_ADDR (0x00)

7-bit I2C device address transmitted as the high 7 bits of the address
byte. The R/W bit (bit 0 of the address byte on the wire) is supplied
by `CTRL.rw`. Only byte-strobe 0 is honoured on write; upper bits read
as zero.

| Bits      | Name       | Access | Reset | Description |
|-----------|------------|--------|-------|-------------|
| `[D-1:7]` | -          | RO     | `0`   | Reserved. Reads as zero. |
| `[6:0]`   | `dev_addr` | R/W    | `0`   | 7-bit device address. |

### 5.3 WDATA (0x04)

Byte transmitted on SDA during the data phase of a write transaction
(`CTRL.rw = 0`). Ignored for read transactions. Only byte-strobe 0 is
honoured on write; upper bits read as zero.

| Bits      | Name    | Access | Reset | Description |
|-----------|---------|--------|-------|-------------|
| `[D-1:8]` | -       | RO     | `0`   | Reserved. Reads as zero. |
| `[7:0]`   | `wdata` | R/W    | `0`   | Write data byte, MSB-first. |

### 5.4 RDATA (0x08)

Byte captured from SDA during the data phase of a read transaction
(`CTRL.rw = 1`). Read-only; writes return OKAY and are silently
dropped. Holds the most recent read byte until the next read
transaction overwrites it.

| Bits      | Name    | Access | Reset | Description |
|-----------|---------|--------|-------|-------------|
| `[D-1:8]` | -       | RO     | `0`   | Reserved. Reads as zero. |
| `[7:0]`   | `rdata` | RO     | `0`   | Captured read data byte, MSB-first. |

### 5.5 CTRL (0x0C)

Control register. Writing bit 0 = 1 launches an I2C transaction using
the currently programmed `DEV_ADDR`, `WDATA`, and direction. Bit 0 is
self-clearing in hardware and always reads as zero. Bit 1 selects the
direction and is sticky R/W. Only byte-strobe 0 is honoured.

| Bits      | Name    | Access  | Reset | Description |
|-----------|---------|---------|-------|-------------|
| `[D-1:2]` | -       | RO      | `0`   | Reserved. |
| `[1:1]`   | `rw`    | R/W     | `0`   | Direction: `0` = write, `1` = read. |
| `[0:0]`   | `start` | W1S/RO0 | `0`   | Write 1 to start a transaction. Self-clearing. |

### 5.6 STATUS (0x10)

Read-only status. `busy` is high while the master is running a
transaction; `addr_ack` and `data_ack` reflect the value sampled on SDA
during the ACK pulse of the most recent transaction (`0` = slave ACK,
`1` = slave NACK or master-MNACK on read). Writes return OKAY and are
silently dropped.

| Bits      | Name        | Access | Reset | Description |
|-----------|-------------|--------|-------|-------------|
| `[D-1:3]` | -           | RO     | `0`   | Reserved. |
| `[2:2]`   | `data_ack`  | RO     | `0`   | Data-phase ACK (writes) or `1` = MNACK (reads). |
| `[1:1]`   | `addr_ack`  | RO     | `0`   | Address-phase ACK. `0` = slave ACK, `1` = NACK. |
| `[0:0]`   | `busy`      | RO     | `0`   | `1` = master busy; `0` = idle / ready. |

### 5.7 IRQ (0x14)

Sticky busy → idle interrupt. The `pending` bit latches on every
busy → idle transition and is cleared by software writing `1`
(write-1-to-clear). The `enable` bit masks the external `o_irq` line -
`pending` still latches when disabled, so software can switch to
interrupt-driven operation later without missing the edge.

| Bits      | Name      | Access  | Reset | Description |
|-----------|-----------|---------|-------|-------------|
| `[D-1:2]` | -         | RO      | `0`   | Reserved. |
| `[1:1]`   | `enable`  | R/W     | `0`   | `1` = unmask `o_irq`; `0` = mask. |
| `[0:0]`   | `pending` | W1C/RO  | `0`   | Set by HW on busy → idle; write 1 to clear. |

`o_irq` is asserted while `pending & enable` is true. Writing
`pending = 1` in the same cycle that the master returns to idle is a
benign race; the hardware **set** wins so the edge is never lost.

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
are dropped with `o_s_axi_bresp = 2'b10` (SLVERR).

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
edge where the master is in `I2C_IDLE`. The master then walks through
START → 8-bit address (7 dev_addr bits + R/W) → AACK → 8-bit data →
DACK → STOP:

```wavedrom
{ "signal": [
    { "name": "i_clk",          "wave": "p.................." },
    { "name": "ctrl_write",     "wave": "010................" },
    { "name": "w_i2c_start",    "wave": "0..10.............." },
    { "name": "o_scl",          "wave": "1.........p.p.p.1.." },
    { "name": "io_sda (master)","wave": "1..0xxxxxxxxxxxxx10.", "data": ["START","A6","A5","..","R/W","Z","D7","..","D0","Z","STOP"] },
    { "name": "io_sda (slave)", "wave": "1xxxxxxxxxxxxxxx1...", "data": ["","","ACK","","","","ACK",""] },
    { "name": "STATUS.busy",    "wave": "0...1.............0." }
  ],
  "head": { "text": "I2C single-byte write: START → ADDR+R/W → ACK → DATA → ACK → STOP" },
  "config": { "hscale": 1 }
}
```

For a **write** transaction (`rw = 0`), the DBIT7..DBIT0 states shift
`WDATA` MSB-first onto SDA, then the master releases SDA in DACK and
samples the slave's ACK into `STATUS.data_ack`.

For a **read** transaction (`rw = 1`), the master keeps SDA released
during DBIT7..DBIT0 and captures `i_sda_in` on each SCL rising edge
into `RDATA[7:0]` (MSB-first). DACK is a master-NACK (MNACK = SDA
released = high), terminating the read; `STATUS.data_ack` is `1` in
this case.

`o_scl` idles high and pulses 8 times for the address byte, once for
AACK, 8 times for the data byte, and once for DACK. STOP is signalled
by SDA rising while SCL is high after DACK.

### 6.4 Reset

`i_rstn` is **active-low asynchronous**. All register state, AXI
handshake outputs, the start-request latch, and the master's FSM /
SCL divider reset. `o_scl` and `o_sda_oen` reset high (SCL idle high,
SDA released → bus high via the pull-up). `STATUS` resets to all
zeros (busy=0, both ACK flags = 0 / "no error").

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/axim_i2c_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

The testbench drives the AXI-Lite slave port for register access, runs
a software-style I2C bus monitor (snoops SDA on every SCL rising edge),
and includes a **fake slave** task (`slave_response`) that
independently controls SDA: it can ACK or NACK each phase and drive a
caller-specified byte onto SDA during a read.

### 7.2 Test Cases

| Test | Description |
|------|-------------|
| **T1**  | Reset — `STATUS = 0`, `SCL = 1`, `SDA = 1` (pull-up released) |
| **T2**  | `DEV_ADDR` write / read-back round-trip |
| **T3**  | `WDATA` write / read-back round-trip |
| **T4**  | `CTRL.rw` write / read-back round-trip; `CTRL.start` reads back as 0 |
| **T5**  | I2C WRITE transaction: program `DEV_ADDR=0x50`, `WDATA=0xA5`; slave ACKs both phases; verify monitor sees address `0x50`, R/W=0, data `0xA5`, and `STATUS.addr_ack = STATUS.data_ack = 0` |
| **T6**  | I2C READ transaction: program `DEV_ADDR=0x50`, `CTRL=0x3`; slave ACKs address and drives `0x3C` on SDA; verify `RDATA = 0x3C`, `STATUS.addr_ack = 0`, `STATUS.data_ack = 1` (MNACK) |
| **T7**  | Slave NACKs the address phase; verify `STATUS.addr_ack = 1` |
| **T8**  | Read unmapped offset (`0x100`); verify `rresp = SLVERR`, `rdata = 0` |
| **T9**  | Write unmapped offset (`0x100`); verify `bresp = SLVERR`, `DEV_ADDR` unchanged |
| **T10** | Write to `RDATA` (mapped RO); verify `bresp = OKAY`, `DEV_ADDR` unchanged |
| **T11** | Write to `STATUS` (mapped RO); verify `bresp = OKAY`, `DEV_ADDR` unchanged |
| **T12** | IRQ enabled: pending sets on busy → idle, `o_irq = 1`, IRQ reg reads `0x3`, W1C clears `o_irq` |
| **T13** | IRQ disabled: pending still latches but `o_irq` stays `0`; enabling later asserts `o_irq` from the sticky pending |

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_i2c
make iverilog_all     # Icarus Verilog
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 30 PASS, 0 FAIL ===` followed by
`[TEST] PASSED`.

---

## 8. Register-Map Generation (PeakRDL)

The register map is defined once in [`rdl/axim_i2c.rdl`](rdl/axim_i2c.rdl)
and projected into other formats via the Makefile (requires
`pip install peakrdl peakrdl-regblock peakrdl-c peakrdl-html peakrdl-ipxact`):

| Target              | Output                                  | Purpose |
|---------------------|-----------------------------------------|---------|
| `make rdl-regblock` | `rdl/gen/…` regblock SV (`--cpuif axi4-lite`) | Optional generated decode logic |
| `make rdl-header`   | `rdl/gen/i2c_regs.h`                    | C header for embedded software |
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

`hdl/axim_i2c_master.sv` and `hdl/axim_i2c.sv` are converted to plain
Verilog with [`sv2v`](https://github.com/zachjs/sv2v), then driven
through Yosys with the script in [`syn/synth.ys`](syn/synth.ys).
Reproduce locally:

```bash
make yosys-synth      # runs sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
```

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(default parameters: `A=32`, `D=32`, `SCL_DIV=4`).

### 9.2 Generic Mapping

Technology-independent cell counts from the default `synth` pass:

| Metric                    | Wrapper (`axim_i2c`) | FSM (`axim_i2c_master`) | Hierarchical total |
|---------------------------|----------------------|--------------------------|--------------------|
| Total cells               | 414                  | 475                      | 888                |
| Latches                   | **0**                | **0**                    | **0**              |
| Inferred memories         | **0**                | **0**                    | **0**              |
| `check` problems reported | **0**                | **0**                    | **0**              |

**Yosys notes:**

- `synth` emits a benign “Detected loop at `w_i2c_start`” warning. The
  gate `r_start_request & w_i2c_done` looks like a loop through the
  master's `o_i2c_done` even though `w_i2c_done` is purely a function
  of registered state. No real combinational loop; `check` reports
  `0 problems`.
- `synth` also warns that it has “limited support for tri-state
  logic” for the `io_sda` driver. Generic synthesis flattens the
  tri-state; on a real target the open-drain pad would resolve at the
  I/O cell.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **Multi-byte transactions.** Each launched transaction transmits
      or receives exactly one byte. Real I2C devices typically need
      register-address + multi-byte reads/writes with repeated-START.
      Promote `WDATA` to a small TX FIFO + `RDATA` to a small RX FIFO
      and add a length register.
- [ ] **Repeated START.** No support today; required for any
      "register-read" pattern (write reg-addr, repeated START, read
      data) on most I2C peripherals.
- [ ] **Clock stretching.** `o_scl` is push-pull. Convert to
      open-drain (with an `i_scl_in` for stretch detection) and gate
      the SCL divider on `i_scl_in` so slaves can hold SCL low to
      pause the master.
- [ ] **Bus-error detection.** Currently the master cannot recover from
      a stuck-low SDA (another master or a slave hung mid-byte). Add a
      bus-recovery sequence (9 SCL pulses + STOP) and a `STATUS.bus_err`
      flag.
- [ ] **`DEV_ADDR` range check.** Out-of-range `DEV_ADDR` writes
      (bits above [6:0]) are silently masked; an explicit range
      check + SLVERR on bad writes would be safer.
- [ ] **Place-and-route timing in the flow.** Add a `make pnr-ice40`
      target that runs `nextpnr-ice40` + `icetime` after
      `yosys-synth`, and a `make pnr-xilinx` target that drives Vivado
      for an `xc7` STA report.

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit
hash after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| _pending_  | _TBD_     | **Bring unit up to axim_gpio / axim_spi parity.** Renamed `axim_i2_c_master.{sv,_tb.sv,_filelist.mk}` → `axim_i2c{_master.sv,_tb.sv,_filelist.mk}` per the unit-naming convention; split the original monolithic AXI+I2C module into a clean `axim_i2c.sv` AXI-Lite slave wrapper (DEV_ADDR / WDATA / RDATA / CTRL / STATUS / IRQ register file, SLVERR on unmapped offsets) and a `axim_i2c_master.sv` controller-interface FSM with async-reset, ACK-flag capture, READ support (master MNACK + per-bit MISO capture), and open-drain SDA decomposed into `o_sda_oen` / `i_sda_in`. Added `rdl/axim_i2c.rdl` source-of-truth and `make rdl-*` PeakRDL projection targets. Added `syn/synth.ys` and `make yosys-synth` flow. Rewrote the testbench as a 13-step / 30-check directed AXI-Lite TB with an I2C bus monitor and a fake-slave responder (ACK / NACK / drive read data). README rewritten to follow the [README_STANDARD](../../../doc/README_STANDARD.md) template. | • Module name `axim_i2_c_master` had a stray underscore that broke the unit-naming convention <br>• AXI-Lite slave and I2C FSM were in a single file with no clean separation <br>• `I2C_ADDR` was a compile-time parameter, not a register — software couldn't target multiple slaves <br>• Read direction was unimplemented (FSM only ran the write path) <br>• No ACK/NACK capture or status reporting <br>• README claimed "completeness uncertain", testbench was minimal write-only check |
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
