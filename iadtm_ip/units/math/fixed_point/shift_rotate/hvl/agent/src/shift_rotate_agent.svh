`ifndef __SHIFTROTATEAGENT__SVH
    `define __SHIFTROTATEAGENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_agent                                              ║
// ║ Description : UVM agent that encapsulates the sequencer, driver, and        ║
// ║               monitor for the shift_rotate verification environment.         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
class shift_rotate_agent extends uvm_agent;
    typedef shift_rotate_agent this_type_t;
    `uvm_component_utils(shift_rotate_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    shift_rotate_sequencer sqr;
    shift_rotate_driver    drv;
    shift_rotate_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = shift_rotate_sequencer::type_id::create("sqr", this);
        drv = shift_rotate_driver::type_id::create("drv", this);
        mtr = shift_rotate_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : shift_rotate_agent
`endif // __SHIFTROTATEAGENT__SVH
