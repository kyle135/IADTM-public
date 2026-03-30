//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_test
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_TEST__SVH
    `define __INSTRUCTION_DECODER_TEST__SVH
class instruction_decoder_test extends uvm_test;
    typedef instruction_decoder_test this_type_t;
    `uvm_component_utils(instruction_decoder_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    instruction_decoder_environment idec_env;
    instruction_decoder_config      idec_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        idec_env = instruction_decoder_environment::type_id::create("idec_env", this);
        uvm_config_db#(instruction_decoder_environment)::set(.cntxt(this), .inst_name("idec_env"), .field_name("idec_env"), .value(idec_env));

        if (!uvm_config_db#(instruction_decoder_config)::get(this, "", "idec_cfg", idec_cfg))
            `uvm_fatal("instruction_decoder_test", {"Configuration object must be set for ", get_full_name(), ".idec_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        instruction_decoder_sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = instruction_decoder_sequence::type_id::create("rseq", this);
        rseq.start(idec_env.idec_agt.idec_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : instruction_decoder_test
`endif // __INSTRUCTION_DECODER_TEST__SVH
