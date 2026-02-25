`ifndef __FIXEDPOINTADDSUBTRACTAGENT__SVH
    `define __FIXEDPOINTADDSUBTRACTAGENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointAddSubtractAgent                                    ║
// ║ Description : UVM agent that encapsulates the sequencer, driver, and        ║
// ║               monitor for the FixedPointAddSubtract verification env.       ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class FixedPointAddSubtractAgent extends uvm_agent;
    typedef FixedPointAddSubtractAgent this_type_t;
    `uvm_component_utils(FixedPointAddSubtractAgent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FixedPointAddSubtractSequencer sqr;
    FixedPointAddSubtractDriver    drv;
    FixedPointAddSubtractMonitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = FixedPointAddSubtractSequencer::type_id::create("sqr", this);
        drv = FixedPointAddSubtractDriver::type_id::create("drv", this);
        mtr = FixedPointAddSubtractMonitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : FixedPointAddSubtractAgent
`endif // __FIXEDPOINTADDSUBTRACTAGENT__SVH
