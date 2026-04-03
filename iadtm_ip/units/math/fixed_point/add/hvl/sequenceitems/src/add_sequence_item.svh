`ifndef __ADDSEQUENCEITEM__SVH
    `define __ADDSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequence item that carries both stimulus (a, b, ci) and
//              results from all 7 adder architectures (c[], co[]).
//              Stimulus fields are randomisable; result fields are filled
//              by the monitor after combinational propagation.
//-----------------------------------------------------------------------------
class add_sequence_item extends uvm_sequence_item;
    typedef add_sequence_item this_type_t;

    localparam int NUM_ADDERS = 7;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;
    rand bit [31:0] b;
    rand bit        ci;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //   [0] ripple_carry_add          [1] carry_look_ahead_add
    //   [2] block_carry_look_ahead_add  [3] carry_skip_add
    //   [4] carry_save_add            [5] carry_select_add
    //   [6] carry_look_ahead_generator
    //-------------------------------------------------------------------------
    bit [31:0] c  [NUM_ADDERS];
    bit        co [NUM_ADDERS];

    `uvm_object_utils_begin(add_sequence_item)
        `uvm_field_int(a,  UVM_ALL_ON)
        `uvm_field_int(b,  UVM_ALL_ON)
        `uvm_field_int(ci, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "add_sequence_item");
        super.new(name);
    endfunction : new

endclass : add_sequence_item
`endif // __ADDSEQUENCEITEM__SVH
