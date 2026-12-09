# ahb_to_axim

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

AHB-Lite slave to AXI4-Lite master protocol bridge. Sits between an AHB-Lite
master (typically a CPU's peripheral port) and one or more AXI4-Lite slaves
(typically the `axim_*` peripheral family — `axim_gpio`, `axim_uart`,
`axim_i2c`, `axim_spi`, etc.).

The bridge is a **pure 1-to-1 protocol translator**: one AHB slave port in,
one AXI4-Lite master port out. Fanout to multiple AXI slaves is left to
external address-decode / crossbar logic (board-specific, lives in
`fpga_top.sv` or a separate `axim_*` decoder unit).

## 1. Overview

AHB-Lite is a pipelined 2-phase bus protocol (address phase, data phase);
AXI4-Lite is a 5-channel, ready/valid handshake protocol. The bridge serializes
the two:

1. AHB master presents an address-phase request (`HSEL=1`, `HTRANS[1]=1`). It is
   taken only while the bus `HREADY` input is high (the previous transfer, to any
   slave, has finished) and the bridge is ready: idle, or in the last cycle of its
   own transfer, so a pipelined master's next address phase is not lost.
2. Bridge latches `HADDR`, `HWRITE`, `HSIZE`.
3. For writes: raises `AWVALID` and `WVALID` together; each drops after its own
   handshake, so the slave may take AW and W in different cycles. `WDATA` is
   the data-phase `HWDATA`, which the master holds while `HREADY` is low. Then
   waits for `BVALID`.
4. For reads: drives `ARVALID`, waits for `ARREADY`, then waits for
   `RVALID` and latches `RDATA` onto `HRDATA`.
5. Drives `HREADYOUT=0` for the full AXI handshake duration, `HREADYOUT=1` on
   the cycle the AXI response completes — the end of the AHB data phase.

`HSIZE` drives `WSTRB`:

| HSIZE | Beat size | WSTRB pattern (from HADDR[1:0]) |
|-------|-----------|---------------------------------|
| `3'd0` | byte      | one bit set at `[HADDR[1:0]]` |
| `3'd1` | halfword  | two bits set at `[{HADDR[1],1'b0}+:2]` |
| `3'd2` | word      | all `D/8` bits set |

An AXI `SLVERR` or `DECERR` (`BRESP`/`RRESP[1]` set) becomes the two-cycle AHB
ERROR response: `HRESP=1` with `HREADYOUT=0`, then `HRESP=1` with `HREADYOUT=1`.
`OKAY` and `EXOKAY` complete as OKAY. A master may present its next address phase
in the second ERROR cycle, and the bridge takes it.

## 2. HDL Files

| File | Description |
|------|-------------|
| `hdl/ahb_to_axim.sv` | Top-level module: AHB slave FSM + AXI master FSM |

No sub-modules; the bridge is small enough to be a single file.

## 3. Parameters

| Name | Default | Description |
|------|---------|-------------|
| `A`  | 32 | Address width (AHB and AXI — must match) |
| `D`  | 32 | Data width (AHB and AXI — AXI4-Lite supports 32 or 64) |

## 4. Port Map

### 4.1 Clocks and Resets

| Port  | Dir | Width | Description |
|-------|-----|-------|-------------|
| `clk`  | in  | 1 | System clock |
| `rst_n` | in  | 1 | Active-low asynchronous reset |

### 4.2 AHB-Lite Slave Port

| Port      | Dir | Width | Description |
|-----------|-----|-------|-------------|
| `HSEL`    | in  | 1 | AHB slave select |
| `HWRITE`  | in  | 1 | 1 = write, 0 = read |
| `HTRANS`  | in  | 2 | 00=IDLE 01=BUSY 10=NONSEQ 11=SEQ |
| `HSIZE`   | in  | 3 | 0=byte 1=halfword 2=word |
| `HADDR`   | in  | A | Byte address |
| `HWDATA`  | in  | D | Write data (sampled during data phase) |
| `HREADY`  | in  | 1 | Bus HREADY: 1 = the previous transfer has finished (the selected slave's `HREADYOUT`) |
| `HRDATA`  | out | D | Read data (valid on the cycle `HREADYOUT` rises for a read) |
| `HREADYOUT` | out | 1 | 1 = this slave's transfer completes this cycle |
| `HRESP`   | out | 1 | 1 = ERROR (two-cycle response from an AXI `SLVERR`/`DECERR`) |

### 4.3 AXI4-Lite Master Port

Standard 5-channel AXI4-Lite. See `hdl/ahb_to_axim.sv` for the full
declaration; no protocol deviations.

## 5. Protocol Behavior

### 5.1 Write

```
cycle:        0       1       2       3       4
AHB:        addr    data    data    data    ready
HREADYOUT:    1       0       0       0       1
AXI AW/W:    --     valid   ready   --      --     (AW and W may complete in different cycles)
AXI B:       --      --      --     valid   ready
```

### 5.2 Read

```
cycle:        0       1       2       3
AHB:        addr    data    data    ready
HREADYOUT:    1       0       0       1
AXI AR:      --     valid   ready   --
AXI R:       --      --     valid   ready
HRDATA:      --      --      --     RDATA
```

### 5.3 Error

```
cycle:        n       n+1     n+2
AXI B or R:  valid   --      --      (BRESP/RRESP = SLVERR or DECERR)
HRESP:        1       1       0
HREADYOUT:    0       1       1      (next address phase may be taken in n+1)
```

### 5.4 Reset

`rst_n=0` returns the FSM to `S_IDLE` and clears the latched
address/write/size registers and `HRDATA` latch. All AXI VALIDs go low,
all READYs default to low.

## 6. Verification

### 6.1 Files

| File | Description |
|------|-------------|
| `hvl/ahb_to_axim_tb.sv` | Directed testbench: writes, reads, stalls, pipelining, errors |

### 6.2 Test Cases

| ID | Description |
|----|-------------|
| T1 | Reset — verify HREADY=1 after reset, no AXI activity |
| T2 | AHB word write — verify AWVALID/WVALID, BREADY, HREADY pulse |
| T3 | AHB word read — verify ARVALID, RREADY, HRDATA matches RDATA |
| T4 | Byte write — verify WSTRB has only one bit set per HADDR[1:0] |
| T5 | Halfword write — verify WSTRB has two bits set per HADDR[1] |
| T6 | Back-to-back writes — verify second transaction follows the first |
| T7 | W accepted two cycles after AW — exactly one AW and one W handshake, correct address and data |
| T8 | Write presented while the bus `HREADY` is low (another slave's stalled data phase) — no AXI activity until `HREADY` rises, then one write with the data-phase `HWDATA` |
| T9 | Pipelined master: six reads and writes, each address phase in the cycle the previous transfer completes — all six reach AXI in order with the right data |
| T10 | `SLVERR` on B — two-cycle ERROR; the pipelined write behind it completes OKAY |
| T11 | `DECERR` on R — two-cycle ERROR; `EXOKAY` on the next read completes as OKAY with its data |

### 6.3 How to Run

```bash
cd iadtm_ip/units/ahb/ahb_to_axim
make verilator_all  # Verilator
make questa_all     # Questa
make xilinx_all     # Vivado xsim
```

## 7. Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-12-08 | `0ec31b8b` | Kyle D. Gilsdorf | New `HREADY` input (an address phase is taken only while the bus HREADY is high, so a request made during another slave's stalled data phase waits); `HREADY` output renamed `HREADYOUT`; new `HRESP` with the two-cycle ERROR response for AXI `SLVERR`/`DECERR`; the next address phase is taken in the cycle a transfer completes (it was taken only from idle, so a pipelined master's next transfer was lost). Bench: stray `end` after the AXI responder removed (it did not compile), new T8-T11 with a pipelined master, ends with `$fatal` on a failure. `make verilator_all` passes, 32 checks (2026-12-08). |
| 2026-12-08 | `d0350930` | Kyle D. Gilsdorf | AW and W finish on their own handshakes (a slave taking AW first no longer gets a second AW); WDATA is the data-phase HWDATA, valid from the first WVALID cycle (it was a register loaded in that same cycle, so an immediate W handshake took the previous write's data). Bench: responder accepts AW and W separately, holds HWDATA through the data phase, new T7. T7 passes in `make verilator_all` (2026-12-08). |
| 2026-05-21 | `24d395dd` | Kyle D. Gilsdorf | Initial: AHB-Lite slave / AXI4-Lite master bridge for EP4CE6 board peripheral subsystem |
