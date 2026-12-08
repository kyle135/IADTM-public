//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Sequence Items
//-----------------------------------------------------------------------------
`ifndef BIT_WISE_SEQUENCE_ITEM_SVH__
    `define BIT_WISE_SEQUENCE_ITEM_SVH__
class bit_wise_sequence_item extends uvm_sequence_item;
    typedef bit_wise_sequence_item this_type_t;
    
    //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter N = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    rand logic [N-1:0] a;
    rand logic [N-1:0] b;
    rand logic         c;
        
    `uvm_object_utils(bit_wise_sequence_item)


    //-------------------------------------------------------------------------    
    // Constraints
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "bit_wise_sequence_item");
        super.new(name);
    endfunction: new

    // ...existing code...
endclass: bit_wise_sequence_item
`endif // BIT_WISE_SEQUENCE_ITEM_SVH__