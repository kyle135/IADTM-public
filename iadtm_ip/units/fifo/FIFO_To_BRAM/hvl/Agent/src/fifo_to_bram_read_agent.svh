`ifndef __FIFOTOBRAMREADAGENT__SVH
    `define __FIFOTOBRAMREADAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Passive UVM agent for the BRAM (read) side of fifo_to_bram.
//              Contains only a monitor — no driver or sequencer because the
//              BRAM outputs are driven entirely by the DUT.
//-----------------------------------------------------------------------------
class fifo_to_bram_read_agent extends uvm_agent;
    typedef fifo_to_bram_read_agent this_type_t;
    `uvm_component_utils(fifo_to_bram_read_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_to_bram_config                        cfg;
    fifo_to_bram_read_monitor                   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_read_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_read_agent", {"Configuration must be set for ", get_full_name(), ".cfg"})

        mtr = fifo_to_bram_read_monitor::type_id::create("mtr", this);
    endfunction : build_phase

endclass : fifo_to_bram_read_agent
`endif // __FIFOTOBRAMREADAGENT__SVH
