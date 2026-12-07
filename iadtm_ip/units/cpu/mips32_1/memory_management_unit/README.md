# Memory Management Unit (MMU) for `mips32_1`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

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
│   └── memory_management_unit_filelist.mk     # Compilation file list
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

While the `i_erl` input (CP0 Status.ERL, set at reset) is high, kuseg also bypasses the TLB:
paddr = vaddr, uncached, with no TLB exception.

kseg0 and kseg1 bypass the TLB entirely. kseg0 is cacheable while input `i_kseg0_cacheable` is high (CP0 Config.K0 != 2, FEAT-044); kseg1 is uncached (used for MMIO and boot ROM vectors).

While input `i_user` (CP0 user mode: KSU = user, EXL and ERL clear) is high, only kuseg is reachable: any address from `0x8000_0000` up raises `addr_error` with `paddr_valid` low, ahead of the TLB (BUG-055). `mips32_1` turns it into AdEL (fetch or load) or AdES (store), and gates the data bus with `paddr_valid`, so no failed translation reaches the bus.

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
| `addr_error` | User mode (`i_user`) and a kernel address |
| `paddr_valid` | Successful translation (no exception) |
| `paddr_cacheable` | The translation is cacheable: kseg0 with `i_kseg0_cacheable`, or a mapped page with N = 0 (kseg1 and ERL-unmapped kuseg are uncached); `mips32_1` puts it on HPROT[3] |

### CP0 TLB Management Interface

TLB entries are written by the CP0 coprocessor via TLBWI (write-indexed) and TLBWR (write-random) instructions:

| Signal | Width | Description |
| ------ | ----- | ----------- |
| `tlb_we` | 1 | Write-enable pulse (one cycle only) |
| `tlb_index` | 5 | Target entry index (0–15) |
| `tlb_entry_hi` | 32 | CP0.EntryHi: `{VPN[31:12], ASID[11:6], 6'b0}` |
| `tlb_entry_lo` | 32 | CP0.EntryLo: `{PFN[31:12], N[11], D[10], V[9], G[8], 8'b0}` |
| `tlb_re` | 1 | TLBR: return entry `tlb_index` on `tlb_read_entry_hi`/`tlb_read_entry_lo` (0 for an entry never written) |
| `tlb_probe` | 1 | TLBP: compare every entry with `tlb_entry_hi`; `tlb_probe_hit` and `tlb_probe_index` |

This is the R3000 register layout (one page per entry, Index in bits 13:8 of CP0 Index,
6-bit ASID), not the MIPS32 paired-entry format; the
[4KEc map](../doc/MIPS32_1_4KEC_R3000A_MAP.md) §2.3 plans the change.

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
| TLBR (TLB read) | ✅ Implemented (`tlb_re`, read by `u_immu`'s copy) |
| TLBP (TLB probe) | ✅ Implemented (`tlb_probe`) |
| Cacheable attribute (N bit, Config.K0) | ✅ Implemented (`paddr_cacheable`) |
| User-mode address errors | ✅ Implemented (`addr_error`, BUG-055) |
| Exception dispatch (refill, invalid, modified) | ✅ Implemented in `mips32_1` and CP0 |
| PageMask (variable page sizes), paired entries | ❌ Not implemented — fixed 4 KB pages, one per entry (4KEc map step 3) |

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

The TLB exceptions reach the core: `mips32_1`'s EX-stage priority encoder raises TLBL,
TLBS and Mod from both MMUs, with the refill vector for a miss while Status.EXL is clear,
and a faulting access never reaches the bus.

The UVM tests drive translations and TLB writes; TLBR and TLBP are checked in the CP0
interrupt bench (`../coprocessor_0/hvl/coprocessor_0_interrupt_tb.sv`) and the MMU tests do not
drive them yet.

---

*It's All Digital To Me © 2018 Kyle D. Gilsdorf — CC BY 4.0*
