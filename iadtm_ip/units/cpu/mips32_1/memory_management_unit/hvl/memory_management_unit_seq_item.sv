//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Class Name:      memory_management_unit_seq_item
// Description:     UVM sequence item for the MIPS32 MMU (4KEc-format TLB, FEAT-051
//                  step 3). One class covers four transactions:
//
//     MMU_TLB_WRITE — TLBWI/TLBWR: the entry (EntryHi, EntryLo0, EntryLo1, PageMask)
//                     is presented at wr_index; wdup is the DUT's write check, and
//                     the entry is written only when wdup = 0.
//     MMU_TRANSLATE — vaddr, is_store, asid in; paddr, paddr_valid, paddr_cacheable
//                     and the three TLB exceptions out.
//     MMU_TLB_READ  — TLBR of wr_index; the four readback words out.
//     MMU_TLB_PROBE — TLBP with wr_entry_hi; probe_hit, probe_index out.
//
//   Formats (MIPS32 Release 2):
//     EntryHi   VPN2[31:13] | 0[12:8] | ASID[7:0]
//     EntryLo   0[31:26] | PFN[25:6] | C[5:3] | D[2] | V[1] | G[0]
//     PageMask  Mask[28:13]: 0 (4 KB), 0x6000 (16 KB), 0x1E000 (64 KB) ... 0x1FFFE000 (256 MB)
//---------------------------------------------------------------------------------------
class memory_management_unit_seq_item extends uvm_sequence_item;

    // Stimulus
    rand mmu_trans_type_e trans_type;
    rand bit [ 4:0] wr_index;      // Entry to write or read (0 .. N-1)
    rand bit [31:0] wr_entry_hi;   // EntryHi (also the TLBP key)
    rand bit [31:0] wr_entry_lo0;  // EntryLo0 (even page)
    rand bit [31:0] wr_entry_lo1;  // EntryLo1 (odd page)
    rand bit [31:0] wr_page_mask;  // PageMask
    rand bit [31:0] vaddr;         // Virtual address
    rand bit        is_store;      // 0 = load, 1 = store
    rand bit [ 7:0] asid;          // Current ASID

    // Response
    bit [31:0] paddr;
    bit        paddr_valid;
    bit        paddr_cacheable;
    bit        tlb_miss;
    bit        tlb_invalid;
    bit        tlb_modified;
    bit        wdup;               // MMU_TLB_WRITE: the write check refused the entry
    bit [31:0] rd_entry_hi, rd_entry_lo0, rd_entry_lo1, rd_page_mask;  // MMU_TLB_READ
    bit        probe_hit;          // MMU_TLB_PROBE
    bit [ 4:0] probe_index;

    `uvm_object_utils_begin(memory_management_unit_seq_item)
        `uvm_field_enum (mmu_trans_type_e, trans_type, UVM_ALL_ON)
        `uvm_field_int  (wr_index,        UVM_ALL_ON)
        `uvm_field_int  (wr_entry_hi,     UVM_ALL_ON)
        `uvm_field_int  (wr_entry_lo0,    UVM_ALL_ON)
        `uvm_field_int  (wr_entry_lo1,    UVM_ALL_ON)
        `uvm_field_int  (wr_page_mask,    UVM_ALL_ON)
        `uvm_field_int  (vaddr,           UVM_ALL_ON)
        `uvm_field_int  (is_store,        UVM_ALL_ON)
        `uvm_field_int  (asid,            UVM_ALL_ON)
        `uvm_field_int  (paddr,           UVM_ALL_ON)
        `uvm_field_int  (paddr_valid,     UVM_ALL_ON)
        `uvm_field_int  (paddr_cacheable, UVM_ALL_ON)
        `uvm_field_int  (tlb_miss,        UVM_ALL_ON)
        `uvm_field_int  (tlb_invalid,     UVM_ALL_ON)
        `uvm_field_int  (tlb_modified,    UVM_ALL_ON)
        `uvm_field_int  (wdup,            UVM_ALL_ON)
        `uvm_field_int  (probe_hit,       UVM_ALL_ON)
        `uvm_field_int  (probe_index,     UVM_ALL_ON)
    `uvm_object_utils_end

    //-----------------------------------------------------------------------------------
    // Constraints
    //-----------------------------------------------------------------------------------
    constraint c_trans_type_dist {
        trans_type dist { MMU_TLB_WRITE := 25, MMU_TRANSLATE := 60,
                          MMU_TLB_READ  := 8,  MMU_TLB_PROBE := 7 };
    }
    constraint c_wr_index_range   { wr_index inside {[0:15]}; }
    constraint c_entry_hi_zero    { wr_entry_hi[12:8] == 5'd0; }
    constraint c_entry_lo_zero    { wr_entry_lo0[31:26] == 6'd0; wr_entry_lo1[31:26] == 6'd0; }
    // The nine 4KEc page sizes, mostly 4 KB
    constraint c_page_mask {
        wr_page_mask dist { 32'h0000_0000 := 60, 32'h0000_6000 := 5, 32'h0001_E000 := 5,
                            32'h0007_E000 := 5,  32'h001F_E000 := 5, 32'h007F_E000 := 5,
                            32'h01FF_E000 := 5,  32'h07FF_E000 := 5, 32'h1FFF_E000 := 5 };
    }
    constraint c_valid_dist  { wr_entry_lo0[1] dist {1 := 80, 0 := 20};
                               wr_entry_lo1[1] dist {1 := 80, 0 := 20}; }
    constraint c_dirty_dist  { wr_entry_lo0[2] dist {1 := 70, 0 := 30};
                               wr_entry_lo1[2] dist {1 := 70, 0 := 30}; }
    // G in each EntryLo (about 12% of entries get both, and so are global)
    constraint c_global_dist { wr_entry_lo0[0] dist {1'b0 := 65, 1'b1 := 35};
                               wr_entry_lo1[0] dist {1'b0 := 65, 1'b1 := 35}; }
    // Few ASIDs, so random entries and translations meet
    constraint c_asid_dist   { asid dist {[0:3] := 80, [4:255] := 20};
                               wr_entry_hi[7:0] dist {[0:3] := 80, [4:255] := 20}; }
    constraint c_vaddr_segments {
        vaddr[31:29] dist {
            3'b000 := 15, 3'b001 := 5, 3'b010 := 5, 3'b011 := 5,   // kuseg
            3'b100 := 30,                                          // kseg0
            3'b101 := 25,                                          // kseg1
            3'b110 := 8,  3'b111 := 7                              // kseg2, kseg3
        };
    }
    constraint c_is_store_dist { is_store dist { 1'b0 := 60, 1'b1 := 40 }; }

    function new(string name = "memory_management_unit_seq_item");
        super.new(name);
    endfunction

    function string convert2string();
        string s;
        case (trans_type)
            MMU_TLB_WRITE: $sformat(s, "TLB_WRITE idx=%0d hi=%08h lo0=%08h lo1=%08h pmask=%08h dup=%0b",
                                    wr_index, wr_entry_hi, wr_entry_lo0, wr_entry_lo1, wr_page_mask, wdup);
            MMU_TLB_READ:  $sformat(s, "TLB_READ idx=%0d -> hi=%08h lo0=%08h lo1=%08h pmask=%08h",
                                    wr_index, rd_entry_hi, rd_entry_lo0, rd_entry_lo1, rd_page_mask);
            MMU_TLB_PROBE: $sformat(s, "TLB_PROBE hi=%08h -> hit=%0b idx=%0d",
                                    wr_entry_hi, probe_hit, probe_index);
            default:       $sformat(s, "TRANSLATE vaddr=%08h store=%0b asid=%0d | paddr=%08h valid=%0b c=%0b miss=%0b inv=%0b mod=%0b",
                                    vaddr, is_store, asid, paddr, paddr_valid, paddr_cacheable,
                                    tlb_miss, tlb_invalid, tlb_modified);
        endcase
        return s;
    endfunction

endclass : memory_management_unit_seq_item
