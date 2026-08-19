# AHB Arbiter (AHB-Lite, N-Master to 1-Slave)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## 1. Scope and Purpose

This unit implements a parameterized, synthesizable AHB-Lite arbiter (`ahb_arbiter`) that multiplexes `N` master request channels into one downstream slave channel.

The arbiter is designed for CPU-cluster style front-side interconnect usage where:

- each master presents standard AHB-Lite address/control and write data signals,
- a single shared slave (or downstream decoder/interconnect) is targeted,
- fairness among simultaneously requesting masters must be guaranteed.

The implementation uses **round-robin arbitration** with a retained grant during wait states (`s_HREADY=0`).

---

## 2. Files and Integration

### RTL

- `hdl/ahb_arbiter.sv`

### Verification (UVM)

- `hvl/interface/src/ahb_arbiter_interface.sv`
- `hvl/ahb_arbiter_hvl_pkg.sv`
- `hvl/ahb_arbiter_tb.sv`
- `hvl/{sequence_item,sequencer,driver,monitor,predictor,score_board,agent,environment,sequence,test}/...`

### Build

- `Makefile`
- `inc/ahb_arbiter_filelist.mk`

Run:

```bash
make xilinx_all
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

### 4.1 Arbitration Update Condition

Arbitration state updates when:

- the bus is idle (`active_r=0`), or
- current transfer completes (`s_HREADY=1`).

Thus, while the slave inserts wait states (`s_HREADY=0`), grant/control ownership is held stable.

### 4.2 Address/Data Phase Handling

AHB-Lite has pipelined address/data phases. This design keeps grant stable until completion, so the selected master is consistent across the transfer window.

### 4.3 HREADY Policy per Master

For each master `i`:

- if `i` is active and currently granted: `m_HREADY[i] = s_HREADY`
- if `i` has no active request: `m_HREADY[i] = 1`
- else (requesting but not granted): `m_HREADY[i] = 0`

This policy ensures non-granted requesters stall while non-participating masters are not unnecessarily blocked.

---

## 5. Correctness Invariants

The implementation and UVM checks enforce the following invariants at transfer completion boundaries:

1. **Single-source mux correctness**
- `s_HADDR`, `s_HWRITE`, and `s_HWDATA` correspond to exactly one active master.

2. **Selected-master validity**
- selected master index is in `[0, N-1]` and belongs to active requester set.

3. **Per-master ready semantics**
- exactly one active requester can observe ready completion in a completion cycle.

4. **Read-data broadcast consistency**
- `m_HRDATA[i]` equals slave `s_HRDATA` for all `i`.

5. **Fairness (round-robin progress)**
- under persistent request conditions and finite `s_HREADY` stalls, no master is permanently starved.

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

## 7. Verification Strategy (UVM)

### 7.1 Testbench Topology

```mermaid
flowchart TB
    SEQ[Sequences] --> SQR[Sequencer]
    SQR --> DRV[Driver]
    DRV --> VIF[ahb_arbiter_interface]
    VIF --> DUT[ahb_arbiter]
    DUT --> VIF
    VIF --> MON[Monitor]
    DRV --> SB[Scoreboard expected stream]
    MON --> SB2[Scoreboard observed stream]
```

### 7.2 Sequence Classes

- `ahb_arbiter_base_sequence`
- `ahb_arbiter_fairness_sequence`
- `ahb_arbiter_backpressure_sequence`

### 7.3 Scoreboard Methodology

Property-based checking validates:

- mux/source correctness,
- grant validity,
- ready-mask policy,
- read-data broadcast policy.

This avoids brittle cycle-slip comparisons under randomized wait-state insertion.

### 7.4 Reference Smoke Result

`make xilinx_all` on this unit completes with:

- UVM errors: 0
- UVM fatals: 0
- scoreboard failures: 0

---

## 8. Complexity and Cost

Arbitration logic requires at most `N` request checks per arbitration event.

- combinational selector work: `O(N)`
- sequential state: `O(log2(N))` for grant pointers + request-dependent masks

For small to moderate `N` (e.g., 4 to 8), this is typically timing-friendly in FPGA flows.

---

## 9. Assumptions and Limits

1. Slave-side error response (`HRESP`) is not modeled in this arbiter interface.
2. Arbitration request qualification uses non-IDLE transfer (`HTRANS != 2'b00`).
3. The arbiter is AHB-Lite oriented (single-layer, no SPLIT/RETRY mechanics).
4. Bursts are not explicitly tracked as atomic lock windows here; fairness and wait-state holding are transfer-driven.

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
- a **backpressure distributor** (ready only to winner; stall requesters),
- and a **broadcast reader** (all masters see same `HRDATA`).

This model is sufficient to reason about both functional behavior and verification outcomes.
