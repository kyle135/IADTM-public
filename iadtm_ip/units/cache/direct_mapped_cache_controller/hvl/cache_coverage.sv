// Author: Kyle D. Gilsdorf
// cache_coverage — functional coverage collector.
//
// Functional coverage answers: "what interesting conditions has the test
// actually exercised?"  A 100% pass rate from the scoreboard only tells you
// the DUT behaved correctly on the inputs it received.  Coverage tells you
// whether the inputs were representative.
//
// This collector subscribes to the cpu_monitor's analysis port.  On every
// transaction it samples a covergroup.
//
// Key coverage goals:
//   cp_op         — both reads and writes exercised
//   cp_hit_miss   — both hits and misses exercised
//   cp_index      — all 16 cache indices accessed
//   cp_tag        — at least two distinct tags per index (to trigger conflict)
//   cx_op_x_hit   — cross: read-hit, read-miss, write-hit, write-miss
//
// After the test, call $get_coverage() or look at the simulator's coverage
// report to see which bins were filled.

class cache_coverage extends uvm_subscriber #(cache_seq_item);

    `uvm_component_utils(cache_coverage)

    // ── Sampling variables (updated before each sample call) ─────────────────
    cache_seq_item item_q;   // most recently received transaction
    bit            hit_q;    // was the last transaction a hit or a miss?

    // We determine hit/miss by watching whether cpu_ack came quickly or after
    // several mem transactions — but that requires cycle counting.  A simpler
    // approach: mirror the scoreboard's hit/miss decision here.
    // For this implementation we use a soft approximation: a second-access to
    // the same (tag, index) pair is assumed a hit.  This is correct for a
    // single-threaded sequence with no interference.
    bit [TAG_W-1:0]    last_tag   [NUM_LINES];
    bit                last_valid [NUM_LINES];

    covergroup cg_cache_ops;
        // Was the transaction a read or a write?
        cp_op: coverpoint item_q.we {
            bins read  = {1'b0};
            bins write = {1'b1};
        }

        // Did the transaction hit or miss?
        cp_hit_miss: coverpoint hit_q {
            bins hit  = {1'b1};
            bins miss = {1'b0};
        }

        // All 16 cache indices covered?
        cp_index: coverpoint item_q.addr[ADDR_WIDTH-TAG_W-1 -: INDEX_W] {
            bins idx[] = {[0:NUM_LINES-1]};
        }

        // Cross: operation × hit/miss → 4 bins to fill
        cx_op_x_hit: cross cp_op, cp_hit_miss;
    endgroup : cg_cache_ops

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_cache_ops = new();
        for (int i = 0; i < NUM_LINES; i++) last_valid[i] = 1'b0;
    endfunction

    // Called by the base class when a transaction arrives on the analysis port
    function void write(cache_seq_item t);
        bit [TAG_W-1:0]   tag   = t.addr[ADDR_WIDTH-1 -: TAG_W];
        bit [INDEX_W-1:0] index = t.addr[ADDR_WIDTH-TAG_W-1 -: INDEX_W];

        // Determine hit/miss based on last seen tag for this index
        hit_q  = last_valid[index] && (last_tag[index] == tag);

        // Update our tracking state
        last_tag  [index] = tag;
        last_valid[index] = 1'b1;

        item_q = t;
        cg_cache_ops.sample();
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf("Cache functional coverage: %.1f%%",
                                   $get_coverage()), UVM_LOW)
    endfunction

endclass : cache_coverage
