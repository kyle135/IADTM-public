//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
//-----------------------------------------------------------------------------
`ifndef __LOGICAL_TEST_SVH__
    `define __LOGICAL_TEST_SVH__
class logical_test extends uvm_test;
    typedef logical_test this_type_t;
    `uvm_component_utils(logical_test)
    
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    logical_environment  env;
    logical_config       cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "logical_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        
        env = logical_environment::type_id::create("env", this);
        uvm_config_db#(logical_environment)::set(
            .cntxt      ( this  ), 
            .inst_name  ( "env" ), 
            .field_name ( "env" ), 
            .value      ( env   )
        );

        if (!uvm_config_db#(logical_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("logical_test", {"Configuration object must be set for ", get_full_name(), ".cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        logical_sequence rseq;
        begin
            phase.raise_objection(.obj(this));

            rseq = logical_sequence::type_id::create("rseq", this);
            rseq.start(env.agt.sqr);

            phase.drop_objection(.obj(this));
        end
    endtask : run_phase

endclass : logical_test
`endif // __LOGICAL_TEST_SVH__