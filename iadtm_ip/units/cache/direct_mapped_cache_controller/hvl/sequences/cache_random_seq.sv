// Author: Kyle D. Gilsdorf
// cache_random_seq — fully randomized burst of N cache transactions.
//
// This sequence does not prescribe which addresses or what data to use.
// All fields are randomized according to the constraints in cache_seq_item.
// The scoreboard checks every response, so any DUT error will be caught
// regardless of which addresses happen to be generated.
//
// `num_transactions` is a field that the test can set before calling start():
//
//   cache_random_seq seq;
//   seq = cache_random_seq::type_id::create("rseq");
//   seq.num_transactions = 500;
//   seq.start(env.cpu_agent.sequencer);

class cache_random_seq extends cache_base_seq;

    `uvm_object_utils(cache_random_seq)

    int unsigned num_transactions = 200;  // default burst length

    function new(string name = "cache_random_seq");
        super.new(name);
    endfunction

    task body();
        `uvm_info("SEQ", $sformatf("Starting %0d random transactions", num_transactions),
                  UVM_LOW)
        repeat (num_transactions) do_random();
        `uvm_info("SEQ", "Random sequence complete", UVM_LOW)
    endtask

endclass : cache_random_seq
