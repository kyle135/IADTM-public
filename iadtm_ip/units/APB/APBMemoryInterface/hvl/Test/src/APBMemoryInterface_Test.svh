//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  APBMemoryInterface_Test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_TEST__SVH
    `define __APBMEMORYINTERFACE_TEST__SVH
class APBMemoryInterface_Test extends uvm_test;
    typedef APBMemoryInterface_Test this_type_t;
    `uvm_component_utils(APBMemoryInterface_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    APBMemoryInterface_Environment apb_env;
    APBMemoryInterface_Config      apb_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "APBMemoryInterface_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        apb_env = APBMemoryInterface_Environment::type_id::create("apb_env", this);
        uvm_config_db#(APBMemoryInterface_Environment)::set(
            .cntxt(this), .inst_name("apb_env"),
            .field_name("apb_env"), .value(apb_env));

        if (!uvm_config_db#(APBMemoryInterface_Config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("APBMemoryInterface_Test", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        APBMemoryInterface_Sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = APBMemoryInterface_Sequence::type_id::create("rseq", this);
        rseq.start(apb_env.apb_agt.apb_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : APBMemoryInterface_Test
`endif // __APBMEMORYINTERFACE_TEST__SVH
