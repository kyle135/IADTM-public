# Two-Stage Synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/Synchronizer/two_stage_synchronizer`

## Overview

A parameterised two-stage synchronizer for safely crossing combinational data signals from an
asynchronous or different-clock-domain source into a destination clock domain. Uses two back-to-back
flip-flops clocked by the destination clock to suppress metastability.

**Note:** The module has no source clock input — the input data `sdat` is treated as a
combinational (asynchronous) signal captured directly by the destination clock domain.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/two_stage_synchronizer.sv` | `two_stage_synchronizer` | **Complete** |

---

## Module: `two_stage_synchronizer`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 32 | Data bus width in bits |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `sdat` | input | `N` | Asynchronous source data |
| `dclk` | input | 1 | Destination domain clock (rising-edge triggered) |
| `ddat` | output | `N` | Synchronised destination data |

### Internal Structure

```
sdat ──┬──> din_r2 ──[posedge dclk]──> din_r1 ──[posedge dclk]──> ddat
       │                                               ↑
       │                                        (2-cycle latency)
```

Both `din_r2` and `din_r1` update on every rising edge of `dclk`.
The output `ddat` is combinationally assigned from `din_r1`, so it updates immediately after the
second rising edge.

**Latency:** 2 destination clock cycles.

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/two_stage_synchronizer_tb.sv` | **Complete** | Directed testbench; tests all-zeros, all-ones, walking bits, alternating patterns, rapid toggle, and stability |

Testbench covers:
- All-zero and all-one patterns
- Walking-one (LSB and MSB)
- Alternating `0xAAAA_AAAA` / `0x5555_5555` patterns
- Rapid consecutive inputs (verifies 2-cycle latency holds)
- Stability check (output holds after sdat remains constant)

---

## Known Issues / TODO

- [ ] No synchronous or asynchronous reset — flip-flops initialise to X in simulation. Consider adding an optional reset parameter. *(Note: the private copy bundled inside `fifo_asynchronous/hdl/` has been updated with an `i_drst_n` active-low async reset; this standalone module remains open.)*
- [ ] For multi-bit data, this synchronizer only suppresses metastability on individual bits independently; it does **not** guarantee bus coherency across bits when multiple bits transition simultaneously. For multi-bit CDC, consider grey-coding or a handshake synchronizer.
- [ ] Add an include filelist (`inc/two_stage_synchronizer.f`).
