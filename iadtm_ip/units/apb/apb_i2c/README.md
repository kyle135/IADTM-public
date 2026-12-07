# APB I2C

**Unit path:** `iadtm_ip/units/apb/apb_i2c`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB-attached I²C master peripheral: an APB register front-end wrapping the shared
`peripheral/i2c` `i2c_master` core. The RTL is complete (register map, FIFOs, SCL clock
divider) and buildable through its Makefile.

## Register Map

Byte offsets in the APB address window (`D` = 32):

| Off | Name | Bits | Description |
|-----|------|------|-------------|
| 0x00 | DEV_ADDR | [9:0] R/W | Target I²C device address (7-bit in `[6:0]`; 10-bit uses the full field). Writes with bits `[31:10]` non-zero are rejected with `PSLVERR` and the register is left unchanged. |
| 0x04 | WDATA | [7:0] W, [7:0] R | Write: pushes one byte onto the TX FIFO (only when `i_pstrb[0]` is set and the FIFO is not full). Read: mirrors the last byte written (not a FIFO pop). |
| 0x08 | RDATA | [7:0] R | Pops and returns one byte from the RX FIFO. Reading while the FIFO is empty returns `0x00` without advancing the pointer. |
| 0x0C | CTRL | [0] start (W1), [1] fifo_reset (W1), [2] recover (W1) | Bit 0 launches a transaction using the current `DEV_ADDR`/`LEN`/FIFO contents and self-clears once the core accepts it. Bit 1 resets both FIFO read/write pointers and counts. Bit 2 launches a bus-recovery sequence (9 SCL pulses + STOP). Reads report the last-written start/recover bits. |
| 0x10 | STATUS | [0] busy, [1] addr_ack, [2] data_ack, [3] bus_err, [4] tx_full, [5] tx_empty, [6] rx_full, [7] rx_empty, [8] arb_lost, [20:16] tx_count, [28:24] rx_count | Read-only transaction and FIFO status. `addr_ack`/`data_ack` are `0` = ACK, `1` = NACK, matching `i2c_master`'s polarity; a NACK stops the transaction and is held until the next `CTRL.start` (see [NACK Behavior](#nack-behavior)). |
| 0x14 | IRQ | [0] pending (W1C), [1] enable | Bit 0 is set when a transaction's `busy` falls (edge-detected); writing a `1` clears it. Bit 1 gates `o_irq` and is a plain read/write (not sticky-OR'd with prior writes). |
| 0x18 | LEN | [7:0] tx_len, [15:8] rx_len | Bytes to write / bytes to read for the next `start`. A write-then-read transaction runs TX first, then a repeated-START into RX. `tx_len=0` immediately issues a read-form address. |
| 0x1C | ADDR_CFG | [0] addr10 | `1` selects 10-bit addressing; `0` selects 7-bit addressing. |

Any other address returns `PSLVERR` on access.

### Interrupt Behavior

`o_irq` is the level-sensitive AND of `IRQ.pending` and `IRQ.enable`. `IRQ.pending` is
set by hardware on the falling edge of `STATUS.busy` (i.e. when a launched transaction
completes, successfully or not) and is cleared only by an explicit `IRQ` write with bit 0
set. Firmware should check `STATUS` (ACK/NACK/bus-error/arbitration-lost flags) after
servicing the interrupt to determine the outcome of the completed transaction.

### NACK Behavior

A slave NACK on an address byte or on a written data byte ends the transaction with
a STOP (UM10204 §3.1.6), so a transaction to an absent device clocks one address byte,
not `LEN.tx_len` or `LEN.rx_len` bytes:

- `STATUS.addr_ack = 1` after a NACKed address (the 7-bit address, either 10-bit address
  byte, or the read address after a repeated START); `STATUS.data_ack = 1` after a
  NACKed written byte. Both hold until the next `CTRL.start`, which clears them.
- A read that is NACKed pushes nothing into the RX FIFO (`STATUS.rx_count` stays 0).
- A write stops with the NACKed byte already popped, so the unsent bytes stay in the TX
  FIFO and `STATUS.tx_count` counts them; reset the FIFOs with `CTRL.fifo_reset` before
  the next transaction, or the next write sends them.
- A write-then-read that is NACKed in its write phase sends no repeated START and reads
  nothing.
- `STATUS.busy` falls and `IRQ.pending` sets as for any completed transaction.

## Verification

- HVL regression: `hvl/apb_i2c_tb.sv`. Covers reset defaults, APB register read/write,
  TX FIFO push/status-count visibility, FIFO reset via `CTRL[1]`, `PSLVERR` on an
  out-of-range `DEV_ADDR` write and on an invalid address, and `CTRL.start` self-clear.
- Protocol-level regression: a companion `i2c_slave` instance (`peripheral/i2c`) shares
  the open-drain `scl`/`sda` bus with the DUT. One directed test drives a full 2-byte
  **WRITE** to the slave (verifying `STATUS.addr_ack`/`data_ack` ACK, the bytes the slave
  actually captured, and `IRQ.pending` asserting on completion); a second drives a 2-byte
  **READ** from the slave (verifying `STATUS.rx_count` and the bytes returned through
  `RDATA` match what the slave model transmitted). This exercises the real
  START/ADDR/DATA/ACK/STOP sequence end to end through the APB register file, not just
  the register plumbing.
- NACK regression: the same bench writes 3 bytes and reads 2 bytes at an address no slave
  answers (`addr_ack = 1`, nothing popped or pushed), and writes 3 bytes to the slave with
  its ACK of the 2nd byte withheld (`data_ack = 1`, the slave captured 2 bytes, `tx_count`
  = 1); after a FIFO reset the next write completes with both ACK flags clear.
- Fast local sim: `cd iadtm_ip/units/apb/apb_i2c && make verilator_all`.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_i2c ...`

## Known Issues / TODO

No known functional issues.

## Revision History

| Date | Commit | Change |
|------|--------|--------|
| 2026-10-26 | `ad98e268` | The FIFO pointers were `clogb2(FIFO_DEPTH)` bits wide, the bits that hold the value 16 (5), not the 4 that index 16 entries, so they counted to 31: in simulation the 17th to 32nd byte through either FIFO since reset was written outside the buffer and lost. They are now `clogb2(FIFO_DEPTH - 1)` bits and wrap at `FIFO_DEPTH`; the counts are 5 bits and fill `STATUS[20:16]` and `[28:24]` exactly. The RX FIFO head is read into `w_rx_head` and the read mux is `always @(*)`, replacing the hand-written sensitivity list that kept a memory read out of XST 14.7's wildcard expansion (XST still synthesizes it). The APB lint gate is clean under Verilator 4.038, 5.048 and 5.052 (BUG-013); the bench results are unchanged. |
| 2026-10-31 | `2fc905d1` | **VER-021:** the protocol-level checks failed because of the bench, not the RTL. The register smoke test writes `ADDR_CFG = 1` to check its readback and never cleared it, so the WRITE and READ tests ran in 10-bit mode: the first address byte was the prefix `{11110, A9, A8, 0}` = `0xF0`, which the 7-bit `i2c_slave` at `0x55` does not match, so it NACKed and stayed off the bus. That accounts for all 9 failures, under Verilator 5.052 and under Icarus before it. The bench now writes `ADDR_CFG = 0` before the protocol tests: 28 of 28 pass. The RTL is unchanged. |
| 2026-10-31 | `326228e0` | **BUG-030:** `i2c_master` stops on a NACK, so a transaction to an absent device ends after the address byte, and a read from one no longer pushes `LEN.rx_len` bytes of `0xFF` into the RX FIFO. The wrapper RTL is unchanged. `STATUS.data_ack` holds a written byte's NACK, since the transaction stops there; the unsent TX bytes stay in the TX FIFO. The bench gains the NACK cases described under Verification (45 of 45 pass, from 28; against the previous core 6 fail). |

