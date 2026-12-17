// Author: Kyle D. Gilsdorf
// Directed test classes.  Each exercises a specific cache scenario.
//
// Run with: +UVM_TESTNAME=cache_read_test
//           +UVM_TESTNAME=cache_write_test
//           +UVM_TESTNAME=cache_eviction_test

// ─────────────────────────────────────────────────────────────────────────────
// cache_read_test
//
// Fills the cache with cold misses, then reads everything back as warm hits.
// Scoreboard will see 16 misses then 16 hits.
// ─────────────────────────────────────────────────────────────────────────────
class cache_read_test extends cache_base_test;

    `uvm_component_utils(cache_read_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        cache_cold_read_seq cold;
        cache_warm_read_seq warm;

        cold = cache_cold_read_seq::type_id::create("cold");
        warm = cache_warm_read_seq::type_id::create("warm");

        `uvm_info("TEST", "=== cache_read_test: cold misses ===", UVM_LOW)
        cold.start(env.cpu_agt.sequencer);

        `uvm_info("TEST", "=== cache_read_test: warm hits ===", UVM_LOW)
        warm.start(env.cpu_agt.sequencer);
    endtask

endclass : cache_read_test


// ─────────────────────────────────────────────────────────────────────────────
// cache_write_test
//
// Writes and reads back one full cache line.
// Exercises write-miss (allocate), write-hit, and read-hit.
// ─────────────────────────────────────────────────────────────────────────────
class cache_write_test extends cache_base_test;

    `uvm_component_utils(cache_write_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        cache_write_seq wseq = cache_write_seq::type_id::create("wseq");
        `uvm_info("TEST", "=== cache_write_test ===", UVM_LOW)
        wseq.start(env.cpu_agt.sequencer);
    endtask

endclass : cache_write_test


// ─────────────────────────────────────────────────────────────────────────────
// cache_eviction_test
//
// Forces a dirty-line eviction by aliasing two addresses to the same index.
// This is the most complex cache scenario: WRITEBACK followed by FILL.
// ─────────────────────────────────────────────────────────────────────────────
class cache_eviction_test extends cache_base_test;

    `uvm_component_utils(cache_eviction_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        cache_dirty_evict_seq eseq = cache_dirty_evict_seq::type_id::create("eseq");
        `uvm_info("TEST", "=== cache_eviction_test ===", UVM_LOW)
        eseq.start(env.cpu_agt.sequencer);
    endtask

endclass : cache_eviction_test
