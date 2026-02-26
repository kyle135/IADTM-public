//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Agent
// Description:  UVM Agent for MIPS32_1 top-level verification (ACTIVE).
//               Instantiates Sequencer, Driver, and Monitor.
//               Supports UVM_ACTIVE / UVM_PASSIVE via get_is_active().
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_AGENT__SVH
    `define __MIPS32_1_AGENT__SVH
class MIPS32_1_Agent extends uvm_agent;
    typedef MIPS32_1_Agent this_type_t;
    `uvm_component_utils(MIPS32_1_Agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    MIPS32_1_Sequencer mips_sqr;
    MIPS32_1_Driver    mips_drv;
    MIPS32_1_Monitor   mips_mon;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Agent", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Monitor is always created (active or passive).
        mips_mon = MIPS32_1_Monitor::type_id::create("mips_mon", this);
        // Driver and sequencer only created when agent is ACTIVE.
        if (get_is_active() == UVM_ACTIVE) begin
            mips_sqr = new("mips_sqr", this);
            mips_drv = MIPS32_1_Driver::type_id::create("mips_drv", this);
        end
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (get_is_active() == UVM_ACTIVE) begin
            mips_drv.seq_item_port.connect(mips_sqr.seq_item_export);
        end
    endfunction : connect_phase

endclass : MIPS32_1_Agent
`endif // __MIPS32_1_AGENT__SVH
