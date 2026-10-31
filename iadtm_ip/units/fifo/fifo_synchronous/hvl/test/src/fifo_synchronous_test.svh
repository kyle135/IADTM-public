`ifndef __FIFO_SYNCHRONOUS_TEST__SVH
    `define __FIFO_SYNCHRONOUS_TEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the SynchronousFIFO. Runs directed and random
//              sequences against the DUT in four phases:
//              1. Directed writes followed by always-ready reads
//              2. Concurrent random writes and always-ready reads (throughput)
//              3. Concurrent random writes with backpressure reads (stress)
//              4. Final drain to verify all data was consumed
//-----------------------------------------------------------------------------
class fifo_synchronous_test extends uvm_test;
    typedef fifo_synchronous_test this_type_t;
    `uvm_component_utils(fifo_synchronous_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_synchronous_config      cfg;
    fifo_synchronous_environment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = fifo_synchronous_config::type_id::create("cfg");
        cfg.DUT             = "SynchronousFIFO";
        cfg.AXD             = 32;
        cfg.FIFO_DEPTH      = 16;
        cfg.num_write_tests = 200;
        cfg.num_read_tests  = 200;

        // Publish configuration
        uvm_config_db#(fifo_synchronous_config)::set(this, "*", "fifo_synchronous_config", cfg);

        // Create environment
        env = fifo_synchronous_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        fifo_synchronous_directed_write_sequence    directed_wr_seq;
        fifo_synchronous_random_write_sequence      random_wr_seq;
        fifo_synchronous_read_sequence              rd_seq;
        fifo_synchronous_backpressure_read_sequence bp_rd_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting SynchronousFIFO Test", UVM_LOW)

        // Wait for reset to deassert
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed writes then serial reads (always-ready)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Write Sequence...", UVM_LOW)
        directed_wr_seq = fifo_synchronous_directed_write_sequence::type_id::create("directed_wr_seq");
        rd_seq = fifo_synchronous_read_sequence::type_id::create("rd_seq_1");
        rd_seq.num_reads = fifo_synchronous_directed_write_sequence::NUM_PATTERNS;

        // The directed patterns outnumber the FIFO's 16 entries, so the reads run alongside the
        // writes; starting them 200 ns in lets the writer fill the FIFO and stall on full first.
        `uvm_info(get_name(), $sformatf("Phase 1: Reading %0d items (always-ready) alongside...", rd_seq.num_reads), UVM_LOW)
        fork
            directed_wr_seq.start(env.wr_agt.sqr);
            begin
                #200;
                rd_seq.start(env.rd_agt.sqr);
            end
        join

        // Allow pipeline to drain
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Concurrent random writes + always-ready reads (throughput)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Concurrent Random Write/Read (always-ready)...", UVM_LOW)
        random_wr_seq = fifo_synchronous_random_write_sequence::type_id::create("random_wr_seq_1");
        random_wr_seq.num_writes = cfg.num_write_tests;

        rd_seq = fifo_synchronous_read_sequence::type_id::create("rd_seq_2");
        rd_seq.num_reads = cfg.num_read_tests;

        fork
            random_wr_seq.start(env.wr_agt.sqr);
            begin
                // Let some writes accumulate before reading
                #200;
                rd_seq.start(env.rd_agt.sqr);
            end
        join

        // Allow pipeline to drain
        #1000;

        //---------------------------------------------------------------------
        // Phase 3: Concurrent random writes + backpressure reads (stress)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 3: Concurrent Random Write/Backpressure Read...", UVM_LOW)
        random_wr_seq = fifo_synchronous_random_write_sequence::type_id::create("random_wr_seq_2");
        random_wr_seq.num_writes = cfg.num_write_tests;

        bp_rd_seq = fifo_synchronous_backpressure_read_sequence::type_id::create("bp_rd_seq");
        bp_rd_seq.num_reads = cfg.num_read_tests;

        fork
            random_wr_seq.start(env.wr_agt.sqr);
            begin
                #200;
                bp_rd_seq.start(env.rd_agt.sqr);
            end
        join

        // Final drain time
        #2000;

        `uvm_info(get_name(), "fifo_synchronous Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : fifo_synchronous_test
`endif // __FIFO_SYNCHRONOUS_TEST__SVH
