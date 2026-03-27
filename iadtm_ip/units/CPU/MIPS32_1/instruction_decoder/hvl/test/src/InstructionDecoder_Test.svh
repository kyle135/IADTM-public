//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Test
// Description:  UVM Test — builds Environment, creates and starts Sequence.
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_TEST__SVH
    `define __INSTRUCTIONDECODER_TEST__SVH
class InstructionDecoder_Test extends uvm_test;
    typedef InstructionDecoder_Test this_type_t;
    `uvm_component_utils(InstructionDecoder_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionDecoder_Environment idec_env;
    InstructionDecoder_Config      idec_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        idec_env = InstructionDecoder_Environment::type_id::create("idec_env", this);
        uvm_config_db#(InstructionDecoder_Environment)::set(.cntxt(this), .inst_name("idec_env"), .field_name("idec_env"), .value(idec_env));

        if (!uvm_config_db#(InstructionDecoder_Config)::get(this, "", "idec_cfg", idec_cfg))
            `uvm_fatal("InstructionDecoder_Test", {"Configuration object must be set for ", get_full_name(), ".idec_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        InstructionDecoder_Sequence rseq;
    begin
        phase.raise_objection(.obj(this));

        rseq = InstructionDecoder_Sequence::type_id::create("rseq", this);
        rseq.start(idec_env.idec_agt.idec_sqr);

        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : InstructionDecoder_Test
`endif // __INSTRUCTIONDECODER_TEST__SVH
