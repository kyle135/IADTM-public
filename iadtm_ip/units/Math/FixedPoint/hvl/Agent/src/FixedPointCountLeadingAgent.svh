`ifndef __FIXEDPOINTCOUNTLEADINGAGENT__SVH
    `define __FIXEDPOINTCOUNTLEADINGAGENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingAgent                                   ║
// ║ Description : UVM agent that encapsulates the sequencer, driver, and        ║
// ║               monitor for the FixedPointCountLeading verification           ║
// ║               environment.                                                  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointCountLeadingAgent extends uvm_agent;
    typedef FixedPointCountLeadingAgent this_type_t;
    `uvm_component_utils(FixedPointCountLeadingAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FixedPointCountLeadingSequencer sqr;
    FixedPointCountLeadingDriver    drv;
    FixedPointCountLeadingMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FixedPointCountLeadingSequencer::type_id::create("sqr", this);
        drv = FixedPointCountLeadingDriver::type_id::create("drv", this);
        mtr = FixedPointCountLeadingMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FixedPointCountLeadingAgent
`endif // __FIXEDPOINTCOUNTLEADINGAGENT__SVH
