//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_TEST__SVH
    `define __REGISTERS_TEST__SVH
class Registers_Test extends uvm_test;
    typedef Registers_Test this_type_t;
    `uvm_component_utils(Registers_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    Registers_Environment reg_env;
    Registers_Config      reg_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        reg_env = Registers_Environment::type_id::create("reg_env", this);
        uvm_config_db#(Registers_Environment)::set(.cntxt(this), .inst_name("reg_env"), .field_name("reg_env"), .value(reg_env));

        if (!uvm_config_db#(Registers_Config)::get(this, "", "reg_cfg", reg_cfg))
            `uvm_fatal("Registers_Test", {"Configuration object must be set for ", get_full_name(), ".reg_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        Registers_Sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = Registers_Sequence::type_id::create("rseq", this);
        rseq.start(reg_env.reg_agt.reg_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : Registers_Test
`endif // __REGISTERS_TEST__SVH
