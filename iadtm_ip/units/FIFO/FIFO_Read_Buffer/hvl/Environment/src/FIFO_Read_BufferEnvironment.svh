`ifndef __FIFO_READ_BUFFERENVIRONMENT__SVH
    `define __FIFO_READ_BUFFERENVIRONMENT__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM environment for FIFO_Read_Buffer. Instantiates write and
//              read agents plus scoreboard, wiring their analysis ports.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferEnvironment extends uvm_env;
    typedef FIFO_Read_BufferEnvironment this_type_t;
    `uvm_component_utils(FIFO_Read_BufferEnvironment)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_Read_BufferConfig     cfg;
    FIFO_Read_BufferWriteAgent wr_agt;
    FIFO_Read_BufferReadAgent  rd_agt;
    FIFO_Read_BufferScoreBoard scb;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal(get_name(), "Failed to get FIFO_Read_BufferConfig from config_db")

        wr_agt = FIFO_Read_BufferWriteAgent::type_id::create("wr_agt", this);
        rd_agt = FIFO_Read_BufferReadAgent::type_id::create("rd_agt", this);
        scb    = FIFO_Read_BufferScoreBoard::type_id::create("scb",    this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        wr_agt.mtr.wr_ap.connect(scb.wr_imp);
        rd_agt.mtr.rd_ap.connect(scb.rd_imp);
    endfunction : connect_phase

endclass : FIFO_Read_BufferEnvironment
`endif // __FIFO_READ_BUFFERENVIRONMENT__SVH
