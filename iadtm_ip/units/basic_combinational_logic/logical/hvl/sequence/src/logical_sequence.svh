// Author: Kyle D. Gilsdorf
`ifndef __LOGICAL_SEQUENCE_SVH__
    `define __LOGICAL_SEQUENCE_SVH__
//-----------------------------------------------------------------------------
// Sequence
//-----------------------------------------------------------------------------
class logical_sequence extends uvm_sequence#(logical_sequence_item);
    typedef logical_sequence this_type_t;
    `uvm_object_utils(logical_sequence);

    //-------------------------------------------------------------------------
    //  Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;


    //-------------------------------------------------------------------------
    //  Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "logical_sequence");
        super.new(name);
    endfunction: new

    // ...existing code...
    virtual task body();
        logical_sequence_item item;

        repeat(15) begin
            item = logical_sequence_item::type_id::create("item");

            start_item(item);
            item.randomize();
            // if (~item.randomize())
            //     `uvm_fatal("logical_sequence", "Randomization failure!!!")

            finish_item(item);
        end
    endtask : body;
    // ...existing code...
endclass: logical_sequence
`endif // __LOGICAL_SEQUENCE_SVH__