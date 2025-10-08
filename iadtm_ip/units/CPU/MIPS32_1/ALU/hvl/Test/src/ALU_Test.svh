//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     ALU_Test
// Description:     UVM Test
//-----------------------------------------------------------------------------
`ifndef __ALU_TEST__SVH
    `define __ALU_TEST__SVH
class ALU_Test extends uvm_test;
    typedef ALU_Test this_type_t;
    `uvm_component_utils(ALU_Test)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ALU_Environment alu_env;
    ALU_Config      alu_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ALU_Test", uvm_component parent);
       super.new(name, parent);
    endfunction : new
 
    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        
        alu_env = ALU_Environment::type_id::create("alu_env", this);
        uvm_config_db#(ALU_Environment)::set(.cntxt(this), .inst_name("alu_env" ), .field_name("alu_env"), .value(alu_env)); 

        if (!uvm_config_db#(ALU_Config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal ("ALU_Test", {"Configuration object must be set for ", get_full_name(), ".alu_cfg"});
    end
    endfunction : build_phase

    task run_phase ( uvm_phase phase );
    // Local Task variables.
    ALU_Sequence rseq; // Declare a handle to sequence.
    begin    
        phase.raise_objection(.obj(this));
 
        rseq = ALU_Sequence::type_id::create("rseq", this);

        rseq.start(alu_env.alu_agt.alu_sqr);
 
        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

 endclass : ALU_Test
`endif // __ALU_TEST__SVH