//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     alu_test
// Description:     UVM Test
//-----------------------------------------------------------------------------
`ifndef __ALU_TEST__SVH
    `define __ALU_TEST__SVH
class alu_test extends uvm_test;
    typedef alu_test this_type_t;
    `uvm_component_utils(alu_test)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    alu_environment alu_env;
    alu_config      alu_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "alu_test", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        
        alu_env = alu_environment::type_id::create("alu_env", this);
        uvm_config_db#(alu_environment)::set(.cntxt(this), .inst_name("alu_env" ), .field_name("alu_env"), .value(alu_env)); 

        if (!uvm_config_db#(alu_config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal ("alu_test", {"Configuration object must be set for ", get_full_name(), ".alu_cfg"});
    end
    endfunction : build_phase

    task run_phase ( uvm_phase phase );
    // Local Task variables.
    alu_sequence rseq; // Declare a handle to sequence.
    begin    
        phase.raise_objection(.obj(this));
 
        rseq = alu_sequence::type_id::create("rseq", this);

        rseq.start(alu_env.alu_agt.alu_sqr);
 
        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

 endclass : alu_test
`endif // __ALU_TEST__SVH