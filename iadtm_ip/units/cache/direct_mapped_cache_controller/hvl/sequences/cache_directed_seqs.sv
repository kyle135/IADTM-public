// Author: Kyle D. Gilsdorf
// Directed test sequences for the direct-mapped cache controller.
//
// Each class targets a specific scenario that must be explicitly constructed
// because a purely random sequence is unlikely to hit it reliably.
// Read the body comment above each class before running the test.

// ─────────────────────────────────────────────────────────────────────────────
// cache_cold_read_seq
//
// Reads one word from each of the 16 cache lines (using index 0–15, tag=0).
// All 16 reads are cold misses.  After this sequence the cache is fully
// populated with valid, clean lines.
// ─────────────────────────────────────────────────────────────────────────────
class cache_cold_read_seq extends cache_base_seq;

    `uvm_object_utils(cache_cold_read_seq)

    function new(string name = "cache_cold_read_seq");
        super.new(name);
    endfunction

    task body();
        bit [31:0] rdata;
        // Step through all 16 indices.
        // Address layout: tag=0x00 [31:8], index [7:4], blk_off=0 [3:2], byte_off=0 [1:0]
        for (int idx = 0; idx < 16; idx++) begin
            bit [31:0] addr = 32'(idx << 4);   // tag=0, index=idx, blk=0, byte=0
            `uvm_info("SEQ", $sformatf("Cold read  idx=%0d  addr=0x%08h", idx, addr),
                      UVM_MEDIUM)
            do_read(addr, rdata);
        end
    endtask

endclass : cache_cold_read_seq


// ─────────────────────────────────────────────────────────────────────────────
// cache_warm_read_seq
//
// Reads the same 16 addresses as cache_cold_read_seq.  Intended to run
// AFTER that sequence so all 16 accesses are cache hits.
// ─────────────────────────────────────────────────────────────────────────────
class cache_warm_read_seq extends cache_base_seq;

    `uvm_object_utils(cache_warm_read_seq)

    function new(string name = "cache_warm_read_seq");
        super.new(name);
    endfunction

    task body();
        bit [31:0] rdata;
        for (int idx = 0; idx < 16; idx++) begin
            bit [31:0] addr = 32'(idx << 4);
            `uvm_info("SEQ", $sformatf("Warm read  idx=%0d  addr=0x%08h", idx, addr),
                      UVM_MEDIUM)
            do_read(addr, rdata);
        end
    endtask

endclass : cache_warm_read_seq


// ─────────────────────────────────────────────────────────────────────────────
// cache_write_seq
//
// Writes a known value to every word within one cache line, then reads each
// word back and logs the result.  Exercises write-miss → fill → write, then
// read-hit.
//
// Uses cache line at index 3 (addr bits [7:4] = 3) with tag 0.
// ─────────────────────────────────────────────────────────────────────────────
class cache_write_seq extends cache_base_seq;

    `uvm_object_utils(cache_write_seq)

    function new(string name = "cache_write_seq");
        super.new(name);
    endfunction

    task body();
        bit [31:0] rdata;
        // Base address: index=3 → addr[7:4]=3 → base = 0x30
        // The four words are at offsets 0x00, 0x04, 0x08, 0x0C within the line.
        for (int w = 0; w < 4; w++) begin
            bit [31:0] addr  = 32'h0000_0030 + (32'(w) << 2);
            bit [31:0] wdata = 32'hA5A5_0000 | 32'(w);
            `uvm_info("SEQ", $sformatf("Write  addr=0x%08h  data=0x%08h", addr, wdata),
                      UVM_MEDIUM)
            do_write(addr, wdata);
        end
        // Read them back — should all be hits with the written values
        for (int w = 0; w < 4; w++) begin
            bit [31:0] addr = 32'h0000_0030 + (32'(w) << 2);
            do_read(addr, rdata);
            `uvm_info("SEQ", $sformatf("Readback  addr=0x%08h  rdata=0x%08h", addr, rdata),
                      UVM_MEDIUM)
        end
    endtask

endclass : cache_write_seq


// ─────────────────────────────────────────────────────────────────────────────
// cache_dirty_evict_seq
//
// Demonstrates a dirty-line eviction (the most complex cache scenario).
//
// Step 1: Write to address A  → write miss (allocate + dirty the line)
// Step 2: Read  from address B where index(B) == index(A) but tag(B) != tag(A)
//         → The cache must WRITEBACK A's dirty line before loading B's line.
//
// This is called a "conflict miss" — both A and B compete for the same slot.
// ─────────────────────────────────────────────────────────────────────────────
class cache_dirty_evict_seq extends cache_base_seq;

    `uvm_object_utils(cache_dirty_evict_seq)

    function new(string name = "cache_dirty_evict_seq");
        super.new(name);
    endfunction

    task body();
        bit [31:0] rdata;

        // Address A: tag=0x00, index=5 → addr = 0x0000_0050
        bit [31:0] addr_a = 32'h0000_0050;
        // Address B: tag=0x01, index=5 → addr = 0x0000_0150  (same index, different tag)
        bit [31:0] addr_b = 32'h0000_0150;

        `uvm_info("SEQ", "--- Step 1: Write to A (write miss → allocate → dirty) ---", UVM_LOW)
        do_write(addr_a, 32'hDEAD_BEEF);

        `uvm_info("SEQ", "--- Step 2: Read B (conflict miss → WRITEBACK A → FILL B) ---", UVM_LOW)
        do_read(addr_b, rdata);
        `uvm_info("SEQ", $sformatf("Read B returned 0x%08h", rdata), UVM_LOW)

        `uvm_info("SEQ", "--- Step 3: Re-read A (conflict miss again — B evicts A) ---", UVM_LOW)
        do_read(addr_a, rdata);
        `uvm_info("SEQ", $sformatf("Read A returned 0x%08h (should match written value 0xDEADBEEF)", rdata), UVM_LOW)
    endtask

endclass : cache_dirty_evict_seq
