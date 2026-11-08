//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_test.svh
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_TEST__SVH
    `define __COPROCESSOR_0_TEST__SVH
class coprocessor_0_test extends uvm_test;
    typedef coprocessor_0_test this_type_t;
    `uvm_component_utils(coprocessor_0_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    coprocessor_0_environment cp0_env;
    coprocessor_0_config      cp0_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        cp0_env = coprocessor_0_environment::type_id::create("cp0_env", this);
        uvm_config_db#(coprocessor_0_environment)::set(.cntxt(this), .inst_name("cp0_env"), .field_name("cp0_env"), .value(cp0_env));

        if (!uvm_config_db#(coprocessor_0_config)::get(this, "", "cp0_cfg", cp0_cfg))
            `uvm_fatal("coprocessor_0_test", {"Configuration object must be set for ", get_full_name(), ".cp0_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
    coprocessor_0_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = coprocessor_0_sequence::type_id::create("rseq", this);
        rseq.start(cp0_env.cp0_agt.cp0_sqr);
        // Let the monitor sample the last driven cycle before the run ends.
        repeat (3) @(posedge cp0_env.cp0_agt.cp0_drv.cp0_intf.i_clk);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : coprocessor_0_test
`endif // __COPROCESSOR_0_TEST__SVH
