//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Sequence Item
//-----------------------------------------------------------------------------
`ifndef __UNARY_SEQUENCE_ITEM_SVH__
    `define __UNARY_SEQUENCE_ITEM_SVH__

class unary_sequence_item extends uvm_sequence_item;
    typedef unary_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter N = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    rand logic [N-1:0] a;   // Input vector
    rand logic         c;   // 1-bit reduction result

    `uvm_object_utils(unary_sequence_item)

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "unary_sequence_item");
        super.new(name);
    endfunction: new

endclass: unary_sequence_item

`endif // __UNARY_SEQUENCE_ITEM_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Sequence item with a
//                                   randomisable N-bit input and 1-bit output.
//-----------------------------------------------------------------------------
