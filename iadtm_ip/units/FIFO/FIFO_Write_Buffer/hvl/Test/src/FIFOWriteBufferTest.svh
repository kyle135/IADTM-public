`ifndef __FIFOWRITEBUFFERTEST__SVH
    `define __FIFOWRITEBUFFERTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the FIFO_Write_Buffer. Runs directed and random
//              sequences against the DUT in four phases:
//              1. Directed writes with always-accept downstream
//              2. Concurrent random writes with always-accept downstream
//              3. Concurrent random writes with backpressure
//              4. Final drain to verify all data was consumed
//-----------------------------------------------------------------------------
class FIFOWriteBufferTest extends uvm_test;
    typedef FIFOWriteBufferTest this_type_t;
    `uvm_component_utils(FIFOWriteBufferTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOWriteBufferConfig      cfg;
    FIFOWriteBufferEnvironment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = FIFOWriteBufferConfig::type_id::create("cfg");
        cfg.DUT              = "FIFO_Write_Buffer";
        cfg.AXD              = 64;
        cfg.BUFFER_DEPTH     = 4;
        cfg.num_write_tests  = 200;
        cfg.num_read_tests   = 200;

        // Publish configuration
        uvm_config_db#(FIFOWriteBufferConfig)::set(this, "*", "FIFOWriteBufferConfig", cfg);

        // Create environment
        env = FIFOWriteBufferEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        FIFOWriteBufferDirectedWriteSequence       directed_wr_seq;
        FIFOWriteBufferRandomWriteSequence         random_wr_seq;
        FIFOWriteBufferReadSequence                rd_seq;
        FIFOWriteBufferBackpressureReadSequence    bp_rd_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting FIFO_Write_Buffer Test", UVM_LOW)

        // Wait for reset to deassert
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed writes then no-backpressure drain
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Write Sequence...", UVM_LOW)
        directed_wr_seq = FIFOWriteBufferDirectedWriteSequence::type_id::create("directed_wr_seq");
        directed_wr_seq.start(env.wr_agt.sqr);

        `uvm_info(get_name(), $sformatf("Phase 1: Accepting %0d items (no backpressure)...", directed_wr_seq.num_items), UVM_LOW)
        rd_seq = FIFOWriteBufferReadSequence::type_id::create("rd_seq_1");
        rd_seq.num_reads = directed_wr_seq.num_items;
        rd_seq.start(env.rd_agt.sqr);

        // Allow pipeline to drain
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Concurrent random writes + no backpressure (throughput)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Concurrent Random Write / No Backpressure...", UVM_LOW)
        random_wr_seq = FIFOWriteBufferRandomWriteSequence::type_id::create("random_wr_seq_1");
        random_wr_seq.num_writes = cfg.num_write_tests;

        rd_seq = FIFOWriteBufferReadSequence::type_id::create("rd_seq_2");
        rd_seq.num_reads = cfg.num_read_tests;

        fork
            random_wr_seq.start(env.wr_agt.sqr);
            begin
                // Let some writes accumulate before accepting
                #200;
                rd_seq.start(env.rd_agt.sqr);
            end
        join

        // Allow pipeline to drain
        #1000;

        //---------------------------------------------------------------------
        // Phase 3: Concurrent random writes + backpressure (stress)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 3: Concurrent Random Write / Backpressure...", UVM_LOW)
        random_wr_seq = FIFOWriteBufferRandomWriteSequence::type_id::create("random_wr_seq_2");
        random_wr_seq.num_writes = cfg.num_write_tests;

        bp_rd_seq = FIFOWriteBufferBackpressureReadSequence::type_id::create("bp_rd_seq");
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

        `uvm_info(get_name(), "FIFO_Write_Buffer Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : FIFOWriteBufferTest
`endif // __FIFOWRITEBUFFERTEST__SVH
