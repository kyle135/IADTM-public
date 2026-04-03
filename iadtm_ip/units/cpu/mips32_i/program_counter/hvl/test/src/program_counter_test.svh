//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_TEST__SVH
    `define __PROGRAM_COUNTER_TEST__SVH
class program_counter_test extends uvm_test;
    typedef program_counter_test this_type_t;
    `uvm_component_utils(program_counter_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    program_counter_environment pc_env;
    program_counter_config      pc_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        pc_env = program_counter_environment::type_id::create("pc_env", this);
        uvm_config_db#(program_counter_environment)::set(.cntxt(this), .inst_name("pc_env"), .field_name("pc_env"), .value(pc_env));

        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_test", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        program_counter_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = program_counter_sequence::type_id::create("rseq", this);
        rseq.start(pc_env.pc_agt.pc_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : program_counter_test
`endif // __PROGRAM_COUNTER_TEST__SVH
