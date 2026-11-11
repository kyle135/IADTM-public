`ifndef __AXIM_AXIS_DMA_TEST__SVH
    `define __AXIM_AXIS_DMA_TEST__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_axis_dma_test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
class axim_axis_dma_test extends uvm_test;
    typedef axim_axis_dma_test this_type_t;
    `uvm_component_utils(axim_axis_dma_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    axim_axis_dma_environment dma_env;
    axim_axis_dma_config      dma_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "axim_axis_dma_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        dma_env = axim_axis_dma_environment::type_id::create("dma_env", this);
        uvm_config_db#(axim_axis_dma_environment)::set(
            .cntxt(this), .inst_name("dma_env"),
            .field_name("dma_env"), .value(dma_env));

        if (!uvm_config_db#(axim_axis_dma_config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("axim_axis_dma_test", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        axim_axis_dma_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = axim_axis_dma_sequence::type_id::create("rseq", this);
        rseq.start(dma_env.dma_agt.dma_sqr);

        // The 100 MHz stream side is still draining the FIFO when the last 250 MHz
        // read completes. Wait until every predicted beat has come out, up to 100 us,
        // so that a beat the DUT never sends still fails the scoreboard's check.
        for (int i = 0; i < 1000 && dma_env.dma_sbd.seq_item_queue.size() != 0; i++)
            #100ns;

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : axim_axis_dma_test
`endif // __AXIM_AXIS_DMA_TEST__SVH
