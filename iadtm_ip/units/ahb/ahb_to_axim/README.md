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

AHB-Lite is a 2-phase, non-pipelined bus protocol; AXI4-Lite is a 5-channel,
ready/valid handshake protocol. The bridge serializes the two:

1. AHB master presents an address-phase request (`HSEL=1`, `HTRANS[1]=1`).
2. Bridge latches `HADDR`, `HWRITE`, `HSIZE`.
3. For writes: raises `AWVALID` and `WVALID` together; each drops after its own
   handshake, so the slave may take AW and W in different cycles. `WDATA` is
   the data-phase `HWDATA`, which the master holds while `HREADY` is low. Then
   waits for `BVALID`.
4. For reads: drives `ARVALID`, waits for `ARREADY`, then waits for
   `RVALID` and latches `RDATA` onto `HRDATA`.
5. Drives `HREADY=0` for the full AXI handshake duration, `HREADY=1` on
   the cycle the AXI response completes — the AHB master's data phase.

`HSIZE` drives `WSTRB`:

| HSIZE | Beat size | WSTRB pattern (from HADDR[1:0]) |
|-------|-----------|---------------------------------|
| `3'd0` | byte      | one bit set at `[HADDR[1:0]]` |
| `3'd1` | halfword  | two bits set at `[{HADDR[1],1'b0}+:2]` |
| `3'd2` | word      | all `D/8` bits set |

AHB `HRESP` is not exposed by the upstream CPU port, so AXI `BRESP`/`RRESP`
error responses currently complete the transfer normally without raising
any AHB-side error.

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
| `HRDATA`  | out | D | Read data (valid on cycle HREADY rises for a read) |
| `HREADY`  | out | 1 | 1 = transfer complete this cycle |

### 4.3 AXI4-Lite Master Port

Standard 5-channel AXI4-Lite. See `hdl/ahb_to_axim.sv` for the full
declaration; no protocol deviations.

## 5. Protocol Behavior

### 5.1 Write

```
cycle:        0       1       2       3       4
AHB:        addr    data    data    data    ready
HREADY:       1       0       0       0       1
AXI AW/W:    --     valid   ready   --      --     (AW and W may complete in different cycles)
AXI B:       --      --      --     valid   ready
```

### 5.2 Read

```
cycle:        0       1       2       3
AHB:        addr    data    data    ready
HREADY:       1       0       0       1
AXI AR:      --     valid   ready   --
AXI R:       --      --     valid   ready
HRDATA:      --      --      --     RDATA
```

### 5.3 Reset

`rst_n=0` returns the FSM to `S_IDLE` and clears the latched
address/write/size registers and `HRDATA` latch. All AXI VALIDs go low,
all READYs default to low.

## 6. Verification

### 6.1 Files

| File | Description |
|------|-------------|
| `hvl/ahb_to_axim_tb.sv` | Directed testbench: smoke writes + reads |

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
| 2026-12-08 | _pending_ | Kyle D. Gilsdorf | AW and W finish on their own handshakes (a slave taking AW first no longer gets a second AW); WDATA is the data-phase HWDATA, valid from the first WVALID cycle (it was a register loaded in that same cycle, so an immediate W handshake took the previous write's data). Bench: responder accepts AW and W separately, holds HWDATA through the data phase, new T7. Not yet simulated (`VER-063`). |
| 2026-05-21 | _pending_ | Kyle D. Gilsdorf | Initial: AHB-Lite slave / AXI4-Lite master bridge for EP4CE6 board peripheral subsystem |
