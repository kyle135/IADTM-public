# Wishbone

**Unit path:** `iadtm_ip/units/wishbone`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

## Overview

Top-level Wishbone library. Provides a shared SystemVerilog interface (`WishBone_if`)
with a Wishbone B4 protocol checker, which the sub-unit benches attach to their buses.
Three sub-units are present: `wishbone_arbiter` (the
`wishbone_address_decoder` address-space chip-select decoder, with a legacy `wishbone_arbiter`
wrapper), `wishbone_bus_arbiter` (an N-master shared-bus arbiter, round-robin or fixed
priority), and `wishbone_generic_master` (a full Wishbone B4
pipelined master with an AXI4-Lite slave request interface and optional `LOCK_O`,
`TGA_O` and `TGC_O`).

---

## Directory Structure

```
wishbone/
├── Makefile                         — Shared-source inspection and the checker self-test
├── NO_HDL.md                        — Verification-only root marker
├── inc/wishbone_filelist.mk         — Shared interface source manifest
├── hvl/
│   ├── interfaces/
│   │   └── wish_bone_interface.sv   — Shared WishBone_if interface and B4 protocol checker
│   └── wish_bone_interface_tb.sv    — Self-test bench for the checker (not in the filelist)
├── wishbone_arbiter/                — Address-based chip-select decoder: `wishbone_address_decoder` + legacy `wishbone_arbiter` wrapper (has README + TB)
├── wishbone_bus_arbiter/            — N-master shared-bus arbiter, round-robin or fixed priority (has README + TB)
└── wishbone_generic_master/         — Wishbone B4 pipelined master, AXI4-Lite slave request IF (has README + TB)
```

---

## Shared Interface: `WishBone_if`

One Wishbone B4 bus between a master and a slave, with every signal named from the
master's side, and a protocol checker on it.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width |
| `A` | 32 | Address bus width |
| `B` | `D/8` | Byte select width |
| `TGA_W` | 3 | Address tag width |
| `TGC_W` | 3 | Cycle tag width |
| `TGD_W` | 1 | Data tag width, each direction |
| `PIPELINED` | 1 | 1: B4 pipelined mode (`STALL_I`); 0: standard mode |
| `REPORT` | 1 | 0: count checker failures without printing them |

Ports: `clk_i` (system clock), `rst_i` (synchronous reset, active-high).
The master drives `addr_o`, `dat_o`, `we_o`, `sel_o`, `stb_o`, `cyc_o`, `lock_o`, `tga_o`,
`tgc_o` and `tgd_o`; the slave drives `dat_i`, `tgd_i`, `ack_i`, `err_i`, `rty_i` and
`stall_i`. The `master`, `slave` and `monitor` modports give each side's directions.
Drive every signal, and tie the optional ones a bus does not use (`err_i`, `rty_i`,
`stall_i`, `lock_o`, the tags) to 0; a four-state simulator otherwise fails `R_KNOWN`.

### Protocol checker

Concurrent assertions, sampled at every rising `clk_i` edge. All but `R_RESET` are
disabled in a clock where `rst_i` is sampled high (`disable iff ($sampled(rst_i))`):
`RST_I` is synchronous, and a plain `disable iff (rst_i)` reads the current value, which
a bench that changes `rst_i` at the edge has already changed. Section and rule numbers refer to
[`doc/Wishbone_B4_Specification.pdf`](doc/Wishbone_B4_Specification.pdf).

| Rule | B4 | Checks |
|------|----|--------|
| `R_RESET` | RULE 3.20 | `CYC_O` and `STB_O` are low from the clock after `RST_I` is sampled high until the clock after it is sampled low. |
| `R_STB` | RULE 3.25 | `STB_O` is high only while `CYC_O` is. |
| `R_TERM` | RULE 3.45 | At most one of `ACK_I`, `ERR_I` and `RTY_I` is high. |
| `R_HOLD` | 3.1.3 | A request stays on the bus, unchanged (`ADR_O`, `WE_O`, `SEL_O`, `TGA_O`, and `DAT_O` and `TGD_O` for a write), until the slave takes it: pipelined, in a clock with `STALL_I` low; standard, in a clock with a termination. In pipelined mode `ERR_I` or `RTY_I` ends the cycle, and the request may then be withdrawn. |
| `R_RSP` | RULE 3.35, 3.50; 3.1.3.2 | A termination comes only inside a cycle. Standard: only while `STB_O` is high. Pipelined: only for a request in flight, or one the slave takes in the same clock. |
| `R_CYC_END` | 3.1.3.2 | Pipelined: `CYC_O` falls only once every request in flight has been answered, or after `ERR_I` or `RTY_I` ended the cycle and dropped the rest. |
| `R_TGC` | 2.2.3 | `TGC_O`, the cycle tag, is constant while `CYC_O` stays high. |
| `R_KNOWN` | RULE 3.60, 3.65 | No X or Z on `CYC_O`; on `STB_O` and the terminations inside a cycle; on `STALL_I` with a strobe; on the request signals with `STB_O`; and on `DAT_I` and `TGD_I` with the `ACK_I` of a read. |

A failure prints `[FAIL] <instance> <rule>: <what> @<time>` and is counted in
`n_fail[R_*]` and `n_viol`; a `final` block prints the total if it is not zero. `n_req`
and `n_rsp` count the requests the slave took and the terminations it gave, so a bench
can check that the checker saw its traffic. The pipelined checks follow the requests in
flight through a clocking block that samples the bus before each edge, as the
assertions do.

To check an existing bus, put an instance beside it and assign each signal, then fold
the counters into the bench's result:

```systemverilog
WishBone_if #(.D(D), .A(A), .B(B)) u_wb_chk (.clk_i(clk_i), .rst_i(rst_i));

assign u_wb_chk.cyc_o = cyc_o;
// ... one assign for every bus signal, 0 for the ones the bus does not have

check("B4 protocol checker saw requests and responses",
      u_wb_chk.n_req > 0 && u_wb_chk.n_rsp > 0);
check("B4 protocol checker: no violations", u_wb_chk.n_viol == 0);
```

The [`wishbone_generic_master`](wishbone_generic_master/README.md) bench checks the
master's port in every configuration, and the
[`wishbone_bus_arbiter`](wishbone_bus_arbiter/README.md) bench checks the slave port and
every master port (through its `wba_b4_mon` wrapper).

Limits:

- Verilator is two-state, so only a four-state simulator can fail `R_KNOWN`.
- In standard mode a slave that holds `ACK_I` high, as PERMISSION 3.35 allows a
  point-to-point slave without wait states, fails `R_RSP` whenever `STB_O` is low.
- In pipelined mode `ERR_I` and `RTY_I` end the cycle and drop the requests behind
  them, as `wishbone_generic_master` and the bench slave models treat them. A slave that
  goes on to answer those requests in the same cycle fails `R_RSP`.
- `LOCK_O` has no assertion: B4 constrains it only through the INTERCON's grant, which
  the `wishbone_bus_arbiter` bench checks.

### Self-test

```bash
make -C iadtm_ip/units/wishbone verilator_all
```

runs `hvl/wish_bone_interface_tb.sv` (no UVM; 57 PASS, 0 FAIL in Verilator 5.052 and, with
`make questa_all`, Questa 2021.1). One
environment drives a pipelined checker and one a standard checker clock by clock, with
`REPORT = 0`. Legal traffic must pass every rule, with the requests and responses counted
exactly: stalls, wait states, read data that changes while a read waits, combinational
and registered terminations, `ERR_I` and `RTY_I` ending a cycle (also as a new request
is offered), a new cycle tag after `CYC_O` falls, and a reset in the middle of a cycle.
Then each scenario breaks one rule (each held request field in turn for `R_HOLD`) and
must fail that rule the expected number of times and no other. `R_KNOWN` is not
exercised.

Twenty-six checker mutants are caught: dropping each held field from `R_HOLD` (and
`STB_O`), checking read data as if it were write data, losing the `ERR_I` / `RTY_I`
exception, the same-clock request, the `CYC_O` term or the standard-mode `STB_O` term of
`R_RSP`, the tracker not popping, not clearing on `ERR_I` / `RTY_I` or on reset, or
taking a request offered with a termination, the reset rule disabled in reset, checked
one clock early or without `STB_O`, `R_TERM` ignoring `ACK_I` or `RTY_I`, `R_TGC` and
`R_STB` removed, `R_CYC_END` allowing one request in flight, and the response counters
skipping `ERR_I` / `RTY_I`.

Verify the shared source manifest without invoking a simulator:

```bash
make -C iadtm_ip/units/wishbone check-sources
```

---

## Known Issues / TODO

None open. See the [issue index](../../../ISSUES.md) for Wishbone-wide work.
