// Author: Kyle D. Gilsdorf
`ifndef __BIT_WISE_SEQUENCE_SVH__
    `define __BIT_WISE_SEQUENCE_SVH__
//-----------------------------------------------------------------------------
// Sequence
//-----------------------------------------------------------------------------
class bit_wise_sequence extends uvm_sequence#(bit_wise_sequence_item);
    typedef bit_wise_sequence this_type_t;
    `uvm_object_utils(bit_wise_sequence);

    //-------------------------------------------------------------------------
    //  Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;


    //-------------------------------------------------------------------------
    //  Class Methods
    //-------------------------------------------------------------------------
    //  Constructor: new
    function new(string name = "bit_wise_sequence");
        super.new(name);
    endfunction: new

    // ...existing code...
    virtual task body();
        bit_wise_sequence_item item;

        repeat(15) begin
            item = bit_wise_sequence_item::type_id::create("item");

            start_item(item);
            item.randomize();
            // if (~item.randomize())
            //     `uvm_fatal("bit_wise_sequence", "Randomization failure!!!")

            finish_item(item);
        end
    endtask : body;
    // ...existing code...
endclass: bit_wise_sequence
`endif // __BIT_WISE_SEQUENCE_SVH__