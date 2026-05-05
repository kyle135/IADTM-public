//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_TEST__SVH
    `define __COPROCESSOR_1_TEST__SVH
class coprocessor_1_test extends uvm_test;
    typedef coprocessor_1_test this_type_t;
    `uvm_component_utils(coprocessor_1_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    coprocessor_1_environment cp1_env;
    coprocessor_1_config      cp1_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        cp1_env = coprocessor_1_environment::type_id::create("cp1_env", this);
        uvm_config_db#(coprocessor_1_environment)::set(.cntxt(this), .inst_name("cp1_env"), .field_name("cp1_env"), .value(cp1_env));

        if (!uvm_config_db#(coprocessor_1_config)::get(this, "", "cp1_cfg", cp1_cfg))
            `uvm_fatal("coprocessor_1_test", {"Configuration object must be set for ", get_full_name(), ".cp1_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        coprocessor_1_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = coprocessor_1_sequence::type_id::create("rseq", this);
        rseq.start(cp1_env.cp1_agt.cp1_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : coprocessor_1_test
`endif // __COPROCESSOR_1_TEST__SVH
