# axim_sram

**Unit path:** `iadtm_ip/units/axim/axim_sram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4-Lite slave for a 16-bit asynchronous external SRAM with byte enables. It follows
the other `axim_*` slaves (`axim_bram`, `axim_gpio`): `i_s_axi_*` / `o_s_axi_*` ports,
AW and W captured independently, SLVERR outside the window. Each AXI beat is carried out
as one or more accesses by `sram_controller`, the registered strobe-interface controller
that used to be this unit's whole body and can still be used on its own.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052;
Vivado and Quartus synthesis; no hardware or ASIC bring-up yet)

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_sram.sv` | `axim_sram` | AXI4-Lite slave |
| `hdl/sram_controller.sv` | `sram_controller` | Registered IDLE/ACCESS SRAM controller, strobe interface |

---

## Module: `axim_sram`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | AXI address width |
| `D` | 32 | AXI data width: 16, 32 or 64 |
| `ADDR_WIDTH` | 26 | SRAM address width (16-bit words); the window is 2**(`ADDR_WIDTH`+1) bytes |
| `READ_WAIT` | 0 | Clocks added to every SRAM read, passed to `sram_controller` |
| `WRITE_SETUP` | 0 | Clocks of address and data before the write pulse |
| `WRITE_PULSE` | 1 | Clocks of write enable and byte enables |
| `WRITE_HOLD` | 0 | Clocks of address and data after the write pulse |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `i_clk`, `i_rst_n` | input | Clock; active-low asynchronous reset |
| `i_s_axi_aw*`, `i_s_axi_w*`, `o_s_axi_b*`, `i_s_axi_ar*`, `o_s_axi_r*` | mixed | AXI4-Lite slave, same names as `axim_bram` (no `AWPROT`/`ARPROT`) |
| `addr_o`, `data_io[15:0]` | output / inout | SRAM word address and data |
| `chip_enable_o`, `output_enable_o`, `write_en_o`, `lower_byte_en_o`, `upper_byte_en_o` | output | SRAM controls, **active high** |
| `addr_valid_o` | output | High during an access |
| `wait_i` | input | High lengthens the current read or write pulse by one clock |
| `clk_o` | output | Clock mirror |
| `cntl_reg_enable_o` | output | Unused, tied low |

### Behavior

- **Address map.** The window starts at address 0. Byte address *b* is SRAM word *b*/2,
  the lower byte (`data_io[7:0]`) for even *b*. A D-bit beat covers D/16 SRAM words; the
  low address bits within a beat are ignored.
- **Writes.** AW and W are captured independently; the write starts when both are held.
  Its D/16 halves are written lowest first, each half's two `WSTRB` bits driving the byte
  enables. A half with both strobes low is not accessed, so a beat with no strobes makes
  no SRAM access. B is raised when the last half has been written.
- **Reads.** The read starts when AR is held, reads all D/16 halves, and raises R.
- **One of each at a time.** `AWREADY`, `WREADY` and `ARREADY` drop when their channel is
  captured and rise again after the B or R handshake, so the master can present the
  next request while a response is pending; it waits until then. When a write and a read
  are both waiting the write goes first. A direction that has just finished cannot start
  again until its response is accepted, so the other direction always goes next and
  neither is held off.
- **Outside the window** (byte address at or beyond 2**(`ADDR_WIDTH`+1)): SLVERR, `RDATA` = 0,
  no SRAM access, memory unchanged.
- **Latency:** a read access is R = 1 + `READ_WAIT` clocks and a write access
  W = `WRITE_SETUP` + `WRITE_PULSE` + `WRITE_HOLD`. The response rises (R or W + 1) × D/16 + 2
  clocks after the last address or data handshake: 6 clocks for D = 32 with the defaults,
  8 for a read and 10 for a write with `IADTM_1000`'s 1, 1, 1, 1. Each `wait_i` clock adds one.
- **Reset** clears the captured requests and any response, and ends an access in
  progress (chip enable low, data bus released).

---

## Module: `sram_controller`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `ADDR_WIDTH` | 26 | SRAM word address width |
| `DATA_WIDTH` | 16 | SRAM data width; the byte enables cover `[7:0]` and `[15:8]` |
| `READ_WAIT` | 0 | Clocks added to every read (0 to 255) |
| `WRITE_SETUP` | 0 | Clocks of address, chip enable and data before the write pulse (0 to 255) |
| `WRITE_PULSE` | 1 | Clocks of write enable and byte enables (1 to 255) |
| `WRITE_HOLD` | 0 | Clocks of address, chip enable and data after the write pulse (0 to 255) |

### Ports

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_i`, `rst_n_i` | input | Clock; active-low asynchronous reset |
| `addr_i`, `we_i`, `data_i`, `be_i[1:0]` | input | Request: word address, write, write data, write byte enables (`be_i[0]` lower byte) |
| `go_i` | input | One-clock request, accepted while idle; ignored during an access |
| `data_o` | output | Read data, valid from the clock `done_o` is high until the next read completes |
| `done_o` | output | One-clock pulse in the clock after an access |
| SRAM pins | | As `axim_sram`, plus `clk_o` and `cntl_reg_enable_o` |

### Behavior

```
clock          0      1       2       3       4
go_i           1      0       1       0       0
cur. state     IDLE   ACCESS  IDLE    ACCESS  IDLE
wait_i         -      0       -       0       -
chip_enable_o  0      1       0       1       0
done_o         0      0       1       0       1
data_o         old    old     read 1  read 1  read 2
```

- `go_i` latches the request. Every SRAM control comes straight from a flip-flop.
- **Read:** chip enable, `output_enable_o` and both byte enables are high for
  1 + `READ_WAIT` clocks, plus one for each clock `wait_i` is sampled high; `data_io` is
  sampled on the last clock edge. `done_o` pulses in the next clock, with `data_o`
  already holding the word.
- **Write:** address, chip enable and write data are held for `WRITE_SETUP` clocks, then
  `write_en_o` and the byte enables selected by `be_i` are high for `WRITE_PULSE` clocks
  (plus one for each clock `wait_i` is high), then address, chip enable and data are held
  for `WRITE_HOLD` more clocks. Output enable stays low. With a setup and a hold clock the
  address is steady for a whole clock on each side of the write pulse, which an SRAM with
  0 ns address setup and hold (`tSA`, `tHA`) needs when its pins switch at slightly
  different times.

```
IADTM_1000 (READ_WAIT 1, WRITE_SETUP 1, WRITE_PULSE 1, WRITE_HOLD 1), one write then one read
clock          0      1      2      3      4      5      6      7
go_i           1      0      0      0      1      0      0      0
state          IDLE   SETUP  ACTIVE HOLD   IDLE   ACTIVE ACTIVE IDLE
chip_enable_o  0      1      1      1      0      1      1      0
write_en_o     0      0      1      0      0      0      0      0
output_enable  0      0      0      0      0      1      1      0
data_io        z      wdata  wdata  wdata  z      SRAM   SRAM   z
done_o         0      0      0      0      1      0      0      1
```

- The controller is idle again in the clock `done_o` is high and accepts the next
  `go_i` then, so with the defaults accesses can follow every two clocks; chip enable is
  low for at least one clock between accesses.

---

## Verification

`hvl/axim_sram_tb.sv`, run with `make verilator_all`: 314 checks (119 for
`sram_controller`, 39 for each of five `axim_sram` instances) plus per-clock monitors.
Three instances (D = 32, 16 and 64) use the default timing, one (D = 32) uses
`IADTM_1000`'s (`READ_WAIT`, `WRITE_SETUP`, `WRITE_PULSE` and `WRITE_HOLD` all 1) and one
(D = 16) uses 2, 2, 3 and 2. Their SRAM model answers a read with the inverted word until it
has been presented for `READ_WAIT` whole clocks, and a monitor checks each write's setup,
pulse and hold lengths and that the byte enables are low outside the pulse. Four single
mutants of the new timing (no read wait, no setup, no hold, a byte enable in the setup
clock) are each caught (2026-12-23, Verilator 5.052).

- **`sram_controller`**, directed, clock by clock: reset; reads and writes with and
  without wait states; every byte-enable pair; `done_o` the clock after the access with
  `data_o` valid; the word sampled is the one on the bus in the last clock; `go_i` in
  the `done_o` clock starts the next access at once; `go_i` during an access ignored;
  reads enable both bytes; clock mirror.
- **`axim_sram`** with D = 32, 16 and 64 against a 1024-word SRAM model with byte enables
  and random `wait_i`, a byte-wide reference memory, and monitors for: B and R held with
  their payload until accepted; no response without an accepted request; never output
  and write enable together; nothing enabled without chip enable; address, controls and
  write data unchanged during an access; the data bus driven during writes. Tests:
  every `WSTRB` pattern (with one SRAM access per strobed half, none otherwise); AW
  before W and W before AW; late B and R acceptance; the window's last word and
  addresses beyond it (SLVERR, no access, memory unchanged); unaligned addresses; a
  writer and a reader running at once (the read latency stays bounded); a second
  write, with its W arriving while the first write is running, and a second read
  presented while the first response is held back; 2000 to 3000 random operations
  with wait states, random strobes, channel order and delays, with the SRAM access
  count checked; reset during an access stalled by `wait_i`.

The bench was run against 26 single-change RTL mutants of the two modules (handshakes,
response holding, window decode, half and byte-lane mapping, strobe skipping, wait
states, read sampling, `done_o` timing); every one is caught. It passes with eight other
random seeds. The previous controller fails it: its `data_o` was loaded at the end of
the access, a clock after `done_o`, so a read without wait states returned the previous
word.

### Synthesis

| Tool | Part | Result |
|------|------|--------|
| Vivado 2024.2 (`make xilinx_synth`) | `xc7a35tcpg236-1` | 87 LUTs, 205 registers, no latches |
| Quartus 18.0 (`make altera_synth`) | Cyclone IV GX | 247 LEs, 205 registers |
| Yosys 0.30 generic (`synth -noabc`), `ADDR_WIDTH = 18` | — | 595 cells (`sram_controller` 71) |

---

## Known Issues / TODO

- In `iadtm_asic/IADTM_1000` (`FEAT-046`, 2026-12-22) it sits behind `axim_xbar` and
  `axim_to_axil`, and `asic_top` inverts its controls for the SRAM's active-low `CE#`,
  `OE#`, `WE#`, `LB#` and `UB#` pins. Since 2026-12-23 it runs there with `READ_WAIT`,
  `WRITE_SETUP`, `WRITE_PULSE` and `WRITE_HOLD` all 1, set for a 10 ns part
  (ISSI IS61WV25616BLL-10) at 100 MHz; `wait_i` is tied low.
- Timing is counted in whole clocks only; nothing here knows the pad or board delays.
  Check the read window (1 + `READ_WAIT` clocks against the part's `tAA` plus both pads
  and the board) and the write pulse against `tPWE` once the pads are chosen.
- One request in flight; no bursts (AXI4-Lite).

## Revision History

| Date       | Commit    | Change |
|------------|-----------|--------|
| 2026-12-23 | `ad867c6` | New parameters `READ_WAIT`, `WRITE_SETUP`, `WRITE_PULSE` and `WRITE_HOLD` in `sram_controller`, passed through `axim_sram`; the defaults keep the old one-clock timing. The SRAM controls now come straight from flip-flops. The bench adds two `axim_sram` instances with longer timing and checks the write shape (314 checks). |
| 2026-11-01 | `7659f535` | VER-018: `make librelane_prepare` passes. The Makefile sets `LIBRELANE_SLANG_OPTS := --best-effort-hierarchy` because yosys-slang cannot inline the `data_io` inout connection (yosys-slang issue #143). |
| 2026-10-24 | `0d2c86df` | Resolve FEAT-002: `axim_sram` is now an AXI4-Lite slave in the `axim_bram` style, built on the former controller body, which moves to `sram_controller`. The controller gains write byte enables (`be_i`), and `done_o` now rises the clock after the access, when `data_o` holds the read word; before, `data_o` was loaded at the end of the access, a clock after `done_o`, so a read without wait states returned the previous word. The bench is rewritten and run (233 checks; the earlier one had only been traced by hand). `iadtm_asic` instantiates the AXI4-Lite ports, tied off until Phase 3. |
| 2026-10-07 | (pending) | Replaced the combinational pass-through stub with a registered IDLE/ACCESS controller: added `rst_n_i` and `done_o`, wait-state insertion via `wait_i`, and go_i-busy rejection. Extended the regression for wait states, reset, and sequential accesses. |
