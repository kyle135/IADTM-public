`ifndef __FIFOTOBRAMWRITEAGENT__SVH
    `define __FIFOTOBRAMWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Active UVM agent for the FIFO (write) side of FIFO_To_BRAM.
//              Contains a sequencer, driver, and monitor. The driver emulates
//              an upstream FIFO presenting data and the monitor captures
//              accepted read transactions.
//-----------------------------------------------------------------------------
class FIFOToBRAMWriteAgent extends uvm_agent;
    typedef FIFOToBRAMWriteAgent this_type_t;
    `uvm_component_utils(FIFOToBRAMWriteAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOToBRAMConfig                        cfg;
    FIFOToBRAMWriteSequencer                sqr;
    FIFOToBRAMWriteDriver                   drv;
    FIFOToBRAMWriteMonitor                  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMWriteAgent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMWriteAgent", {"Configuration must be set for ", get_full_name(), ".cfg"})

        sqr = FIFOToBRAMWriteSequencer::type_id::create("sqr", this);
        drv = FIFOToBRAMWriteDriver::type_id::create("drv", this);
        mtr = FIFOToBRAMWriteMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FIFOToBRAMWriteAgent
`endif // __FIFOTOBRAMWRITEAGENT__SVH
