//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_TEST__SVH
    `define __PROGRAMCOUNTER_TEST__SVH
class ProgramCounter_Test extends uvm_test;
    typedef ProgramCounter_Test this_type_t;
    `uvm_component_utils(ProgramCounter_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ProgramCounter_Environment pc_env;
    ProgramCounter_Config      pc_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        pc_env = ProgramCounter_Environment::type_id::create("pc_env", this);
        uvm_config_db#(ProgramCounter_Environment)::set(.cntxt(this), .inst_name("pc_env"), .field_name("pc_env"), .value(pc_env));

        if (!uvm_config_db#(ProgramCounter_Config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("ProgramCounter_Test", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        ProgramCounter_Sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = ProgramCounter_Sequence::type_id::create("rseq", this);
        rseq.start(pc_env.pc_agt.pc_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : ProgramCounter_Test
`endif // __PROGRAMCOUNTER_TEST__SVH
