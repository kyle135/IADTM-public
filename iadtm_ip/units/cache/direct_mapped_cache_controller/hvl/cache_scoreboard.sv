// Author: Kyle D. Gilsdorf
// cache_scoreboard — self-checking reference model for the direct-mapped cache.
//
// The scoreboard maintains two software-model data structures:
//
//   sw_cache[16]  — a SystemVerilog copy of what should be in the DUT's cache.
//   sw_mem        — a copy of what should be in main memory.
//
// On every write() call (triggered by the cpu_monitor's analysis port), the
// scoreboard:
//   1. Computes the expected result using sw_cache and sw_mem.
//   2. Compares the DUT's actual rdata against the expected value (reads only).
//   3. Updates sw_cache and sw_mem to stay in sync with the DUT.
//
// If sw_cache/sw_mem diverges from the DUT's actual state, a future read will
// produce a mismatch and the scoreboard will report a UVM_ERROR.
//
// Memory model default: any address not written returns the address itself
// as data (same convention as cache_mem_model so they agree on uninitialized
// locations).

`uvm_analysis_imp_decl(_cpu)

class cache_scoreboard extends uvm_scoreboard;

    `uvm_component_utils(cache_scoreboard)

    // ── Analysis import: receives completed CPU transactions ──────────────────
    uvm_analysis_imp_cpu #(cache_seq_item, cache_scoreboard) cpu_imp;

    // ── Software reference models ─────────────────────────────────────────────
    // Mirror of the DUT's cache array
    cache_entry_t sw_cache [NUM_LINES];
    // Mirror of main memory (word-addressed, byte-aligned keys)
    bit [31:0] sw_mem [bit[31:0]];

    // ── Statistics ────────────────────────────────────────────────────────────
    int unsigned n_hits        = 0;
    int unsigned n_misses      = 0;
    int unsigned n_evictions   = 0;
    int unsigned n_errors      = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_imp = new("cpu_imp", this);
        // Invalidate all lines (sw_mem is empty = every read returns its address)
        for (int i = 0; i < NUM_LINES; i++) begin
            sw_cache[i].valid = 1'b0;
            sw_cache[i].dirty = 1'b0;
        end
    endfunction

    // ── Main checking function ────────────────────────────────────────────────
    function void write_cpu(cache_seq_item t);
        // Extract address fields using the same constants as the DUT
        bit [TAG_W-1:0]     tag     = t.addr[ADDR_WIDTH-1            -: TAG_W];
        bit [INDEX_W-1:0]   index   = t.addr[ADDR_WIDTH-TAG_W-1      -: INDEX_W];
        bit [BLK_OFF_W-1:0] blk_off = t.addr[BYTE_OFF_W+BLK_OFF_W-1 -: BLK_OFF_W];

        if (sw_cache[index].valid && sw_cache[index].tag == tag) begin
            // ── HIT ──────────────────────────────────────────────────────────
            n_hits++;
            if (!t.we) begin
                // Read hit: expected data is what we have in sw_cache
                bit [31:0] expected = sw_cache[index].data[blk_off];
                check_rdata(t, expected, "READ HIT");
            end else begin
                // Write hit: update the word and mark dirty
                sw_cache[index].data[blk_off] = t.wdata;
                sw_cache[index].dirty         = 1'b1;
            end

        end else begin
            // ── MISS ─────────────────────────────────────────────────────────
            n_misses++;

            // Step 1: evict dirty line if present
            if (sw_cache[index].valid && sw_cache[index].dirty) begin
                n_evictions++;
                flush_line(sw_cache[index].tag, index);
            end

            // Step 2: fill new line from sw_mem
            fill_line(tag, index);

            // Step 3: serve the request
            if (!t.we) begin
                bit [31:0] expected = sw_cache[index].data[blk_off];
                check_rdata(t, expected, "READ MISS");
            end else begin
                sw_cache[index].data[blk_off] = t.wdata;
                sw_cache[index].dirty         = 1'b1;
            end
        end
    endfunction

    // ── Helpers ───────────────────────────────────────────────────────────────

    // Flush a dirty line from sw_cache into sw_mem.
    function void flush_line(bit [TAG_W-1:0] tag, bit [INDEX_W-1:0] index);
        for (int w = 0; w < WORDS_PER_LINE; w++) begin
            bit [31:0] addr = {tag, index, BLK_OFF_W'(w), {BYTE_OFF_W{1'b0}}};
            sw_mem[addr] = sw_cache[index].data[w];
        end
    endfunction

    // Load a line from sw_mem into sw_cache at the given index.
    function void fill_line(bit [TAG_W-1:0] tag, bit [INDEX_W-1:0] index);
        for (int w = 0; w < WORDS_PER_LINE; w++) begin
            bit [31:0] addr = {tag, index, BLK_OFF_W'(w), {BYTE_OFF_W{1'b0}}};
            sw_cache[index].data[w] = sw_mem.exists(addr) ? sw_mem[addr] : addr;
        end
        sw_cache[index].valid = 1'b1;
        sw_cache[index].dirty = 1'b0;
        sw_cache[index].tag   = tag;
    endfunction

    // Compare DUT rdata against expected and report any mismatch.
    function void check_rdata(cache_seq_item t, bit [31:0] expected, string ctx);
        if (expected !== t.rdata) begin
            n_errors++;
            `uvm_error("SB",
                $sformatf("%s mismatch  addr=0x%08h  expected=0x%08h  actual=0x%08h",
                          ctx, t.addr, expected, t.rdata))
        end else begin
            `uvm_info("SB",
                $sformatf("%s OK  addr=0x%08h  rdata=0x%08h", ctx, t.addr, t.rdata),
                UVM_HIGH)
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("SB", $sformatf(
            "Scoreboard summary:  hits=%0d  misses=%0d  evictions=%0d  errors=%0d",
            n_hits, n_misses, n_evictions, n_errors), UVM_LOW)
        if (n_errors == 0)
            `uvm_info("SB", "** PASSED **", UVM_NONE)
        else
            `uvm_error("SB", $sformatf("** FAILED — %0d error(s) **", n_errors))
    endfunction

endclass : cache_scoreboard
