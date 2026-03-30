`ifndef __FIFOTOBRAMWRITEAGENT__SVH
    `define __FIFOTOBRAMWRITEAGENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Active UVM agent for the FIFO (write) side of fifo_to_bram.
//              Contains a sequencer, driver, and monitor. The driver emulates
//              an upstream FIFO presenting data and the monitor captures
//              accepted read transactions.
//-----------------------------------------------------------------------------
class fifo_to_bram_write_agent extends uvm_agent;
    typedef fifo_to_bram_write_agent this_type_t;
    `uvm_component_utils(fifo_to_bram_write_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_to_bram_config                        cfg;
    FIFOToBRAMWriteSequencer                sqr;
    fifo_to_bram_write_driver                   drv;
    fifo_to_bram_write_monitor                  mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_write_agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_write_agent", {"Configuration must be set for ", get_full_name(), ".cfg"})

        sqr = FIFOToBRAMWriteSequencer::type_id::create("sqr", this);
        drv = fifo_to_bram_write_driver::type_id::create("drv", this);
        mtr = fifo_to_bram_write_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : fifo_to_bram_write_agent
`endif // __FIFOTOBRAMWRITEAGENT__SVH
