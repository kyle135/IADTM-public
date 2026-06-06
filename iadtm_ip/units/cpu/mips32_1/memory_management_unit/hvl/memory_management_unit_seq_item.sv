
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Name:      memory_management_unit_seq_item
// Description:     UVM sequence item for the MIPS32 MMU verification agent.
//
//   A single transaction class covers both stimulus types:
//
//     MMU_TLB_WRITE — install a TLB entry (mirrors TLBWI/TLBWR).
//                     Drives: tlb_we, tlb_index, tlb_entry_hi, tlb_entry_lo.
//                     vaddr_valid is held low; translation outputs are ignored.
//
//     MMU_TRANSLATE — present a virtual address and capture the result.
//                     Drives: vaddr, vaddr_valid, is_store, asid.
//                     tlb_we is held low.
//                     Response fields (paddr, exceptions) are populated by the
//                     monitor and compared against the scoreboard prediction.
//
//   Field layout:
//
//     Stimulus (randomised):
//     ┌────────────────────────────────────────────────────────────────────────┐
//     │ trans_type    — MMU_TLB_WRITE or MMU_TRANSLATE                        │
//     │ wr_index[4:0] — TLB entry index  (TLB_WRITE only)                     │
//     │ wr_entry_hi   — CP0.EntryHi value (TLB_WRITE only)                    │
//     │ wr_entry_lo   — CP0.EntryLo value (TLB_WRITE only)                    │
//     │ vaddr[31:0]   — Virtual address   (TRANSLATE only)                    │
//     │ is_store      — 0=load / 1=store  (TRANSLATE only)                    │
//     │ asid[5:0]     — Current ASID      (TRANSLATE only)                    │
//     └────────────────────────────────────────────────────────────────────────┘
//
//     Response (non-random, populated by monitor):
//     ┌────────────────────────────────────────────────────────────────────────┐
//     │ paddr[31:0]  — translated physical address                            │
//     │ paddr_valid  — 1 = translation succeeded                              │
//     │ tlb_miss     — 1 = no matching TLB entry                              │
//     │ tlb_invalid  — 1 = matching entry has V=0                             │
//     │ tlb_modified — 1 = store to page with D=0                             │
//     └────────────────────────────────────────────────────────────────────────┘
//---------------------------------------------------------------------------------------
class memory_management_unit_seq_item extends uvm_sequence_item;
    //-----------------------------------------------------------------------------------
    // Randomisable stimulus fields
    //-----------------------------------------------------------------------------------
    rand mmu_trans_type_e trans_type;

    // TLB_WRITE fields
    rand bit [ 4:0] wr_index;      // Entry index to write (0 .. N-1)
    rand bit [31:0] wr_entry_hi;   // CP0.EntryHi format: VPN[31:12] + ASID[11:6]
    rand bit [31:0] wr_entry_lo;   // CP0.EntryLo format: PFN[31:12] + N[11] + D[10] + V[9] + G[8]

    // TRANSLATE fields
    rand bit [31:0] vaddr;         // Virtual address
    rand bit        is_store;      // 0 = load, 1 = store
    rand bit [ 5:0] asid;          // Address Space ID



    //-----------------------------------------------------------------------------------
    // Non-randomisable response fields (written by monitor / scoreboard)
    //-----------------------------------------------------------------------------------
    bit [31:0] paddr;
    bit        paddr_valid;
    bit        tlb_miss;
    bit        tlb_invalid;
    bit        tlb_modified;    

    `uvm_object_utils_begin(memory_management_unit_seq_item)
        `uvm_field_enum (mmu_trans_type_e, trans_type,   UVM_ALL_ON)
        `uvm_field_int  (wr_index,                       UVM_ALL_ON)
        `uvm_field_int  (wr_entry_hi,                    UVM_ALL_ON)
        `uvm_field_int  (wr_entry_lo,                    UVM_ALL_ON)
        `uvm_field_int  (vaddr,                          UVM_ALL_ON)
        `uvm_field_int  (is_store,                       UVM_ALL_ON)
        `uvm_field_int  (asid,                           UVM_ALL_ON)
        // paddr / paddr_valid / tlb_* are response fields (not declared
        // `rand`), so randomization control is not needed here. UVM 1.2 has
        // no UVM_NORAND flag — write-back is gated by the variables being
        // non-rand, not by a field-macro mask.
        `uvm_field_int  (paddr,        UVM_ALL_ON)
        `uvm_field_int  (paddr_valid,  UVM_ALL_ON)
        `uvm_field_int  (tlb_miss,     UVM_ALL_ON)
        `uvm_field_int  (tlb_invalid,  UVM_ALL_ON)
        `uvm_field_int  (tlb_modified, UVM_ALL_ON)
    `uvm_object_utils_end



    //-----------------------------------------------------------------------------------
    // Constraints
    //-----------------------------------------------------------------------------------

    // Transaction type distribution: 30% writes, 70% translates
    constraint c_trans_type_dist {
        trans_type dist {
            MMU_TLB_WRITE := 30,
            MMU_TRANSLATE := 70
        };
    }

    // TLB index must be within the 16-entry array
    constraint c_wr_index_range {
        wr_index inside {[0:15]};
    }

    // EntryHi reserved bits [5:0] must be zero
    constraint c_entry_hi_reserved {
        wr_entry_hi[5:0] == 6'b0;
    }

    // EntryLo reserved bits [7:0] must be zero
    constraint c_entry_lo_reserved {
        wr_entry_lo[7:0] == 8'b0;
    }

    // Valid bit weighted: 80% valid entries, 20% invalid (to test tlb_invalid)
    constraint c_entry_lo_valid_dist {
        wr_entry_lo[9] dist { 1'b1 := 80, 1'b0 := 20 };
    }

    // Dirty bit weighted: 70% dirty (writable), 30% clean (to test tlb_modified on stores)
    constraint c_entry_lo_dirty_dist {
        wr_entry_lo[10] dist { 1'b1 := 70, 1'b0 := 30 };
    }

    // Global bit: 10% global entries (shared across ASIDs)
    constraint c_entry_lo_global_dist {
        wr_entry_lo[8] dist { 1'b0 := 90, 1'b1 := 10 };
    }

    // Virtual address segment distribution covering all MIPS32 regions
    constraint c_vaddr_segments {
        vaddr[31:29] dist {
            3'b000 := 15,   // kuseg  (TLB-mapped, user)
            3'b001 := 5,    // kuseg  (TLB-mapped, user)
            3'b010 := 5,    // kuseg  (TLB-mapped, user)
            3'b011 := 5,    // kuseg  (TLB-mapped, user)
            3'b100 := 30,   // kseg0  (direct, cached — most kernel code lives here)
            3'b101 := 25,   // kseg1  (direct, uncached — MMIO / ROM vectors)
            3'b110 := 8,    // sseg/kseg2 (TLB-mapped, kernel)
            3'b111 := 7     // kseg3  (TLB-mapped, kernel)
        };
    }

    // is_store: 40% stores, 60% loads
    constraint c_is_store_dist {
        is_store dist { 1'b0 := 60, 1'b1 := 40 };
    }

    //-----------------------------------------------------------------------------------
    // Constructor
    //-----------------------------------------------------------------------------------
    function new(string name = "memory_management_unit_seq_item");
        super.new(name);
    endfunction

    //-----------------------------------------------------------------------------------
    // Helper: build an EntryHi word from components
    //-----------------------------------------------------------------------------------
    function bit [31:0] make_entry_hi(bit [19:0] vpn, bit [5:0] pid);
        return {vpn, pid, 6'b0};
    endfunction

    //-----------------------------------------------------------------------------------
    // Helper: build an EntryLo word from components
    //-----------------------------------------------------------------------------------
    function bit [31:0] make_entry_lo(bit [19:0] pfn, bit n, bit d, bit v, bit g);
        return {pfn, n, d, v, g, 8'b0};
    endfunction

    //-----------------------------------------------------------------------------------
    // Convert to string for logging
    //-----------------------------------------------------------------------------------
    function string convert2string();
        string s;
        if (trans_type == MMU_TLB_WRITE) begin
            $sformat(s, "TLB_WRITE idx=%0d EntryHi=0x%08h EntryLo=0x%08h (VPN=0x%05h ASID=%0d PFN=0x%05h V=%0b D=%0b G=%0b)",
                wr_index, wr_entry_hi, wr_entry_lo,
                wr_entry_hi[31:12], wr_entry_hi[11:6],
                wr_entry_lo[31:12], wr_entry_lo[9], wr_entry_lo[10], wr_entry_lo[8]);
        end else begin
            $sformat(s, "TRANSLATE vaddr=0x%08h seg=%03b is_store=%0b asid=%0d | paddr=0x%08h valid=%0b miss=%0b invalid=%0b modified=%0b",
                vaddr, vaddr[31:29], is_store, asid,
                paddr, paddr_valid, tlb_miss, tlb_invalid, tlb_modified);
        end
        return s;
    endfunction

endclass : memory_management_unit_seq_item
