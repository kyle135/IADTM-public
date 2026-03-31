//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_TEST__SVH
    `define __APBMEMORYINTERFACE_TEST__SVH
class apb_memory_interface_test extends uvm_test;
    typedef apb_memory_interface_test this_type_t;
    `uvm_component_utils(apb_memory_interface_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_memory_interface_environment apb_env;
    apb_memory_interface_config      apb_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        apb_env = apb_memory_interface_environment::type_id::create("apb_env", this);
        uvm_config_db#(apb_memory_interface_environment)::set(
            .cntxt(this), .inst_name("apb_env"),
            .field_name("apb_env"), .value(apb_env));

        if (!uvm_config_db#(apb_memory_interface_config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("apb_memory_interface_test", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        apb_memory_interface_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = apb_memory_interface_sequence::type_id::create("rseq", this);
        rseq.start(apb_env.apb_agt.apb_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : apb_memory_interface_test
`endif // __APBMEMORYINTERFACE_TEST__SVH
