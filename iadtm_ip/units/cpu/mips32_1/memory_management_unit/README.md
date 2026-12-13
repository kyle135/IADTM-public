# Memory Management Unit (MMU) for `mips32_1`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [CERN-OHL-P-2.0](../../../../../LICENSE)

---

## Overview

The `memory_management_unit` implements the MIPS32 software-managed TLB for the `mips32_1` integer CPU. It translates 32-bit virtual addresses to 32-bit physical addresses with the MIPS32 Release 2 (4KEc) TLB: 16 fully-associative dual entries, each mapping an even/odd pair of pages from 4 KB to 256 MB. It handles the three exception conditions defined by the MIPS32 architecture: TLB miss, TLB invalid, and TLB modified.

The MMU is instantiated **twice** in `mips32_1.sv`:

| Instance | Role | vaddr source | paddr destination |
| -------- | ---- | ------------ | ----------------- |
| `u_immu` | Instruction MMU | `if_program_counter` | `if_phys_pc` → `instruction_memory` |
| `u_dmmu` | Data MMU | `memory_address` | `memory_phys_address` → `data_memory` |

Both instances share the same CP0 TLB management signals (`tlb_we`, `tlb_index`, `tlb_entry_hi`, `tlb_entry_lo0`, `tlb_entry_lo1`, `tlb_page_mask`), so their TLB arrays are always written in lockstep. `u_immu` also serves TLBR, TLBP and the duplicate check (`o_tlb_wdup`).

---

## Directory Structure

```text
memory_management_unit/
├── hdl/
│   ├── memory_management_unit.sv    # RTL module (4KEc TLB)
│   └── memory_management_unit_r3000.sv  # R3000 TLB for the R3000A mode (TLB_ENABLE = 1)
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

The TLB has N = 16 fully-associative dual entries (4KEc FEAT-051 step 3). All entries are compared at once on every lookup, combinationally:

```
  Entry fields (Structure-of-Arrays layout):
  ┌──────────┬────────────────────────────────────────────────────────────┐
  │ vpn2     │ VPN2 [31:13], stored with the PageMask bits cleared        │
  │ mask     │ PageMask, packed: bit k = Mask[14+2k] (4 KB ... 256 MB)    │
  │ asid     │ ASID [7:0], compared against the current asid              │
  │ g        │ Global: EntryLo0.G AND EntryLo1.G → ASID ignored           │
  │ pfn0/1   │ PFN of the even / odd page (PA >> 12)                      │
  │ c0/1     │ Cache attribute of each page (2 = uncached)                │
  │ d0/1     │ Dirty (writable) bit of each page                          │
  │ v0/1     │ Valid bit of each page                                     │
  │ valid    │ Entry written since reset; 0 → never matches               │
  └──────────┴────────────────────────────────────────────────────────────┘
```

A hit occurs when `(vaddr[31:13] & ~ignore) == vpn2[i]` AND (`g[i]` OR `asid[i] == asid`) AND `valid[i]`, where `ignore` is the entry's PageMask spread over VPN2. The odd/even page select is `vaddr[12]` for 4 KB pages, and the next bit above the mask for larger ones (for 16 KB, `vaddr[14]`). The physical address takes the page's PFN with the bits under the mask filled from the virtual address:

```
  paddr = { (pfn & ~offset_mask) | (vaddr[31:12] & offset_mask), vaddr[11:0] }
```

**Machine Check.** On a TLBWI or TLBWR, `o_tlb_wdup` compares the entry being written (EntryHi, PageMask, the AND of the G bits) with every other valid entry: two entries overlap when their VPN2s are equal outside both masks and either is global or the ASIDs match. The entry at `tlb_index` itself is skipped, so rewriting an entry in place is allowed. When `o_tlb_wdup` is high, `mips32_1` raises a Machine Check (ExcCode 24, Status.TS) and does not write, so a lookup can never match two entries.

### Exception Outputs

At most one exception output is asserted per cycle. The interface SVA assertions enforce the one-hot constraint:

| Signal | Condition |
| ------ | --------- |
| `tlb_miss` | No matching entry found |
| `tlb_invalid` | Matching entry has V=0 |
| `tlb_modified` | Store to page with D=0 |
| `addr_error` | User mode (`i_user`) and a kernel address |
| `paddr_valid` | Successful translation (no exception) |
| `paddr_cacheable` | The translation is cacheable: kseg0 with `i_kseg0_cacheable`, or a mapped page with C != 2 (kseg1 and ERL-unmapped kuseg are uncached); `mips32_1` puts it on HPROT[3] |

### CP0 TLB Management Interface

TLB entries are written by the CP0 coprocessor via TLBWI (write-indexed) and TLBWR (write-random) instructions:

| Signal | Width | Description |
| ------ | ----- | ----------- |
| `tlb_we` | 1 | Write-enable pulse: TLBWI/TLBWR commits (`mips32_1` sends `tlb_we_commit`, which is low when the write would duplicate) |
| `tlb_index` | 5 | Entry to write or read: CP0 Index, or Random for TLBWR |
| `tlb_entry_hi` | 32 | CP0 EntryHi: `{VPN2[31:13], 5'b0, ASID[7:0]}` |
| `tlb_entry_lo0` / `tlb_entry_lo1` | 32 | CP0 EntryLo0 (even page) / EntryLo1 (odd page): `{6'b0, PFN[25:6], C[5:3], D[2], V[1], G[0]}` |
| `tlb_page_mask` | 32 | CP0 PageMask: `Mask[28:13]` (0 = 4 KB, `0x0000_6000` = 16 KB, `0x1FFF_E000` = 256 MB) |
| `o_tlb_wdup` | 1 | Writing the CP0 registers at `tlb_index` would make two entries match (Machine Check) |
| `tlb_re` | 1 | TLBR: return entry `tlb_index` on `tlb_read_entry_hi`, `tlb_read_entry_lo0`, `tlb_read_entry_lo1`, `tlb_read_page_mask` (0 for an entry never written) |
| `tlb_probe` | 1 | TLBP: compare every entry with `tlb_entry_hi`, each under its own PageMask; `tlb_probe_hit` and `tlb_probe_index` |

The R3000 single-page layout this module had before 2026-12-11 now lives in its own module,
`hdl/memory_management_unit_r3000.sv` (2026-12-12), which `mips32_1` builds only with
`R3000A = 1, TLB_ENABLE = 1` (the PS1 builds neither TLB). It holds 64 entries of one 4 KB
page, `{VPN, PID}` / `{PFN, N, D, V, G}`, and serves both the fetch and the data side
(`i_*` and `d_*` ports): each returns the physical address, the cacheable flag (N clear in a
mapped segment, else kseg0), an address error (bit 31 in user mode), a miss, an invalid
entry, `d_tlb_modified` (a store to D = 0) and `*_multi` (more than one entry matched; the
lowest index is used). The management ports are `tlb_we`, `tlb_windex`, `tlb_entry_hi`,
`tlb_entry_lo`, `tlb_rindex` (TLBR) and the probe outputs `tlb_probe_hit` and
`tlb_probe_index`. See the core README §6.7 and the
[4KEc map](../doc/MIPS32_1_4KEC_R3000A_MAP.md) §3.3.

---

## Module Parameters

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | Address bus width (bits) |
| `N` | 16 | Number of dual TLB entries (1 to 32) |

---

## Current Implementation Status

| Feature | Status |
| ------- | ------ |
| kseg0/kseg1 direct mapping | ✅ Implemented |
| TLB fully-associative lookup (CAM) | ✅ Implemented |
| tlb_miss / tlb_invalid / tlb_modified exceptions | ✅ Implemented |
| TLBWI/TLBWR CP0 write path | ✅ Implemented (via coprocessor_0) |
| Global-bit (ASID bypass) | ✅ Implemented |
| UVM verification agent | ✅ Complete (9 test classes, `mmu_all_test` by default) |
| TLBR (TLB read) | ✅ Implemented (`tlb_re`, read by `u_immu`'s copy) |
| TLBP (TLB probe) | ✅ Implemented (`tlb_probe`) |
| Cacheable attribute (C field, Config.K0) | ✅ Implemented (`paddr_cacheable`) |
| User-mode address errors | ✅ Implemented (`addr_error`, BUG-055) |
| Exception dispatch (refill, invalid, modified) | ✅ Implemented in `mips32_1` and CP0 |
| PageMask (4 KB to 256 MB), dual entries, 8-bit ASID | ✅ Implemented (4KEc map step 3, 2026-12-11) |
| Machine Check on a duplicate write | ✅ Implemented (`o_tlb_wdup`) |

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
| `mmu_page_size_test` | Every page size from 4 KB to 256 MB, even and odd pages, address bits under the mask |
| `mmu_dup_test` | Duplicate and overlapping writes (refused, `tlb_wdup`); in-place rewrites and writes in another ASID (allowed) |
| `mmu_all_test` | The default: all of the above plus TLBR and TLBP sequences, against the scoreboard's own page-size model |

The 2026-12-11 run (xsim): 346 writes, 16 refused as duplicates, 175 hits, 192 misses, 159 invalid, 43 modified, 183 TLBRs, 199 TLBPs, 0 errors, 99.0% coverage.

### Build Commands

```bash
# Xsim (Vivado 2024.2; Questa is not installed on the current host)
make xilinx_all

# Questa
make questa_all

# Clean
make clean
```

---

## Known Issues and Recommendations

The TLB exceptions reach the core: `mips32_1`'s EX-stage priority encoder raises TLBL,
TLBS and Mod from both MMUs, with the refill vector for a miss while Status.EXL is clear,
and a faulting access never reaches the bus.

The UVM tests drive translations, TLB writes, TLBR and TLBP. The core-level directed
bench `../hvl/mips32_1_tlb_tb.sv` (`make verilator_tlb_check` in the core directory) checks
the same features through real CP0 instructions and exception handlers.

---

*It's All Digital To Me © 2018 Kyle D. Gilsdorf — [CERN-OHL-P-2.0](../../../../../LICENSE)*
