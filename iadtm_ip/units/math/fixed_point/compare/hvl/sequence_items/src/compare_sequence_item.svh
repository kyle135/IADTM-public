`ifndef __COMPARESEQUENCEITEM__SVH
    `define __COMPARESEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequence item carrying stimulus (a, b, signed_unsigned) and
//              DUT results (gt, eq, lt).
//-----------------------------------------------------------------------------
class compare_sequence_item extends uvm_sequence_item;
    typedef compare_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Stimulus (randomised by sequence, driven by driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] a;
    rand bit [31:0] b;
    rand bit        signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT Results (filled by monitor)
    //-------------------------------------------------------------------------
    bit gt;
    bit eq;
    bit lt;

    `uvm_object_utils_begin(compare_sequence_item)
        `uvm_field_int(a,               UVM_ALL_ON)
        `uvm_field_int(b,               UVM_ALL_ON)
        `uvm_field_int(signed_unsigned, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constructor
    //-------------------------------------------------------------------------
    function new(string name = "compare_sequence_item");
        super.new(name);
    endfunction : new

endclass : compare_sequence_item
`endif // __COMPARESEQUENCEITEM__SVH
