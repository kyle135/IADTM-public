// Author: Kyle D. Gilsdorf
// cache_random_test — fires 500 randomized read/write transactions at the DUT.
//
// The scoreboard checks every response so any functional bug will be caught
// regardless of which specific addresses are generated.
//
// Because the constraint in cache_seq_item limits the tag to [0:7], there
// are only 8 × 16 = 128 distinct cache lines in the address space.  With
// 16 cache slots and 128 possible lines there will be many conflict misses,
// dirty evictions, and writebacks — giving good coverage of the hard paths.

class cache_random_test extends cache_base_test;

    `uvm_component_utils(cache_random_test)

    int unsigned num_transactions = 500;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_test(uvm_phase phase);
        cache_random_seq rseq = cache_random_seq::type_id::create("rseq");
        rseq.num_transactions = num_transactions;
        `uvm_info("TEST", $sformatf("=== cache_random_test: %0d transactions ===",
                                    num_transactions), UVM_LOW)
        rseq.start(env.cpu_agt.sequencer);
    endtask

endclass : cache_random_test
