# AHB Arbiter (AHB-Lite, N-Master to 1-Slave)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## 1. Scope and Purpose

This unit implements a parameterized, synthesizable AHB-Lite arbiter (`ahb_arbiter`) that multiplexes `N` master request channels into one downstream slave channel.

The arbiter is designed for CPU-cluster style front-side interconnect usage where:

- each master presents standard AHB-Lite address/control and write data signals,
- a single shared slave (or downstream decoder/interconnect) is targeted,
- fairness among simultaneously requesting masters must be guaranteed.

The implementation uses **round-robin arbitration**. Each master port acts as an AHB-Lite input stage: it accepts a transfer at once, holds it in a pending register if the slave bus is busy, and tracks which master owns the slave data phase so write data and HREADY go to the right master. `ahb_arbiter_contention_tb` passes (2026-12-08).

---

## 2. Files and Integration

### RTL

- `hdl/ahb_arbiter.sv`

### Verification

- `hvl/ahb_arbiter_contention_tb.sv`: directed contention bench (built by `make verilator_all`, `xilinx_all`, `questa_all`).
- `hvl/ahb_arbiter_tb.sv` and the UVM files under `hvl/`: not built. They check the grant policy before 2026-12-08, in which HWDATA and HREADY followed the address-phase grant, and they drive masters that drop their transfer whether or not HREADY was high.

### Build

- `Makefile`
- `inc/ahb_arbiter_filelist.mk`

Run:

```bash
make verilator_all
```

---

## 3. Architectural Model

### 3.1 Interface Abstraction

Each master `i` contributes:

- request qualifier: `m_HSEL[i] && (m_HTRANS[i] != IDLE)`
- control/address payload: `m_HWRITE[i], m_HTRANS[i], m_HSIZE[i], m_HPROT[i], m_HADDR[i]`
- write-data payload: `m_HWDATA[i]`

The arbiter outputs one selected payload toward slave port `s_*`.

### 3.2 Functional Block Diagram

```mermaid
flowchart LR
    M0[Master 0] --> ARB[Round-Robin Arbiter + Mux]
    M1[Master 1] --> ARB
    M2[Master 2] --> ARB
    MN[Master N-1] --> ARB
    ARB --> S[Shared AHB-Lite Slave]
    S --> ARB
    ARB --> R0[m_HREADY/HRDATA -> Master 0]
    ARB --> R1[m_HREADY/HRDATA -> Master 1]
    ARB --> R2[m_HREADY/HRDATA -> Master 2]
    ARB --> RN[m_HREADY/HRDATA -> Master N-1]
```

### 3.3 Round-Robin Policy

Let `last_grant` be the index of the most recently served master.

At arbitration points, the next grant is:

$$
\text{grant} = \arg\min_{k \in [1,N]} \{ \text{req}[(\text{last\_grant}+k) \bmod N] = 1 \}
$$

If no requester exists, the bus idles.

---

## 4. Timing and Protocol Behavior

### 4.1 Per-master input stage

Each master `i` has two state bits: `acc[i]` (it has an accepted transfer outstanding) and `pend[i]` (that transfer has not been issued to the slave yet), plus a pending register for address and control.

| Master state | `m_HREADY[i]` |
|---|---|
| Nothing outstanding (`acc = 0`) | 1 |
| Outstanding and pending (not yet on the slave) | 0 |
| Outstanding and in the slave data phase | `s_HREADY` |

On an edge where `m_HREADY[i] = 1`, any outstanding transfer completes, and a transfer the master presents (`HSEL` and `HTRANS` NONSEQ/SEQ) is accepted. If it is the one on the slave address bus that cycle and the slave takes it (`s_HREADY = 1`), it goes straight into the slave data phase; otherwise it is stored as pending. A master that pipelines its next address during its data phase has that address accepted on the same edge its data phase completes, as AHB-Lite requires.

### 4.2 Slave address and data phases

- **Address phase:** the granted master's pending transfer if it has one, else its live transfer. `s_HSEL` is high when either exists.
- **Data phase:** the arbiter records which master's transfer the slave accepted (`r_dp_owner`, one-hot). `s_HWDATA` comes from that master, and only that master sees `s_HREADY`. The grant may already have moved on to the next master's address phase.
- **HTRANS:** pending (replayed) transfers go out as NONSEQ. A live SEQ is passed through only when the previous slave transfer came from the same master; otherwise it becomes NONSEQ.
- **HRDATA** is broadcast to every master; only the data-phase owner sees HREADY high with valid data.

### 4.3 Arbitration

The grant moves on an edge where the slave accepts an address phase, or where the address bus is idle. Requesters are masters with a pending transfer or a live one, excluding the master just issued, searched round-robin from the master after the current grant. A master alone on the bus keeps the grant and streams back to back.

---

## 5. Correctness Invariants

1. A master has at most one accepted transfer outstanding; `pend[i]` implies `acc[i]`, and a pending master is never the data-phase owner.
2. Every transfer a master sees accepted (HREADY high while it presents a transfer) reaches the slave exactly once, in that master's order.
3. `s_HWDATA` always belongs to the transfer in the slave data phase.
4. A master's HREADY is high at the end of its data phase only when the slave's is.
5. `m_HRDATA[i]` equals `s_HRDATA` for all `i`.

---

## 6. Parameterization

- `N` : number of masters (default 4)
- `A` : address width (default 32)
- `D` : data width (default 32)

The packed vector convention is:

- `m_HTRANS[i*2 +: 2]`
- `m_HSIZE[i*3 +: 3]`
- `m_HPROT[i*4 +: 4]`
- `m_HADDR[i*A +: A]`
- `m_HWDATA[i*D +: D]`
- `m_HRDATA[i*D +: D]`

---

## 7. Verification

`hvl/ahb_arbiter_contention_tb.sv` (N = 3) runs three pipelined AHB-Lite masters at once against a word memory that inserts random wait states. Each master owns a 16-word region and runs 400 random writes and read-backs with random idle cycles. It checks that every read returns that master's last write to the word, that every word ends with its master's last write, that every master finishes, and that the slave never sees a SEQ after another master's transfer. Four phases: 0-3 wait states with idles, back to back with no waits, 0-7 wait states, and one master alone.

A cycle model of the new logic in Python passed the same kind of test for N = 1 to 4 over 1,200 random runs; the same model of the previous arbiter failed 100 of 100 two-master runs. `make verilator_all` (Verilator 5.052, 2026-12-08): 2,009 checks, 0 errors, over mixed, back-to-back, heavy-wait and single-master traffic. The `mips32_1x2` benches, which use the arbiter, pass; their dual-core contention check now also counts a cycle with both masters' transfers outstanding in the arbiter (`r_acc`), since a waiting master no longer keeps its request on its own port.

---

## 8. Complexity and Cost

Arbitration logic requires at most `N` request checks per arbitration event.

- combinational selector work: `O(N)`
- sequential state: `N` bits each for the grant, the data-phase owner and the last owner (one-hot) + request-dependent masks
- next grant: `O(N^2)` small terms, all evaluated in parallel

For small to moderate `N` (e.g., 4 to 8), this is typically timing-friendly in FPGA flows.

---

## 9. Assumptions and Limits

1. Slave-side error response (`HRESP`) is not modeled in this arbiter interface.
2. Arbitration request qualification uses non-IDLE transfer (`HTRANS != 2'b00`).
3. The arbiter is AHB-Lite oriented (single-layer, no SPLIT/RETRY mechanics).
4. Bursts are not kept together: another master's transfer can be inserted between beats, and the beat after it goes out as NONSEQ. There is no `HMASTLOCK`.
5. One transfer may be pending per master; a pending transfer waits for that master's next grant.

---

## 10. Recommended Next Academic Extensions

1. Add formal assertions (SVA):
- mutual exclusion of grant,
- grant persistence while `!s_HREADY`,
- eventual service under bounded-ready assumptions.

2. Add coverage model:
- grant transitions matrix (`i -> j`),
- all wait-state lengths exercised,
- simultaneous requester cardinalities from 1..N.

3. Add lock/burst-aware arbitration mode:
- preserve burst ownership for `SEQ` streams,
- optional lock bit support for atomic critical sections.

4. Extend protocol model with `HRESP` and error-path checking.

---

## 11. Minimal Mental Model

Think of the arbiter as:

- a **circular pointer scheduler** (fair selection),
- a **single source mux** (forward selected master payload),
- a set of **input stages** (accept at once, hold if the bus is busy),
- a **data-phase owner** (write data and ready follow the transfer in the data phase),
- and a **broadcast reader** (all masters see same `HRDATA`).

This model is sufficient to reason about both functional behavior and verification outcomes.
