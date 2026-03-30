`ifndef __DIVIDESEQUENCEITEM__SVH
    `define __DIVIDESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequence item carrying stimulus (a, b, signed_unsigned) and
//              DUT result (c) for the divide module.
//-----------------------------------------------------------------------------
class divide_sequence_item extends uvm_sequence_item;
    typedef divide_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;
    rand bit [31:0] b;
    rand bit        signed_unsigned;

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_nonzero_b { b != 0; }

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit [63:0] c;

    `uvm_object_utils_begin(divide_sequence_item)
        `uvm_field_int(a,               UVM_ALL_ON)
        `uvm_field_int(b,               UVM_ALL_ON)
        `uvm_field_int(signed_unsigned, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "divide_sequence_item");
        super.new(name);
    endfunction : new

endclass : divide_sequence_item
`endif // __DIVIDESEQUENCEITEM__SVH
