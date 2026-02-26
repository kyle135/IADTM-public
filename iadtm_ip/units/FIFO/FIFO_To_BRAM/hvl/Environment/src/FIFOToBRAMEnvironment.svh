`ifndef __FIFOTOBRAMENVIRONMENT__SVH
    `define __FIFOTOBRAMENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment for FIFO_To_BRAM. Instantiates:
//              - Write agent (active, FIFO side)
//              - Read agent  (passive, BRAM side — monitor only)
//              - Scoreboard
//              Connects monitor analysis ports to the scoreboard.
//-----------------------------------------------------------------------------
class FIFOToBRAMEnvironment extends uvm_env;
    typedef FIFOToBRAMEnvironment this_type_t;
    `uvm_component_utils(FIFOToBRAMEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFOToBRAMConfig          cfg;
    FIFOToBRAMWriteAgent      wr_agt;
    FIFOToBRAMReadAgent       rd_agt;
    FIFOToBRAMScoreBoard      scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFOToBRAMEnvironment", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMEnvironment", {"Configuration must be set for ", get_full_name(), ".cfg"})

        wr_agt = FIFOToBRAMWriteAgent::type_id::create("wr_agt", this);
        rd_agt = FIFOToBRAMReadAgent::type_id::create("rd_agt",  this);
        scb    = FIFOToBRAMScoreBoard::type_id::create("scb",    this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_export);
        rd_agt.mtr.rd_ap.connect(scb.rd_export);
    endfunction : connect_phase

endclass : FIFOToBRAMEnvironment
`endif // __FIFOTOBRAMENVIRONMENT__SVH
