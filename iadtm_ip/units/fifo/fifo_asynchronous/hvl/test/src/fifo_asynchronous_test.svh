`ifndef __FIFO_ASYNCHRONOUS_TEST__SVH
    `define __FIFO_ASYNCHRONOUS_TEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the AsynchronousFIFO. Runs directed and random
//              sequences against the DUT in three phases:
//              1. Directed writes followed by reads (serial verification)
//              2. Random concurrent writes and reads (stress test)
//              3. Final drain to verify all data was consumed
//-----------------------------------------------------------------------------
class fifo_asynchronous_test extends uvm_test;
    typedef fifo_asynchronous_test this_type_t;
    `uvm_component_utils(fifo_asynchronous_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_asynchronous_config      cfg;
    fifo_asynchronous_environment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = fifo_asynchronous_config::type_id::create("cfg");
        cfg.DUT             = "AsynchronousFIFO";
        cfg.D               = 32;
        cfg.N               = 16;
        cfg.A               = $clog2(16);
        cfg.P               = $clog2(16) + 1;
        cfg.num_write_tests = 200;
        cfg.num_read_tests  = 200;

        // Publish configuration
        uvm_config_db#(fifo_asynchronous_config)::set(this, "*", "fifo_asynchronous_config", cfg);

        // Create environment
        env = fifo_asynchronous_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        fifo_asynchronous_directed_write_sequence directed_wr_seq;
        fifo_asynchronous_random_write_sequence   random_wr_seq;
        fifo_asynchronous_read_sequence          rd_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting AsynchronousFIFO Test", UVM_LOW)

        // Wait for resets to deassert and synchronizers to settle
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed writes then serial reads
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Write Sequence...", UVM_LOW)
        directed_wr_seq = fifo_asynchronous_directed_write_sequence::type_id::create("directed_wr_seq");
        directed_wr_seq.start(env.wr_agt.sqr);

        `uvm_info(get_name(), $sformatf("Phase 1: Reading %0d items...", directed_wr_seq.num_items), UVM_LOW)
        rd_seq = fifo_asynchronous_read_sequence::type_id::create("rd_seq_1");
        rd_seq.num_reads = directed_wr_seq.num_items;
        rd_seq.start(env.rd_agt.sqr);

        // Allow pipeline to drain
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Concurrent random writes and reads
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Concurrent Random Write/Read Sequences...", UVM_LOW)
        random_wr_seq = fifo_asynchronous_random_write_sequence::type_id::create("random_wr_seq");
        random_wr_seq.num_writes = cfg.num_write_tests;

        rd_seq = fifo_asynchronous_read_sequence::type_id::create("rd_seq_2");
        rd_seq.num_reads = cfg.num_read_tests;

        fork
            random_wr_seq.start(env.wr_agt.sqr);
            begin
                // Let some writes accumulate before reading
                #200;
                rd_seq.start(env.rd_agt.sqr);
            end
        join

        // Final drain time
        #1000;

        `uvm_info(get_name(), "FIFO Asynchronous Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : fifo_asynchronous_test
`endif // __FIFO_ASYNCHRONOUS_TEST__SVH
