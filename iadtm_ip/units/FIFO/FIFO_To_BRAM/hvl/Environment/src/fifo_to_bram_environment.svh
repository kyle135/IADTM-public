`ifndef __FIFOTOBRAMENVIRONMENT__SVH
    `define __FIFOTOBRAMENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment for fifo_to_bram. Instantiates:
//              - Write agent (active, FIFO side)
//              - Read agent  (passive, BRAM side — monitor only)
//              - Scoreboard
//              Connects monitor analysis ports to the scoreboard.
//-----------------------------------------------------------------------------
class fifo_to_bram_environment extends uvm_env;
    typedef fifo_to_bram_environment this_type_t;
    `uvm_component_utils(fifo_to_bram_environment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_to_bram_config          cfg;
    fifo_to_bram_write_agent      wr_agt;
    fifo_to_bram_read_agent       rd_agt;
    fifo_to_bram_score_board      scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_environment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_environment", {"Configuration must be set for ", get_full_name(), ".cfg"})

        wr_agt = fifo_to_bram_write_agent::type_id::create("wr_agt", this);
        rd_agt = fifo_to_bram_read_agent::type_id::create("rd_agt",  this);
        scb    = fifo_to_bram_score_board::type_id::create("scb",    this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_export);
        rd_agt.mtr.rd_ap.connect(scb.rd_export);
    endfunction : connect_phase

endclass : fifo_to_bram_environment
`endif // __FIFOTOBRAMENVIRONMENT__SVH
