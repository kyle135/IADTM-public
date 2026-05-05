
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_scoreboard
// Description:     Self-checking reference model for the MIPS32 MMU.
//
//   The scoreboard maintains a software mirror of the DUT's TLB and computes
//   the expected translation result for every observed transaction.
//
//   On every write() call (driven by the monitor's analysis port):
//
//     MMU_TLB_WRITE — update the software TLB mirror.  No DUT comparison is
//                     needed; the write is treated as ground-truth stimulus.
//
//     MMU_TRANSLATE — run the reference translation model (same logic as the
//                     DUT's always_comb blocks) and compare all five output
//                     fields against what the monitor observed on the DUT:
//                       paddr, paddr_valid, tlb_miss, tlb_invalid, tlb_modified.
//
//   Reference translation model:
//
//     Virtual address segmentation (vaddr[31:29]):
//       3'b100 → kseg0: paddr = {1'b0, vaddr[30:0]};  no TLB lookup.
//       3'b101 → kseg1: paddr = {3'b0, vaddr[28:0]};  no TLB lookup.
//       other  → TLB-mapped region:  fully-associative CAM lookup.
//
//     CAM lookup:
//       Search all 16 entries for a match where:
//         sw_vpn[i]  == vaddr[31:12]           (VPN match)
//         sw_pid[i]  == asid || sw_g[i] == 1   (ASID match or global)
//         sw_valid[i] == 1                     (entry installed)
//       If no match:  tlb_miss = 1.
//       If match with V=0: tlb_invalid = 1.
//       If match with V=1 and is_store and D=0: tlb_modified = 1.
//       Otherwise: paddr = {sw_pfn[match], vaddr[11:0]}, paddr_valid = 1.
//---------------------------------------------------------------------------------------

`uvm_analysis_imp_decl(_mmu)

class memory_management_unit_scoreboard extends uvm_scoreboard;

    `uvm_component_utils(memory_management_unit_scoreboard)

    // ── Analysis import ───────────────────────────────────────────────────────
    uvm_analysis_imp_mmu #(memory_management_unit_seq_item,
                           memory_management_unit_scoreboard) mmu_imp;

    // ── Software TLB mirror (structure-of-arrays, 16 entries) ─────────────────
    localparam int N = 16;

    bit [19:0] sw_vpn   [N];   // VPN[31:12]
    bit [ 5:0] sw_pid   [N];   // ASID[11:6]  (EntryHi[11:6])
    bit [19:0] sw_pfn   [N];   // PFN[31:12]  (EntryLo[31:12])
    bit        sw_v     [N];   // Valid bit    (EntryLo[9])
    bit        sw_d     [N];   // Dirty bit    (EntryLo[10])
    bit        sw_g     [N];   // Global bit   (EntryLo[8])
    bit        sw_valid [N];   // Entry installed (initially 0)

    // ── Statistics ────────────────────────────────────────────────────────────
    int unsigned n_tlb_writes   = 0;
    int unsigned n_kseg_trans   = 0;
    int unsigned n_tlb_hits     = 0;
    int unsigned n_tlb_misses   = 0;
    int unsigned n_tlb_invalids = 0;
    int unsigned n_tlb_modified = 0;
    int unsigned n_errors       = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mmu_imp = new("mmu_imp", this);
        for (int i = 0; i < N; i++)
            sw_valid[i] = 1'b0;
    endfunction

    // ── Main analysis function ────────────────────────────────────────────────

    function void write_mmu(memory_management_unit_seq_item t);
        if (t.trans_type == MMU_TLB_WRITE)
            update_sw_tlb(t);
        else
            check_translation(t);
    endfunction

    // ── TLB mirror update ─────────────────────────────────────────────────────

    function void update_sw_tlb(memory_management_unit_seq_item t);
        int idx = int'(t.wr_index);
        sw_vpn  [idx] = t.wr_entry_hi[31:12];
        sw_pid  [idx] = t.wr_entry_hi[11:6];
        sw_pfn  [idx] = t.wr_entry_lo[31:12];
        sw_d    [idx] = t.wr_entry_lo[10];
        sw_v    [idx] = t.wr_entry_lo[9];
        sw_g    [idx] = t.wr_entry_lo[8];
        sw_valid[idx] = 1'b1;
        n_tlb_writes++;
        `uvm_info("MMU_SB",
            $sformatf("TLB_WRITE idx=%0d VPN=0x%05h ASID=%0d PFN=0x%05h V=%0b D=%0b G=%0b",
                idx, sw_vpn[idx], sw_pid[idx], sw_pfn[idx],
                sw_v[idx], sw_d[idx], sw_g[idx]),
            UVM_HIGH)
    endfunction

    // ── Translation reference model ───────────────────────────────────────────

    function void check_translation(memory_management_unit_seq_item t);
        bit [31:0] exp_paddr;
        bit        exp_paddr_valid;
        bit        exp_tlb_miss;
        bit        exp_tlb_invalid;
        bit        exp_tlb_modified;

        // Default: all outputs deasserted.
        exp_paddr        = '0;
        exp_paddr_valid  = 1'b0;
        exp_tlb_miss     = 1'b0;
        exp_tlb_invalid  = 1'b0;
        exp_tlb_modified = 1'b0;

        case (t.vaddr[31:29])
            // ── kseg0: direct-mapped cached ──────────────────────────────────
            3'b100: begin
                exp_paddr       = {1'b0, t.vaddr[30:0]};
                exp_paddr_valid = 1'b1;
                n_kseg_trans++;
            end

            // ── kseg1: direct-mapped uncached ─────────────────────────────────
            3'b101: begin
                exp_paddr       = {3'b0, t.vaddr[28:0]};
                exp_paddr_valid = 1'b1;
                n_kseg_trans++;
            end

            // ── TLB-mapped regions ────────────────────────────────────────────
            default: begin
                int hit_idx;
                bit found;
                found   = 1'b0;
                hit_idx = 0;

                for (int i = 0; i < N; i++) begin
                    if (sw_valid[i]
                        && sw_vpn[i] == t.vaddr[31:12]
                        && (sw_g[i] || sw_pid[i] == t.asid))
                    begin
                        found   = 1'b1;
                        hit_idx = i;
                        break;
                    end
                end

                if (!found) begin
                    exp_tlb_miss = 1'b1;
                    n_tlb_misses++;
                end else if (!sw_v[hit_idx]) begin
                    exp_tlb_invalid = 1'b1;
                    n_tlb_invalids++;
                end else if (t.is_store && !sw_d[hit_idx]) begin
                    exp_tlb_modified = 1'b1;
                    n_tlb_modified++;
                end else begin
                    exp_paddr       = {sw_pfn[hit_idx], t.vaddr[11:0]};
                    exp_paddr_valid = 1'b1;
                    n_tlb_hits++;
                end
            end
        endcase

        // ── Compare expected vs. actual ───────────────────────────────────────
        compare(t, exp_paddr, exp_paddr_valid,
                exp_tlb_miss, exp_tlb_invalid, exp_tlb_modified);
    endfunction

    // ── Field-by-field comparison ─────────────────────────────────────────────

    function void compare(
        memory_management_unit_seq_item t,
        bit [31:0] exp_paddr,
        bit        exp_paddr_valid,
        bit        exp_tlb_miss,
        bit        exp_tlb_invalid,
        bit        exp_tlb_modified
    );
        bit pass = 1'b1;

        if (t.paddr_valid !== exp_paddr_valid) begin
            `uvm_error("MMU_SB",
                $sformatf("paddr_valid mismatch  vaddr=0x%08h  exp=%0b  act=%0b",
                    t.vaddr, exp_paddr_valid, t.paddr_valid))
            pass = 1'b0;
        end

        if (exp_paddr_valid && t.paddr !== exp_paddr) begin
            `uvm_error("MMU_SB",
                $sformatf("paddr mismatch  vaddr=0x%08h  exp=0x%08h  act=0x%08h",
                    t.vaddr, exp_paddr, t.paddr))
            pass = 1'b0;
        end

        if (t.tlb_miss !== exp_tlb_miss) begin
            `uvm_error("MMU_SB",
                $sformatf("tlb_miss mismatch  vaddr=0x%08h  exp=%0b  act=%0b",
                    t.vaddr, exp_tlb_miss, t.tlb_miss))
            pass = 1'b0;
        end

        if (t.tlb_invalid !== exp_tlb_invalid) begin
            `uvm_error("MMU_SB",
                $sformatf("tlb_invalid mismatch  vaddr=0x%08h  exp=%0b  act=%0b",
                    t.vaddr, exp_tlb_invalid, t.tlb_invalid))
            pass = 1'b0;
        end

        if (t.tlb_modified !== exp_tlb_modified) begin
            `uvm_error("MMU_SB",
                $sformatf("tlb_modified mismatch  vaddr=0x%08h  exp=%0b  act=%0b",
                    t.vaddr, exp_tlb_modified, t.tlb_modified))
            pass = 1'b0;
        end

        if (!pass)
            n_errors++;
        else
            `uvm_info("MMU_SB", $sformatf("OK  %s", t.convert2string()), UVM_HIGH)
    endfunction

    // ── End-of-simulation summary ─────────────────────────────────────────────

    function void report_phase(uvm_phase phase);
        `uvm_info("MMU_SB", $sformatf(
            "Scoreboard summary: writes=%0d kseg=%0d hits=%0d misses=%0d invalid=%0d modified=%0d errors=%0d",
            n_tlb_writes, n_kseg_trans, n_tlb_hits,
            n_tlb_misses, n_tlb_invalids, n_tlb_modified, n_errors),
            UVM_LOW)
        if (n_errors == 0)
            `uvm_info("MMU_SB", "** PASSED **", UVM_NONE)
        else
            `uvm_error("MMU_SB",
                $sformatf("** FAILED — %0d error(s) **", n_errors))
    endfunction

endclass : memory_management_unit_scoreboard
