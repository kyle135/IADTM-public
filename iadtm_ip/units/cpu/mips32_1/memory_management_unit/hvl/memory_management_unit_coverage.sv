
//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_coverage
// Description:     Functional coverage collector for the MIPS32 MMU.
//
//   Subscribes to the monitor's analysis port.  On every transaction the
//   covergroup cg_mmu is sampled.
//
//   Coverage goals:
//
//     cp_trans_type     — TLB writes AND translates both exercised
//     cp_segment        — all 8 virtual address segments covered
//     cp_op             — loads and stores both covered (TRANSLATE only)
//     cp_result         — all four result outcomes covered:
//                           paddr_valid / tlb_miss / tlb_invalid / tlb_modified
//     cp_tlb_index      — all 16 TLB indices written at least once
//     cp_asid           — at least 4 distinct ASID values used
//     cp_global         — global bit set and clear (EntryLo[8])
//     cx_op_x_result    — cross: load/store × result outcome (8 bins)
//     cx_seg_x_result   — cross: TLB-mapped segments × tlb_miss/hit
//---------------------------------------------------------------------------------------
class memory_management_unit_coverage
    extends uvm_subscriber #(memory_management_unit_seq_item);

    `uvm_component_utils(memory_management_unit_coverage)

    // ── Sampling variables ────────────────────────────────────────────────────
    memory_management_unit_seq_item item_q;

    // Four-value enum for the observed translation result.
    typedef enum bit [1:0] {
        RESULT_OK       = 2'b00,
        RESULT_MISS     = 2'b01,
        RESULT_INVALID  = 2'b10,
        RESULT_MODIFIED = 2'b11
    } mmu_result_e;

    mmu_result_e result_q;

    covergroup cg_mmu;

        // Transaction type: writes and translates.
        cp_trans_type: coverpoint item_q.trans_type {
            bins tlb_write = {MMU_TLB_WRITE};
            bins translate = {MMU_TRANSLATE};
            bins tlb_read  = {MMU_TLB_READ};
            bins tlb_probe = {MMU_TLB_PROBE};
        }

        // Virtual address segment (top 3 bits of vaddr) — TRANSLATE only.
        cp_segment: coverpoint item_q.vaddr[31:29]
            iff (item_q.trans_type == MMU_TRANSLATE) {
            bins kuseg_lo = {3'b000, 3'b001, 3'b010, 3'b011};
            bins kseg0    = {3'b100};
            bins kseg1    = {3'b101};
            bins sseg     = {3'b110};
            bins kseg3    = {3'b111};
        }

        // Load vs. store — TRANSLATE only.
        cp_op: coverpoint item_q.is_store
            iff (item_q.trans_type == MMU_TRANSLATE) {
            bins load  = {1'b0};
            bins store = {1'b1};
        }

        // Translation result — TRANSLATE only.
        cp_result: coverpoint result_q
            iff (item_q.trans_type == MMU_TRANSLATE) {
            bins ok       = {RESULT_OK};
            bins miss     = {RESULT_MISS};
            bins invalid  = {RESULT_INVALID};
            bins modified = {RESULT_MODIFIED};
        }

        // All 16 TLB write indices exercised — TLB_WRITE only.
        cp_tlb_index: coverpoint item_q.wr_index
            iff (item_q.trans_type == MMU_TLB_WRITE) {
            bins idx[] = {[0:15]};
        }

        // Global bit set and clear — TLB_WRITE only.
        cp_global: coverpoint (item_q.wr_entry_lo0[0] && item_q.wr_entry_lo1[0])
            iff (item_q.trans_type == MMU_TLB_WRITE) {
            bins non_global = {1'b0};
            bins global_bit = {1'b1};
        }
        // 4KEc TLB (FEAT-051 step 3): page sizes, the write check, TLBR/TLBP
        cp_page_size: coverpoint $countones(item_q.wr_page_mask[28:13])
            iff (item_q.trans_type == MMU_TLB_WRITE) {
            bins size_4k   = {0};  bins size_16k  = {2};  bins size_64k  = {4};
            bins size_256k = {6};  bins size_1m   = {8};  bins size_4m   = {10};
            bins size_16m  = {12}; bins size_64m  = {14}; bins size_256m = {16};
        }
        cp_wdup: coverpoint item_q.wdup
            iff (item_q.trans_type == MMU_TLB_WRITE) {
            bins written = {1'b0};
            bins refused = {1'b1};
        }
        cp_cacheable: coverpoint item_q.paddr_cacheable
            iff ((item_q.trans_type == MMU_TRANSLATE) && item_q.paddr_valid) {
            bins uncached  = {1'b0};
            bins cacheable = {1'b1};
        }
        cp_probe: coverpoint item_q.probe_hit
            iff (item_q.trans_type == MMU_TLB_PROBE) {
            bins miss = {1'b0};
            bins hit  = {1'b1};
        }
        cx_op_x_result: cross cp_op, cp_result;

        // Cross: kseg segments × miss-vs-hit — 4 bins.
`ifdef VERILATOR
        // NOTE: covergroup crosses are ignored under this tool, which also rejects
        // bins-with guards; model the cross without ignore_bins in that flow only.
        cx_seg_x_result: cross cp_segment, cp_result;
`else
        cx_seg_x_result: cross cp_segment, cp_result {
            // Direct-mapped segments can only produce RESULT_OK. binsof() names the
            // segment bins directly (xvlog rejects a cross that refers to itself).
            ignore_bins kseg0_non_ok = binsof(cp_segment.kseg0) && !binsof(cp_result.ok);
            ignore_bins kseg1_non_ok = binsof(cp_segment.kseg1) && !binsof(cp_result.ok);
        }
`endif

    endgroup : cg_mmu

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_mmu = new();
    endfunction

    // Called by the uvm_subscriber base class when a transaction arrives.
    function void write(memory_management_unit_seq_item t);
        item_q = t;

        if (t.trans_type == MMU_TRANSLATE) begin
            if      (t.paddr_valid)   result_q = RESULT_OK;
            else if (t.tlb_miss)      result_q = RESULT_MISS;
            else if (t.tlb_invalid)   result_q = RESULT_INVALID;
            else                      result_q = RESULT_MODIFIED;
        end

        cg_mmu.sample();
    endfunction

    function void report_phase(uvm_phase phase);
`ifdef VERILATOR
        // $get_coverage() is unsupported in Verilator; covergroups are not modeled.
        `uvm_info("MMU_COV",
            "MMU functional coverage: (covergroups not modeled under Verilator)",
            UVM_LOW)
`else
        `uvm_info("MMU_COV",
            $sformatf("MMU functional coverage: %.1f%%", $get_coverage()),
            UVM_LOW)
`endif
    endfunction

endclass : memory_management_unit_coverage
