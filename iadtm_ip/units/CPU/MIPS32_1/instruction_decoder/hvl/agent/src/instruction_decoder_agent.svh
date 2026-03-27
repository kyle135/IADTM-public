//----------------------------------------------------------------------------- 
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_agent
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_AGENT__SVH
    `define __INSTRUCTION_DECODER_AGENT__SVH
class instruction_decoder_agent extends uvm_agent;
    typedef instruction_decoder_agent this_type_t;
    `uvm_component_utils(instruction_decoder_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    instruction_decoder_sequencer idec_sqr;
    instruction_decoder_driver    idec_drv;
    instruction_decoder_monitor   idec_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        idec_mon = instruction_decoder_monitor::type_id::create("idec_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            idec_sqr = new("idec_sqr", this);
            idec_drv = instruction_decoder_driver::type_id::create("idec_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            idec_drv.seq_item_port.connect(idec_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : instruction_decoder_agent
`endif // __INSTRUCTION_DECODER_AGENT__SVH
