
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Class Names:     mmu_base_seq, mmu_tlb_load_seq, mmu_kseg_translate_seq,
//                  mmu_tlb_miss_seq, mmu_tlb_invalid_seq, mmu_tlb_modified_seq,
//                  mmu_random_seq
// Description:     UVM sequence library for the MIPS32 MMU verification agent.
//
//   Sequence hierarchy:
//
//     mmu_base_seq            — base class; provides do_tlb_write() and do_translate()
//       mmu_tlb_load_seq      — fills the TLB with N directed entries then verifies
//                               each can be translated back
//       mmu_kseg_translate_seq— exercises kseg0/kseg1 direct-mapped regions only
//       mmu_tlb_miss_seq      — drives virtual addresses against an empty TLB to
//                               force tlb_miss on every request
//       mmu_tlb_invalid_seq   — loads V=0 entries then translates them to force
//                               tlb_invalid
//       mmu_tlb_modified_seq  — loads D=0 entries then issues stores to force
//                               tlb_modified
//       mmu_random_seq        — fully-random mix of writes and translates
//
//   All sequences target the single mmu_sequencer inside mmu_agent.
//---------------------------------------------------------------------------------------

// ─────────────────────────────────────────────────────────────────────────────
// mmu_base_seq — convenience base class.
//
// do_tlb_write()  — installs one TLB entry at a given index.
// do_translate()  — presents a virtual address and returns the completed item.
// do_random()     — sends one fully-randomized transaction.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_base_seq extends uvm_sequence #(memory_management_unit_seq_item);

    `uvm_object_utils(mmu_base_seq)

    function new(string name = "mmu_base_seq");
        super.new(name);
    endfunction

    // Install one TLB entry: index, EntryHi (VPN+ASID), EntryLo (PFN+V+D+G).
    task do_tlb_write(
        input bit [4:0]  idx,
        input bit [31:0] entry_hi,
        input bit [31:0] entry_lo
    );
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize() with {
            trans_type   == MMU_TLB_WRITE;
            wr_index     == idx;
            wr_entry_hi  == entry_hi;
            wr_entry_lo  == entry_lo;
        })
            `uvm_fatal("SEQ", "mmu_base_seq: randomization failed in do_tlb_write")
        finish_item(item);
    endtask

    // Present a virtual address; returns the filled-in item (paddr/exceptions set
    // by the monitor before item_done() is called in the driver).
    task do_translate(
        input  bit [31:0]                       vaddr,
        input  bit                              is_store,
        input  bit [5:0]                        asid,
        output memory_management_unit_seq_item  item_out
    );
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize() with {
            trans_type == MMU_TRANSLATE;
            vaddr      == local::vaddr;
            is_store   == local::is_store;
            asid       == local::asid;
        })
            `uvm_fatal("SEQ", "mmu_base_seq: randomization failed in do_translate")
        finish_item(item);
        item_out = item;
    endtask

    // Fully-randomized single transaction.
    task do_random();
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize())
            `uvm_fatal("SEQ", "mmu_base_seq: randomization failed in do_random")
        finish_item(item);
    endtask

endclass : mmu_base_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_load_seq
//
// Fills all 16 TLB entries with valid, non-global entries, then translates
// each VPN back through the TLB and verifies the result is a hit.
//
// Scenario:
//   Phase 1: write entries 0..15 with distinct VPNs, same ASID (6'd5),
//            V=1, D=1, G=0.
//   Phase 2: translate each VPN → expect paddr_valid=1, no exception.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_load_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_tlb_load_seq)

    // Number of entries to write/verify (up to 16).
    int unsigned n_entries = 16;

    function new(string name = "mmu_tlb_load_seq");
        super.new(name);
    endfunction

    task body();
        memory_management_unit_seq_item rsp;

        for (int i = 0; i < n_entries; i++) begin
            bit [19:0] vpn = 20'h1_0000 + 20'(i);   // distinct VPNs above kseg boundary
            bit [19:0] pfn = 20'h2_0000 + 20'(i);
            bit [5:0]  pid = 6'd5;

            // Load entry: V=1, D=1, G=0, reserved=0
            do_tlb_write(
                5'(i),
                {vpn, pid, 6'b0},        // EntryHi
                {pfn, 1'b0, 1'b1, 1'b1, 1'b0, 8'b0}  // EntryLo: N=0 D=1 V=1 G=0
            );

            // Translate the corresponding vaddr (kuseg range)
            do_translate(
                {vpn, 12'h000},          // vaddr = VPN + zero page offset
                1'b0,                    // load
                pid,
                rsp
            );
        end
    endtask

endclass : mmu_tlb_load_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_kseg_translate_seq
//
// Exercises the two direct-mapped kernel segments that bypass the TLB:
//   kseg0  (0x8000_0000 – 0x9FFF_FFFF) → strip top bit
//   kseg1  (0xA000_0000 – 0xBFFF_FFFF) → strip top three bits
//
// The TLB is left empty so any TLB-mapped address would produce tlb_miss.
// These addresses must NOT produce tlb_miss.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_kseg_translate_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_kseg_translate_seq)

    int unsigned n_per_segment = 8;

    function new(string name = "mmu_kseg_translate_seq");
        super.new(name);
    endfunction

    task body();
        memory_management_unit_seq_item rsp;

        // kseg0 addresses
        for (int i = 0; i < n_per_segment; i++) begin
            bit [31:0] va = 32'h8000_0000 + 32'(i) * 32'h0010_0000;
            do_translate(va, 1'b0, 6'd0, rsp);
        end

        // kseg1 addresses
        for (int i = 0; i < n_per_segment; i++) begin
            bit [31:0] va = 32'hA000_0000 + 32'(i) * 32'h0010_0000;
            do_translate(va, 1'b0, 6'd0, rsp);
        end
    endtask

endclass : mmu_kseg_translate_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_miss_seq
//
// Presents kuseg/kseg2/kseg3 virtual addresses against an empty TLB.
// Every translation must produce tlb_miss=1, paddr_valid=0.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_miss_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_tlb_miss_seq)

    int unsigned n_transactions = 16;

    function new(string name = "mmu_tlb_miss_seq");
        super.new(name);
    endfunction

    task body();
        memory_management_unit_seq_item item;

        repeat (n_transactions) begin
            item = memory_management_unit_seq_item::type_id::create("item");
            start_item(item);
            if (!item.randomize() with {
                trans_type    == MMU_TRANSLATE;
                // Force TLB-mapped region: not kseg0 or kseg1
                vaddr[31:29]  inside {3'b000, 3'b001, 3'b010, 3'b011, 3'b110, 3'b111};
            })
                `uvm_fatal("SEQ", "mmu_tlb_miss_seq: randomization failed")
            finish_item(item);
        end
    endtask

endclass : mmu_tlb_miss_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_invalid_seq
//
// Loads V=0 entries (invalid) then translates them.
// Every translation must produce tlb_invalid=1, paddr_valid=0.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_invalid_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_tlb_invalid_seq)

    int unsigned n_entries = 4;

    function new(string name = "mmu_tlb_invalid_seq");
        super.new(name);
    endfunction

    task body();
        memory_management_unit_seq_item rsp;
        bit [5:0] pid = 6'd7;

        for (int i = 0; i < n_entries; i++) begin
            bit [19:0] vpn = 20'h0_1000 + 20'(i);
            bit [19:0] pfn = 20'h0_2000 + 20'(i);

            // Write V=0 (invalid) entry
            do_tlb_write(
                5'(i),
                {vpn, pid, 6'b0},
                {pfn, 1'b0, 1'b1, 1'b0, 1'b0, 8'b0}  // D=1 V=0 G=0
            );

            // Translate — expect tlb_invalid
            do_translate({vpn, 12'h0}, 1'b0, pid, rsp);
        end
    endtask

endclass : mmu_tlb_invalid_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_tlb_modified_seq
//
// Loads D=0 (clean/read-only) entries then issues stores to them.
// Every store must produce tlb_modified=1, paddr_valid=0.
// A subsequent load to the same address must succeed.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_tlb_modified_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_tlb_modified_seq)

    int unsigned n_entries = 4;

    function new(string name = "mmu_tlb_modified_seq");
        super.new(name);
    endfunction

    task body();
        memory_management_unit_seq_item rsp;
        bit [5:0] pid = 6'd3;

        for (int i = 0; i < n_entries; i++) begin
            bit [19:0] vpn = 20'h0_3000 + 20'(i);
            bit [19:0] pfn = 20'h0_4000 + 20'(i);

            // Write V=1 D=0 (clean, read-only) entry
            do_tlb_write(
                5'(i),
                {vpn, pid, 6'b0},
                {pfn, 1'b0, 1'b0, 1'b1, 1'b0, 8'b0}  // D=0 V=1 G=0
            );

            // Store → expect tlb_modified
            do_translate({vpn, 12'h0}, 1'b1, pid, rsp);

            // Load  → expect paddr_valid (same entry, D=0 is fine for loads)
            do_translate({vpn, 12'h0}, 1'b0, pid, rsp);
        end
    endtask

endclass : mmu_tlb_modified_seq


// ─────────────────────────────────────────────────────────────────────────────
// mmu_random_seq
//
// Sends n_transactions fully-randomized items using the weighted constraints
// defined in the seq_item: 30% TLB writes, 70% translates.
// ─────────────────────────────────────────────────────────────────────────────
class mmu_random_seq extends mmu_base_seq;

    `uvm_object_utils(mmu_random_seq)

    int unsigned n_transactions = 200;

    function new(string name = "mmu_random_seq");
        super.new(name);
    endfunction

    task body();
        repeat (n_transactions)
            do_random();
    endtask

endclass : mmu_random_seq
