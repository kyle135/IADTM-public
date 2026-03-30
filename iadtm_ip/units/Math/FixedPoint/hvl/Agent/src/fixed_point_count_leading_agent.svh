`ifndef __FIXEDPOINTCOUNTLEADINGAGENT__SVH
    `define __FIXEDPOINTCOUNTLEADINGAGENT__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_agent                                   ║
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
class fixed_point_count_leading_agent extends uvm_agent;
    typedef fixed_point_count_leading_agent this_type_t;
    `uvm_component_utils(fixed_point_count_leading_agent)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fixed_point_count_leading_sequencer sqr;
    fixed_point_count_leading_driver    drv;
    fixed_point_count_leading_monitor   mtr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sqr = fixed_point_count_leading_sequencer::type_id::create("sqr", this);
        drv = fixed_point_count_leading_driver::type_id::create("drv", this);
        mtr = fixed_point_count_leading_monitor::type_id::create("mtr", this);
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction : connect_phase

endclass : fixed_point_count_leading_agent
`endif // __FIXEDPOINTCOUNTLEADINGAGENT__SVH
