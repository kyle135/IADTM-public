# Ethernet

**Unit path:** `iadtm_ip/units/ethernet`

## Overview

Ethernet MAC/PHY verification unit. Based on prior audit, this directory contains HVL
(testbench) files only — no synthesisable RTL was found. This unit is a verification
environment placeholder for an Ethernet DUT that has not yet been implemented.

---

## Directory Structure

```
ethernet/
└── hvl/        — Testbench / UVM components (no hdl/ directory)
```

---

## Design State

| Layer | Status |
|-------|--------|
| RTL / HDL | **Not present** — no `hdl/` directory |
| HVL (UVM components) | Files present (completeness unknown) |

---

## Known Issues / TODO

- [ ] Create `hdl/` directory and implement an Ethernet MAC (IEEE 802.3 / GMII or MII interface).
- [ ] Audit HVL files to determine what protocol layer is targeted (100BASE-TX, Gigabit, etc.).
- [ ] Decide on target: Ethernet MAC only, MAC+PHY, or just a BFM for an external MAC IP.
- [ ] Once RTL exists, wire up the existing HVL components and run directed tests.
