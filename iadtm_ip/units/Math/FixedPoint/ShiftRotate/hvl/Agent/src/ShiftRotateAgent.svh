`ifndef __SHIFTROTATEAGENT__SVH
    `define __SHIFTROTATEAGENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : ShiftRotateAgent                                              ║
// ║ Description : UVM agent that encapsulates the sequencer, driver, and        ║
// ║               monitor for the ShiftRotate verification environment.         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class ShiftRotateAgent extends uvm_agent;
    typedef ShiftRotateAgent this_type_t;
    `uvm_component_utils(ShiftRotateAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    ShiftRotateSequencer sqr;
    ShiftRotateDriver    drv;
    ShiftRotateMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = ShiftRotateSequencer::type_id::create("sqr", this);
        drv = ShiftRotateDriver::type_id::create("drv", this);
        mtr = ShiftRotateMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : ShiftRotateAgent
`endif // __SHIFTROTATEAGENT__SVH
