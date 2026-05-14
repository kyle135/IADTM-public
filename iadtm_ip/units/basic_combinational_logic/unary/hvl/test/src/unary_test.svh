//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Test
//-----------------------------------------------------------------------------
`ifndef __UNARY_TEST_SVH__
    `define __UNARY_TEST_SVH__

class unary_test extends uvm_test;
    typedef unary_test this_type_t;
    `uvm_component_utils (unary_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    unary_environment env;
    unary_config      cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new (string name = "unary_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(unary_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("unary_test", {"Configuration object must be set for ", get_full_name(), ".cfg"});

        env = unary_environment::type_id::create("env", this);
        uvm_config_db#(unary_environment)::set(
            .cntxt      ( this  ),
            .inst_name  ( "env" ),
            .field_name ( "env" ),
            .value      ( env   )
        );
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        unary_sequence rseq;
        begin
            phase.raise_objection(.obj(this));

            rseq = unary_sequence::type_id::create("rseq", this);
            rseq.start(env.agt.sqr);

            phase.drop_objection(.obj(this));
        end
    endtask : run_phase

endclass : unary_test

`endif // __UNARY_TEST_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2020-11-26  (pre-vc)  KDG  Initial skeleton with CamelCase types.
//   v2.0  2026-05-14  934f18b   KDG  Refactored to snake_case to match the
//                                    sibling logical/bit_wise UVM conventions
//                                    and connect to the new unary env.
//-----------------------------------------------------------------------------
