//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//
//-----------------------------------------------------------------------------
`ifndef __BIT_WISE_TEST_SVH__
    `define __BIT_WISE_TEST_SVH__
class bit_wise_test extends uvm_test;
    typedef bit_wise_test this_type_t;
    `uvm_component_utils(bit_wise_test)
    
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    bit_wise_environment  env;
    bit_wise_config       cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "bit_wise_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        
        env = bit_wise_environment::type_id::create("env", this);
        uvm_config_db#(bit_wise_environment)::set(
            .cntxt      ( this  ), 
            .inst_name  ( "env" ), 
            .field_name ( "env" ), 
            .value      ( env   )
        );

        if (!uvm_config_db#(bit_wise_config)::get(this, "", "cfg", cfg))
            `uvm_fatal ("bit_wise_test", {"Configuration object must be set for ", get_full_name(), ".cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        bit_wise_sequence rseq;
        begin
            phase.raise_objection(.obj(this));

            rseq = bit_wise_sequence::type_id::create("rseq", this);
            rseq.start(env.agt.sqr);

            phase.drop_objection(.obj(this));
        end
    endtask : run_phase

endclass : bit_wise_test
`endif // __BIT_WISE_TEST_SVH__