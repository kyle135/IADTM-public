//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_scoreboard
// Description:     Reference model and checker for the MIPS32 MMU (4KEc-format TLB,
//                  FEAT-051 step 3).
//
//   The model keeps its own copy of the TLB, written from the monitored TLB writes,
//   and works in page sizes rather than the RTL's mask bits: an entry with page shift
//   s (12 for 4 KB, 14 for 16 KB ... 28 for 256 MB) matches vaddr when
//   vaddr >> (s+1) equals its VPN2 >> (s+1) and G is set or the ASIDs are equal;
//   vaddr[s] picks the odd page; physical = (PFN << 12) with the low s bits from vaddr.
//
//   Checks:
//     MMU_TLB_WRITE  the write check (two entries would match an address) against the
//                    DUT's tlb_wdup; the model takes the entry only when the DUT did
//     MMU_TRANSLATE  paddr, paddr_valid, paddr_cacheable and the three exceptions
//                    (kseg0 cacheable, kseg1 uncached, mapped pages cacheable unless C = 2)
//     MMU_TLB_READ   EntryHi (VPN2 with the masked bits clear, ASID), EntryLo0/1 (G from
//                    the entry), PageMask; zeros for an entry never written
//     MMU_TLB_PROBE  hit and index
//---------------------------------------------------------------------------------------
`uvm_analysis_imp_decl(_mmu)

class memory_management_unit_scoreboard extends uvm_scoreboard;

    `uvm_component_utils(memory_management_unit_scoreboard)

    uvm_analysis_imp_mmu #(memory_management_unit_seq_item,
                           memory_management_unit_scoreboard) mmu_imp;

    localparam int N = 16;

    typedef struct {
        bit        valid;
        int        shift;          // page shift: 12, 14, ... 28
        bit [31:0] vpn2;           // pair base address (bits below shift+1 clear)
        bit [ 7:0] asid;
        bit        g;
        bit [19:0] pfn [2];
        bit [ 2:0] c   [2];
        bit        d   [2];
        bit        v   [2];
    } entry_t;
    entry_t tlb [N];

    int unsigned n_writes = 0, n_dups = 0, n_kseg = 0, n_hits = 0, n_misses = 0;
    int unsigned n_invalid = 0, n_modified = 0, n_reads = 0, n_probes = 0, n_errors = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mmu_imp = new("mmu_imp", this);
        foreach (tlb[i]) tlb[i].valid = 1'b0;
    endfunction

    // PageMask → page shift (12 + the number of mask bits set in [28:13])
    function int pm_shift(bit [31:0] pm);
        return 12 + $countones(pm[28:13]);
    endfunction

    function bit [31:0] pair_base(bit [31:0] va, int shift);
        return (va >> (shift + 1)) << (shift + 1);
    endfunction

    function void write_mmu(memory_management_unit_seq_item t);
        case (t.trans_type)
            MMU_TLB_WRITE: check_write(t);
            MMU_TLB_READ:  check_read(t);
            MMU_TLB_PROBE: check_probe(t);
            default:       check_translation(t);
        endcase
    endfunction

    function void error(string msg);
        `uvm_error("MMU_SB", msg)
        n_errors++;
    endfunction

    //-----------------------------------------------------------------------------------
    function void check_write(memory_management_unit_seq_item t);
        entry_t e;
        bit     exp_dup = 1'b0;
        int     idx = int'(t.wr_index);
        e.valid  = 1'b1;
        e.shift  = pm_shift(t.wr_page_mask);
        e.vpn2   = pair_base({t.wr_entry_hi[31:13], 13'd0}, e.shift);
        e.asid   = t.wr_entry_hi[7:0];
        e.g      = t.wr_entry_lo0[0] && t.wr_entry_lo1[0];
        e.pfn[0] = t.wr_entry_lo0[25:6]; e.pfn[1] = t.wr_entry_lo1[25:6];
        e.c[0]   = t.wr_entry_lo0[5:3];  e.c[1]   = t.wr_entry_lo1[5:3];
        e.d[0]   = t.wr_entry_lo0[2];    e.d[1]   = t.wr_entry_lo1[2];
        e.v[0]   = t.wr_entry_lo0[1];    e.v[1]   = t.wr_entry_lo1[1];
        for (int j = 0; j < N; j++) begin
            int s;
            if (!tlb[j].valid || (j == idx)) continue;
            s = ((tlb[j].shift > e.shift) ? tlb[j].shift : e.shift) + 1;
            if (((tlb[j].vpn2 >> s) == (e.vpn2 >> s)) && (tlb[j].g || e.g || (tlb[j].asid == e.asid)))
                exp_dup = 1'b1;
        end
        if (t.wdup !== exp_dup)
            error($sformatf("write check mismatch: exp dup=%0b act=%0b  %s", exp_dup, t.wdup, t.convert2string()));
        if (t.wdup) n_dups++;
        else begin
            tlb[idx] = e;
            n_writes++;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    function void check_translation(memory_management_unit_seq_item t);
        bit [31:0] exp_paddr = '0;
        bit        exp_valid = 1'b0, exp_cache = 1'b0;
        bit        exp_miss = 1'b0, exp_inv = 1'b0, exp_mod = 1'b0;
        case (t.vaddr[31:29])
            3'b100: begin exp_paddr = {1'b0, t.vaddr[30:0]};  exp_valid = 1'b1; exp_cache = 1'b1; n_kseg++; end
            3'b101: begin exp_paddr = {3'b000, t.vaddr[28:0]}; exp_valid = 1'b1; n_kseg++; end
            default: begin
                int hit = -1;
                for (int i = 0; i < N; i++)
                    if (tlb[i].valid && (pair_base(t.vaddr, tlb[i].shift) == tlb[i].vpn2)
                        && (tlb[i].g || (tlb[i].asid == t.asid))) begin
                        hit = i;
                        break;
                    end
                if (hit < 0) begin
                    exp_miss = 1'b1; n_misses++;
                end else begin
                    int        s   = tlb[hit].shift;
                    int        odd = t.vaddr[s];
                    bit [31:0] off = (32'd1 << s) - 32'd1;
                    if (!tlb[hit].v[odd]) begin
                        exp_inv = 1'b1; n_invalid++;
                    end else if (t.is_store && !tlb[hit].d[odd]) begin
                        exp_mod = 1'b1; n_modified++;
                    end else begin
                        exp_paddr = ({tlb[hit].pfn[odd], 12'd0} & ~off) | (t.vaddr & off);
                        exp_valid = 1'b1;
                        exp_cache = (tlb[hit].c[odd] != 3'd2);
                        n_hits++;
                    end
                end
            end
        endcase
        if ((t.paddr_valid !== exp_valid) || (exp_valid && (t.paddr !== exp_paddr))
            || (exp_valid && (t.paddr_cacheable !== exp_cache))
            || (t.tlb_miss !== exp_miss) || (t.tlb_invalid !== exp_inv) || (t.tlb_modified !== exp_mod))
            error($sformatf("translate mismatch: exp paddr=%08h valid=%0b c=%0b miss=%0b inv=%0b mod=%0b | %s",
                            exp_paddr, exp_valid, exp_cache, exp_miss, exp_inv, exp_mod, t.convert2string()));
        else
            `uvm_info("MMU_SB", $sformatf("OK  %s", t.convert2string()), UVM_HIGH)
    endfunction

    //-----------------------------------------------------------------------------------
    function void check_read(memory_management_unit_seq_item t);
        bit [31:0] hi = '0, lo0 = '0, lo1 = '0, pm = '0;
        int idx = int'(t.wr_index);
        n_reads++;
        if ((idx < N) && tlb[idx].valid) begin
            entry_t e = tlb[idx];
            hi  = {e.vpn2[31:13], 5'd0, e.asid};
            lo0 = {6'd0, e.pfn[0], e.c[0], e.d[0], e.v[0], e.g};
            lo1 = {6'd0, e.pfn[1], e.c[1], e.d[1], e.v[1], e.g};
            pm  = ((32'd1 << (e.shift + 1)) - 32'd1) & 32'h1FFF_E000;
        end
        if ((t.rd_entry_hi !== hi) || (t.rd_entry_lo0 !== lo0) || (t.rd_entry_lo1 !== lo1) || (t.rd_page_mask !== pm))
            error($sformatf("TLBR mismatch: exp hi=%08h lo0=%08h lo1=%08h pmask=%08h | %s",
                            hi, lo0, lo1, pm, t.convert2string()));
    endfunction

    //-----------------------------------------------------------------------------------
    function void check_probe(memory_management_unit_seq_item t);
        bit exp_hit = 1'b0;
        int exp_idx = 0;
        n_probes++;
        for (int i = 0; i < N; i++)
            if (tlb[i].valid && (pair_base({t.wr_entry_hi[31:13], 13'd0}, tlb[i].shift) == tlb[i].vpn2)
                && (tlb[i].g || (tlb[i].asid == t.wr_entry_hi[7:0]))) begin
                exp_hit = 1'b1;
                exp_idx = i;
            end
        if ((t.probe_hit !== exp_hit) || (exp_hit && (t.probe_index !== 5'(exp_idx))))
            error($sformatf("TLBP mismatch: exp hit=%0b idx=%0d | %s", exp_hit, exp_idx, t.convert2string()));
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("MMU_SB", $sformatf(
            "Scoreboard summary: writes=%0d refused(dup)=%0d kseg=%0d hits=%0d misses=%0d invalid=%0d modified=%0d reads=%0d probes=%0d errors=%0d",
            n_writes, n_dups, n_kseg, n_hits, n_misses, n_invalid, n_modified, n_reads, n_probes, n_errors), UVM_LOW)
        if (n_errors == 0) `uvm_info("MMU_SB", "** PASSED **", UVM_NONE)
        else               `uvm_error("MMU_SB", $sformatf("** FAILED — %0d error(s) **", n_errors))
    endfunction

endclass : memory_management_unit_scoreboard
