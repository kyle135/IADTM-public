//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// File Name:       memory_management_unit_sequences.sv
// Description:     UVM sequences for the MIPS32 MMU (4KEc-format TLB, FEAT-051 step 3).
//
//   mmu_base_seq          helpers: do_tlb_write, do_translate, do_tlb_read, do_tlb_probe
//                         (directed: the fields are set, not randomized), ehi/elo
//                         (EntryHi/EntryLo builders), clear_tlb
//   mmu_tlb_load_seq      16 dual 4 KB entries; even and odd pages of each, C = 3 and 2
//   mmu_kseg_translate_seq  kseg0 / kseg1 direct mapping
//   mmu_tlb_miss_seq      random mapped addresses
//   mmu_tlb_invalid_seq   V = 0 in one page of the pair
//   mmu_tlb_modified_seq  D = 0: a store faults, a load does not
//   mmu_page_size_seq     each of the nine page sizes: offsets in both pages, TLBR
//   mmu_asid_seq          8-bit ASIDs, G only when both EntryLo.G are set
//   mmu_dup_seq           the write check: duplicates, overlaps through the masks,
//                         G against any ASID, rewriting in place, a different ASID
//   mmu_read_probe_seq    TLBR of every index, TLBP hits and misses
//   mmu_random_hit_seq    a random entry, then translations and probes inside its pair
//   mmu_random_seq        fully random transactions
//---------------------------------------------------------------------------------------

class mmu_base_seq extends uvm_sequence #(memory_management_unit_seq_item);

    `uvm_object_utils(mmu_base_seq)

    function new(string name = "mmu_base_seq");
        super.new(name);
    endfunction

    // EntryHi from a virtual address and an ASID; EntryLo from PFN, C, D, V, G
    function bit [31:0] ehi(bit [31:0] va, bit [7:0] asid);
        return {va[31:13], 5'd0, asid};
    endfunction
    function bit [31:0] elo(bit [19:0] pfn, bit [2:0] c, bit d, bit v, bit g);
        return {6'd0, pfn, c, d, v, g};
    endfunction
    // PageMask for page shift s (12 = 4 KB ... 28 = 256 MB)
    function bit [31:0] pmask(int s);
        return ((32'd1 << (s + 1)) - 32'd1) & 32'h1FFF_E000;
    endfunction

    task do_tlb_write(input bit [4:0] idx, input bit [31:0] hi, lo0, lo1,
                      input bit [31:0] pm = 32'h0);
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        item.trans_type   = MMU_TLB_WRITE;
        item.wr_index     = idx;
        item.wr_entry_hi  = hi;
        item.wr_entry_lo0 = lo0;
        item.wr_entry_lo1 = lo1;
        item.wr_page_mask = pm;
        finish_item(item);
    endtask

    task do_translate(input bit [31:0] va, input bit store, input bit [7:0] id);
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        item.trans_type = MMU_TRANSLATE;
        item.vaddr      = va;
        item.is_store   = store;
        item.asid       = id;
        finish_item(item);
    endtask

    task do_tlb_read(input bit [4:0] idx);
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        item.trans_type = MMU_TLB_READ;
        item.wr_index   = idx;
        finish_item(item);
    endtask

    task do_tlb_probe(input bit [31:0] hi);
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        item.trans_type  = MMU_TLB_PROBE;
        item.wr_entry_hi = hi;
        finish_item(item);
    endtask

    task do_random();
        memory_management_unit_seq_item item;
        item = memory_management_unit_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize())
            `uvm_fatal("SEQ", "do_random: randomization failed")
        finish_item(item);
    endtask

    // Park every entry on a distinct kseg0 VPN2 (never looked up: kseg0 is unmapped),
    // as an OS flushes the TLB. Entries already there are rewritten in place.
    task clear_tlb();
        for (int i = 0; i < 16; i++)
            do_tlb_write(5'(i), ehi(32'h8000_0000 + 32'(i) * 32'h2000, 8'd0), 32'h0, 32'h0);
    endtask

endclass : mmu_base_seq

//---------------------------------------------------------------------------------------
class mmu_tlb_load_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_tlb_load_seq)
    function new(string name = "mmu_tlb_load_seq");
        super.new(name);
    endfunction
    task body();
        clear_tlb();
        for (int i = 0; i < 16; i++) begin
            bit [31:0] va = 32'h1000_0000 + 32'(i) * 32'h2000;   // distinct pairs
            do_tlb_write(5'(i), ehi(va, 8'd5),
                         elo(20'h2_0000 + 20'(2 * i),     3'd3, 1, 1, 0),
                         elo(20'h2_0000 + 20'(2 * i + 1), 3'd2, 1, 1, 0));
            do_translate(va + 32'h0123, 1'b0, 8'd5);           // even page, cacheable
            do_translate(va + 32'h1FFC, 1'b1, 8'd5);           // odd page, uncached
        end
    endtask
endclass : mmu_tlb_load_seq

//---------------------------------------------------------------------------------------
class mmu_kseg_translate_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_kseg_translate_seq)
    function new(string name = "mmu_kseg_translate_seq");
        super.new(name);
    endfunction
    task body();
        for (int i = 0; i < 8; i++) begin
            do_translate(32'h8000_0000 + 32'(i) * 32'h0010_0004, 1'b0, 8'd0);
            do_translate(32'hA000_0000 + 32'(i) * 32'h0010_0004, 1'b1, 8'd0);
        end
    endtask
endclass : mmu_kseg_translate_seq

//---------------------------------------------------------------------------------------
class mmu_tlb_miss_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_tlb_miss_seq)
    function new(string name = "mmu_tlb_miss_seq");
        super.new(name);
    endfunction
    task body();
        memory_management_unit_seq_item item;
        repeat (16) begin
            item = memory_management_unit_seq_item::type_id::create("item");
            start_item(item);
            if (!item.randomize() with {
                trans_type   == MMU_TRANSLATE;
                vaddr[31:29] inside {3'b000, 3'b001, 3'b010, 3'b011, 3'b110, 3'b111};
            })
                `uvm_fatal("SEQ", "mmu_tlb_miss_seq: randomization failed")
            finish_item(item);
        end
    endtask
endclass : mmu_tlb_miss_seq

//---------------------------------------------------------------------------------------
class mmu_tlb_invalid_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_tlb_invalid_seq)
    function new(string name = "mmu_tlb_invalid_seq");
        super.new(name);
    endfunction
    task body();
        clear_tlb();
        for (int i = 0; i < 4; i++) begin
            bit [31:0] va = 32'h0100_0000 + 32'(i) * 32'h2000;
            // even page invalid for i even, odd page invalid for i odd
            do_tlb_write(5'(i), ehi(va, 8'd7),
                         elo(20'h0_2000 + 20'(i), 3'd3, 1, i[0], 0),
                         elo(20'h0_3000 + 20'(i), 3'd3, 1, !i[0], 0));
            do_translate(va,           1'b0, 8'd7);
            do_translate(va + 32'h1000, 1'b0, 8'd7);
        end
    endtask
endclass : mmu_tlb_invalid_seq

//---------------------------------------------------------------------------------------
class mmu_tlb_modified_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_tlb_modified_seq)
    function new(string name = "mmu_tlb_modified_seq");
        super.new(name);
    endfunction
    task body();
        clear_tlb();
        for (int i = 0; i < 4; i++) begin
            bit [31:0] va = 32'h0300_0000 + 32'(i) * 32'h2000;
            do_tlb_write(5'(i), ehi(va, 8'd3),
                         elo(20'h0_4000 + 20'(i), 3'd3, 0, 1, 0),   // even: clean
                         elo(20'h0_5000 + 20'(i), 3'd3, 1, 1, 0));  // odd: dirty
            do_translate(va,            1'b1, 8'd3);   // Mod
            do_translate(va,            1'b0, 8'd3);   // load: fine
            do_translate(va + 32'h1008, 1'b1, 8'd3);   // store to the odd page: fine
        end
    endtask
endclass : mmu_tlb_modified_seq

//---------------------------------------------------------------------------------------
class mmu_page_size_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_page_size_seq)
    function new(string name = "mmu_page_size_seq");
        super.new(name);
    endfunction
    task body();
        bit [31:0] next = 32'h0000_0000;     // pairs laid end to end, largest first
        clear_tlb();
        for (int k = 8; k >= 0; k--) begin
            int        s    = 12 + 2 * k;
            bit [31:0] page = 32'd1 << s;
            bit [31:0] pair = next;
            next = pair + 2 * page;
            // EntryHi with a masked VPN2 bit set (k > 0), and PFNs with low bits set:
            // both must be ignored under the page size
            do_tlb_write(5'(k), ehi(pair | ((k > 0) ? 32'h2000 : 32'h0), 8'd1),
                         elo(20'hA5A5A ^ 20'(k), 3'(k % 4), 1, 1, 0),
                         elo(20'h5A5A5 ^ 20'(k), 3'((k + 1) % 4), 1, 1, 0),
                         pmask(s));
            do_translate(pair,                     1'b0, 8'd1);
            do_translate(pair + page - 32'd4,      1'b1, 8'd1);
            do_translate(pair + page,              1'b0, 8'd1);
            do_translate(pair + 2 * page - 32'd4,  1'b1, 8'd1);
            do_translate(pair + 2 * page,          1'b0, 8'd1);   // the next pair
            do_tlb_read(5'(k));
            do_tlb_probe(ehi(pair + 2 * page - 32'h2000, 8'd1));
        end
    endtask
endclass : mmu_page_size_seq

//---------------------------------------------------------------------------------------
class mmu_asid_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_asid_seq)
    function new(string name = "mmu_asid_seq");
        super.new(name);
    endfunction
    task body();
        clear_tlb();
        do_tlb_write(5'd0, ehi(32'h0060_0000, 8'hC3), elo(20'h00111, 3'd3, 1, 1, 0), elo(20'h00112, 3'd3, 1, 1, 0));
        // G in one EntryLo only: not global
        do_tlb_write(5'd1, ehi(32'h0062_0000, 8'h3C), elo(20'h00221, 3'd3, 1, 1, 1), elo(20'h00222, 3'd3, 1, 1, 0));
        // G in both: global
        do_tlb_write(5'd2, ehi(32'h0064_0000, 8'h3C), elo(20'h00331, 3'd3, 1, 1, 1), elo(20'h00332, 3'd3, 1, 1, 1));
        for (int a = 0; a < 5; a++) begin
            bit [7:0] id = (a == 0) ? 8'hC3 : (a == 1) ? 8'h43 : (a == 2) ? 8'h3C : (a == 3) ? 8'hFF : 8'h00;
            do_translate(32'h0060_0010, 1'b0, id);
            do_translate(32'h0062_1010, 1'b0, id);
            do_translate(32'h0064_0010, 1'b0, id);
        end
        do_tlb_read(5'd1);
        do_tlb_read(5'd2);
    endtask
endclass : mmu_asid_seq

//---------------------------------------------------------------------------------------
class mmu_dup_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_dup_seq)
    function new(string name = "mmu_dup_seq");
        super.new(name);
    endfunction
    task body();
        bit [31:0] lo = elo(20'h00777, 3'd3, 1, 1, 0);
        clear_tlb();
        do_tlb_write(5'd0, ehi(32'h0200_0000, 8'd4), lo, lo);                        // 4 KB
        do_tlb_write(5'd1, ehi(32'h0300_0000, 8'd4), lo, lo, pmask(16));             // 64 KB
        do_tlb_write(5'd3, ehi(32'h0200_0000, 8'd4), lo, lo);                        // dup of 0
        do_tlb_write(5'd0, ehi(32'h0200_0000, 8'd4), lo, lo);                        // in place: fine
        do_tlb_write(5'd3, ehi(32'h0200_0000, 8'd5), lo, lo);                        // other ASID: fine
        do_tlb_write(5'd4, ehi(32'h0200_0000, 8'd6), elo(20'h1, 3'd3, 1, 1, 1),
                                                    elo(20'h2, 3'd3, 1, 1, 1));       // global: dup
        do_tlb_write(5'd4, ehi(32'h0301_8000, 8'd4), lo, lo);                        // inside the 64 KB pair: dup
        do_tlb_write(5'd4, ehi(32'h0300_0000, 8'd4), lo, lo, pmask(28));             // 256 MB over both: dup
        do_tlb_write(5'd4, ehi(32'h0302_0000, 8'd4), lo, lo);                        // past the 64 KB pair: fine
        do_tlb_write(5'd5, ehi(32'h0200_2000, 8'd4), lo, lo);                        // next 4 KB pair: fine
        do_tlb_write(5'd6, ehi(32'h0200_0000, 8'd4), lo, lo, pmask(14));             // 16 KB over 0 and 5: dup
        do_translate(32'h0200_0008, 1'b0, 8'd4);
        do_translate(32'h0200_0008, 1'b0, 8'd5);
        do_translate(32'h0301_F008, 1'b0, 8'd4);
        for (int i = 0; i < 8; i++) do_tlb_read(5'(i));
    endtask
endclass : mmu_dup_seq

//---------------------------------------------------------------------------------------
class mmu_read_probe_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_read_probe_seq)
    function new(string name = "mmu_read_probe_seq");
        super.new(name);
    endfunction
    task body();
        clear_tlb();
        for (int i = 0; i < 16; i++)
            do_tlb_write(5'(i), ehi(32'h0700_0000 + 32'(i) * 32'h10_0000, 8'(i)),
                         elo(20'(i * 3), 3'(i % 8), i[0], i[1], i[2]),
                         elo(20'(i * 5), 3'((i + 3) % 8), i[1], i[0], i[2]),
                         pmask(12 + 2 * (i % 4)));
        for (int i = 0; i < 16; i++) do_tlb_read(5'(i));
        for (int i = 0; i < 16; i++) begin
            do_tlb_probe(ehi(32'h0700_0000 + 32'(i) * 32'h10_0000 + 32'h2000, 8'(i)));  // hit (a miss for 4 KB)
            do_tlb_probe(ehi(32'h0700_0000 + 32'(i) * 32'h10_0000, 8'(i + 1)));         // other ASID (hits if G)
        end
        do_tlb_read(5'd16);                                                          // out of range
    endtask
endclass : mmu_read_probe_seq

//---------------------------------------------------------------------------------------
class mmu_random_hit_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_random_hit_seq)
    int unsigned n_entries = 60;
    function new(string name = "mmu_random_hit_seq");
        super.new(name);
    endfunction
    task body();
        memory_management_unit_seq_item w, t;
        clear_tlb();
        repeat (n_entries) begin
            w = memory_management_unit_seq_item::type_id::create("w");
            start_item(w);
            if (!w.randomize() with {
                trans_type == MMU_TLB_WRITE;
                wr_entry_hi[31:29] inside {3'b000, 3'b001, 3'b010, 3'b011, 3'b110, 3'b111};
            })
                `uvm_fatal("SEQ", "mmu_random_hit_seq: randomization failed")
            finish_item(w);
            repeat (6) begin
                int s = 12 + $countones(w.wr_page_mask[28:13]);
                bit [31:0] pair = ({w.wr_entry_hi[31:13], 13'd0} >> (s + 1)) << (s + 1);
                bit [31:0] span = (32'd1 << (s + 1)) - 32'd1;
                t = memory_management_unit_seq_item::type_id::create("t");
                start_item(t);
                t.trans_type = MMU_TRANSLATE;
                t.vaddr      = pair | ($urandom() & span);
                t.is_store   = $urandom_range(0, 1);
                t.asid       = ($urandom_range(0, 99) < 80) ? w.wr_entry_hi[7:0] : 8'($urandom());
                finish_item(t);
            end
            do_tlb_probe(w.wr_entry_hi);
            do_tlb_read(w.wr_index);
        end
    endtask
endclass : mmu_random_hit_seq

//---------------------------------------------------------------------------------------
class mmu_random_seq extends mmu_base_seq;
    `uvm_object_utils(mmu_random_seq)
    int unsigned n_transactions = 400;
    function new(string name = "mmu_random_seq");
        super.new(name);
    endfunction
    task body();
        repeat (n_transactions) do_random();
    endtask
endclass : mmu_random_seq
