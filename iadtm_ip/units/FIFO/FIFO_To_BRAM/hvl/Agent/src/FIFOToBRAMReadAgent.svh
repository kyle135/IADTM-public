`ifndef __FIFOTOBRAMREADAGENT__SVH
    `define __FIFOTOBRAMREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Passive UVM agent for the BRAM (read) side of FIFO_To_BRAM.
//              Contains only a monitor — no driver or sequencer because the
//              BRAM outputs are driven entirely by the DUT.
//-----------------------------------------------------------------------------
class FIFOToBRAMReadAgent extends uvm_agent;
    typedef FIFOToBRAMReadAgent this_type_t;
    `uvm_component_utils(FIFOToBRAMReadAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOToBRAMConfig                        cfg;
    FIFOToBRAMReadMonitor                   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMReadAgent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMReadAgent", {"Configuration must be set for ", get_full_name(), ".cfg"})

        mtr = FIFOToBRAMReadMonitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : FIFOToBRAMReadAgent
`endif // __FIFOTOBRAMREADAGENT__SVH
