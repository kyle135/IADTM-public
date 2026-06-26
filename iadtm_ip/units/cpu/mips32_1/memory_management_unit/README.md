# Memory Management Unit (MMU) for `mips32_1`

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

## Overview

The `memory_management_unit` implements the MIPS32 software-managed TLB for the `mips32_1` integer CPU. It translates 32-bit virtual addresses to 32-bit physical addresses using a 16-entry fully-associative TLB and handles the three exception conditions defined by the MIPS32 architecture: TLB miss, TLB invalid, and TLB modified.

The MMU is instantiated **twice** in `mips32_1.sv`:

| Instance | Role | vaddr source | paddr destination |
| -------- | ---- | ------------ | ----------------- |
| `u_immu` | Instruction MMU | `if_program_counter` | `if_phys_pc` → `instruction_memory` |
| `u_dmmu` | Data MMU | `memory_address` | `memory_phys_address` → `data_memory` |

Both instances share the same CP0 TLB management signals (`tlb_we`, `tlb_index`, `tlb_entry_hi`, `tlb_entry_lo`) so their internal TLB arrays are always written in lockstep.

---

## Directory Structure

```text
memory_management_unit/
├── hdl/
│   └── memory_management_unit.sv    # RTL module
├── hvl/
│   ├── interface/
│   │   └── src/
│   │       └── memory_management_unit_if.sv   # SV interface + clocking blocks
│   ├── memory_management_unit_seq_item.sv     # UVM sequence item
│   ├── memory_management_unit_sequences.sv    # UVM sequence library
│   ├── memory_management_unit_driver.sv       # UVM driver
│   ├── memory_management_unit_monitor.sv      # UVM monitor
│   ├── memory_management_unit_scoreboard.sv   # Self-checking reference model
│   ├── memory_management_unit_coverage.sv     # Functional coverage collector
│   ├── memory_management_unit_agent.sv        # UVM agent + config
│   ├── memory_management_unit_env.sv          # UVM environment
│   ├── memory_management_unit_tests.sv        # UVM test classes
│   ├── memory_management_unit_hvl_pkg.sv      # UVM package (compilation manifest)
│   └── memory_management_unit_tb.sv           # Testbench top module
├── inc/
│   └── mmu_filelist.mk                        # Compilation file list
├── Makefile                                   # Build targets
└── README.md                                  # This file
```

---

## Architecture

### Virtual Address Segmentation

The MMU decodes the top three bits of the virtual address to determine the translation path:

```
  vaddr[31:29]  Segment      Translation
  ────────────  ───────────  ────────────────────────────────────────────
  3'b100        kseg0        Direct: paddr = {1'b0, vaddr[30:0]}
  3'b101        kseg1        Direct: paddr = {3'b0, vaddr[28:0]}
  3'b000–011    kuseg        TLB lookup
  3'b110        sseg/kseg2   TLB lookup
  3'b111        kseg3        TLB lookup
```

kseg0 and kseg1 bypass the TLB entirely. kseg0 uses the CPU cache; kseg1 is uncached (used for MMIO and boot ROM vectors).

### TLB Structure

The TLB is a 16-entry, fully-associative content-addressable memory (CAM). All 16 entries are compared simultaneously on every lookup cycle (zero-latency, combinational):

```
  Entry fields (Structure-of-Arrays layout):
  ┌────────┬──────────────────────────────────────────────────────────────┐
  │ vpn    │ Virtual Page Number [31:12] — compared against vaddr[31:12]  │
  │ pid    │ ASID [5:0]          — compared against current asid          │
  │ pfn    │ Physical Frame Number [31:12] — output on hit                │
  │ v      │ Valid bit — 0 → tlb_invalid exception                        │
  │ d      │ Dirty bit — 0+store → tlb_modified exception                 │
  │ g      │ Global bit — 1 → ASID ignored in match                       │
  │ valid  │ Entry installed — 0 → never matches                          │
  └────────┴──────────────────────────────────────────────────────────────┘
```

A hit occurs when: `vpn[i] == vaddr[31:12]` AND (`g[i] == 1` OR `pid[i] == asid`) AND `valid[i] == 1`.

### Exception Outputs

At most one exception output is asserted per cycle. The interface SVA assertions enforce the one-hot constraint:

| Signal | Condition |
| ------ | --------- |
| `tlb_miss` | No matching entry found |
| `tlb_invalid` | Matching entry has V=0 |
| `tlb_modified` | Store to page with D=0 |
| `paddr_valid` | Successful translation (no exception) |

### CP0 TLB Management Interface

TLB entries are written by the CP0 coprocessor via TLBWI (write-indexed) and TLBWR (write-random) instructions:

| Signal | Width | Description |
| ------ | ----- | ----------- |
| `tlb_we` | 1 | Write-enable pulse (one cycle only) |
| `tlb_index` | 5 | Target entry index (0–15) |
| `tlb_entry_hi` | 32 | CP0.EntryHi: `{VPN[31:12], ASID[11:6], 6'b0}` |
| `tlb_entry_lo` | 32 | CP0.EntryLo: `{PFN[31:12], N[11], D[10], V[9], G[8], 8'b0}` |

---

## Module Parameters

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | Address bus width (bits) |
| `N` | 16 | Number of TLB entries |

---

## Current Implementation Status

| Feature | Status |
| ------- | ------ |
| kseg0/kseg1 direct mapping | ✅ Implemented |
| TLB fully-associative lookup (CAM) | ✅ Implemented |
| tlb_miss / tlb_invalid / tlb_modified exceptions | ✅ Implemented |
| TLBWI/TLBWR CP0 write path | ✅ Implemented (via coprocessor_0) |
| Global-bit (ASID bypass) | ✅ Implemented |
| UVM verification agent | ✅ Complete (6 test classes) |
| TLBR (TLB read) | ❌ Not implemented |
| TLBP (TLB probe) | ❌ Not implemented |
| PageMask (variable page sizes) | ❌ Not implemented — fixed 4 KB pages only |
| Exception vector dispatch (TLB refill handler) | ❌ Requires exception infrastructure in CP0 |

---

## UVM Verification

The `memory_management_unit_hvl_pkg.sv` package contains the complete UVM environment. Run tests with `+UVM_TESTNAME`:

| Test | What it exercises |
| ---- | ----------------- |
| `mmu_tlb_load_test` | Fills all 16 TLB entries; verifies each translates correctly |
| `mmu_kseg_test` | kseg0/kseg1 direct-mapped translations (TLB bypassed) |
| `mmu_tlb_miss_test` | TLB-mapped addresses against empty TLB → `tlb_miss=1` |
| `mmu_tlb_invalid_test` | V=0 entries → `tlb_invalid=1` |
| `mmu_tlb_modified_test` | D=0 entries + stores → `tlb_modified=1`; loads → OK |
| `mmu_random_test` | 200 randomized writes and translates |

### Build Commands

```bash
# Questa (preferred)
make questa_all

# Xsim
make xilinx_all

# Clean
make clean
```

---

## Known Issues and Recommendations

### Variable-Page-Size Support Not Implemented

The MIPS32 architecture supports pages of 4 KB through 256 MB via the CP0 `PageMask` register. The current implementation uses a fixed 4 KB page size (12-bit offset). The `PageMask` field is not stored in the TLB entries, and the VPN comparison always uses `vaddr[31:12]`.

- **Recommendation:** Store `page_mask[19:0]` alongside each TLB entry. Mask both the VPN and the virtual address before comparison: `(vaddr[31:12] & ~page_mask) == (vpn[19:0] & ~page_mask)`. The PFN output must also be masked the same way.

### TLBR / TLBP Not Implemented

The MIPS32 `TLBR` (read TLB entry to CP0) and `TLBP` (probe TLB for a matching entry) instructions are not implemented. The TLB array is write-only from the software perspective.

- **Recommendation:** Add `tlb_re` and `tlb_probe` input signals to the MMU. On `tlb_re`, output the indexed entry's `hi/lo` fields back to CP0. On `tlb_probe`, output the index of the matching entry (or a "no-match" indication) to the CP0 `Index` register's `P` (probe failure) bit.

### No TLB Refill Handler Dispatch

On `tlb_miss`, the hardware asserts the exception signal but has no exception infrastructure to redirect the PC to the TLB refill vector (`0x80000000` for normal misses or `0xBFC00180` when `Status.BEV=1`). The CPU currently stalls or misbehaves on a TLB miss because the miss signal is not connected to the pipeline flush and redirect logic.

- **Recommendation:** Connect `tlb_miss`, `tlb_invalid`, and `tlb_modified` from both MMU instances to the CP0 exception controller once that is implemented. The exception controller should save EPC, set `Cause.ExcCode`, and redirect the PC to the appropriate exception vector.

---

*It's All Digital To Me © 2018 Kyle D. Gilsdorf — CC BY 4.0*

## Software Tools Installation

Install the required host tools before running this flow.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 iverilog sdcc

# If this flow uses Xilinx simulators (xvlog/xelab/xsim), add Vivado 2023.2:
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
python3 --version
iverilog -V
sdcc --version
xvlog -version || true
xelab --version || true
xsim --version || true
```
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make

# Vivado 2023.2 is required for xvlog/xelab/xsim in this CPU family flow.
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
xvlog -version
xelab --version
xsim --version
```
