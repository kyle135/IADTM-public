//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Sequence Items
//-----------------------------------------------------------------------------
`ifndef LOGICAL_SEQUENCE_ITEM_SVH__
    `define LOGICAL_SEQUENCE_ITEM_SVH__
class logical_sequence_item extends uvm_sequence_item;
    typedef logical_sequence_item this_type_t;
    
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
        
    `uvm_object_utils(logical_sequence_item)


    //-------------------------------------------------------------------------    
    // Constraints
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "logical_sequence_item");
        super.new(name);
    endfunction: new

    // ...existing code...
endclass: logical_sequence_item
`endif // LOGICAL_SEQUENCE_ITEM_SVH__