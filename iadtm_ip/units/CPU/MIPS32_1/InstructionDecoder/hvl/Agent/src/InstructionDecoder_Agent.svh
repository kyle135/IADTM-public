//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Agent
// Description:  UVM Agent — instantiates Sequencer, Driver, and Monitor.
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_AGENT__SVH
    `define __INSTRUCTIONDECODER_AGENT__SVH
class InstructionDecoder_Agent extends uvm_agent;
    typedef InstructionDecoder_Agent this_type_t;
    `uvm_component_utils(InstructionDecoder_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionDecoder_Sequencer idec_sqr;
    InstructionDecoder_Driver    idec_drv;
    InstructionDecoder_Monitor   idec_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        idec_sqr = new("idec_sqr", this);
        idec_drv = InstructionDecoder_Driver::type_id::create("idec_drv", this);
        idec_mon = InstructionDecoder_Monitor::type_id::create("idec_mon", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        idec_drv.seq_item_port.connect(idec_sqr.seq_item_export);
    endfunction : connect_phase

endclass : InstructionDecoder_Agent
`endif // __INSTRUCTIONDECODER_AGENT__SVH
