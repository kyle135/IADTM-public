`ifndef __FIFO_READ_BUFFERTEST__SVH
    `define __FIFO_READ_BUFFERTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the FIFO_Read_Buffer. Runs directed and random
//              sequences against the DUT in four phases:
//              1. Directed writes followed by always-ready reads
//              2. Concurrent random writes and always-ready reads (throughput)
//              3. Concurrent random writes with backpressure reads (stress)
//              4. Final drain to verify all data was consumed
//-----------------------------------------------------------------------------
class FIFO_Read_BufferTest extends uvm_test;
    typedef FIFO_Read_BufferTest this_type_t;
    `uvm_component_utils(FIFO_Read_BufferTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_Read_BufferConfig      cfg;
    FIFO_Read_BufferEnvironment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = FIFO_Read_BufferConfig::type_id::create("cfg");
        cfg.DUT             = "FIFO_Read_Buffer";
        cfg.AXD             = 32;
        cfg.FIFO_DEPTH      = 16;
        cfg.BUFFER_DEPTH    = 2;
        cfg.num_write_tests = 200;
        cfg.num_read_tests  = 200;

        // Publish configuration
        uvm_config_db#(FIFO_Read_BufferConfig)::set(this, "*", "FIFO_Read_BufferConfig", cfg);

        // Create environment
        env = FIFO_Read_BufferEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FIFO_Read_BufferDirectedWriteSequence      directed_wr_seq;
        FIFO_Read_BufferRandomWriteSequence        random_wr_seq;
        FIFO_Read_BufferReadSequence               rd_seq;
        FIFO_Read_BufferBackpressureReadSequence   bp_rd_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting FIFO_Read_Buffer Test", UVM_LOW)

        // Wait for reset to deassert
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed writes then serial reads (always-ready)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Write Sequence...", UVM_LOW)
        directed_wr_seq = FIFO_Read_BufferDirectedWriteSequence::type_id::create("directed_wr_seq");
        directed_wr_seq.start(env.wr_agt.sqr);

        `uvm_info(get_name(), $sformatf("Phase 1: Reading %0d items (always-ready)...", directed_wr_seq.num_items), UVM_LOW)
        rd_seq = FIFO_Read_BufferReadSequence::type_id::create("rd_seq_1");
        rd_seq.num_reads = directed_wr_seq.num_items;
        rd_seq.start(env.rd_agt.sqr);

        // Allow pipeline to drain
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Concurrent random writes + always-ready reads (throughput)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Concurrent Random Write/Read (always-ready)...", UVM_LOW)
        random_wr_seq = FIFO_Read_BufferRandomWriteSequence::type_id::create("random_wr_seq_1");
        random_wr_seq.num_writes = cfg.num_write_tests;

        rd_seq = FIFO_Read_BufferReadSequence::type_id::create("rd_seq_2");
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
        random_wr_seq = FIFO_Read_BufferRandomWriteSequence::type_id::create("random_wr_seq_2");
        random_wr_seq.num_writes = cfg.num_write_tests;

        bp_rd_seq = FIFO_Read_BufferBackpressureReadSequence::type_id::create("bp_rd_seq");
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

        `uvm_info(get_name(), "FIFO_Read_Buffer Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : FIFO_Read_BufferTest
`endif // __FIFO_READ_BUFFERTEST__SVH
