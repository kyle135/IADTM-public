`ifndef __AXIM_TO_AXIS_DMA_TEST__SVH
    `define __AXIM_TO_AXIS_DMA_TEST__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_Test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
class AXIM_To_AXIS_DMA_Test extends uvm_test;
    typedef AXIM_To_AXIS_DMA_Test this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    AXIM_To_AXIS_DMA_Environment dma_env;
    AXIM_To_AXIS_DMA_Config      dma_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        dma_env = AXIM_To_AXIS_DMA_Environment::type_id::create("dma_env", this);
        uvm_config_db#(AXIM_To_AXIS_DMA_Environment)::set(
            .cntxt(this), .inst_name("dma_env"),
            .field_name("dma_env"), .value(dma_env));

        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_Test", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        AXIM_To_AXIS_DMA_Sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = AXIM_To_AXIS_DMA_Sequence::type_id::create("rseq", this);
        rseq.start(dma_env.dma_agt.dma_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : AXIM_To_AXIS_DMA_Test
`endif // __AXIM_TO_AXIS_DMA_TEST__SVH
