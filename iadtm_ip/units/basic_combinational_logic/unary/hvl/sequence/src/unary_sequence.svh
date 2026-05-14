//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Sequence
//-----------------------------------------------------------------------------
`ifndef __UNARY_SEQUENCE_SVH__
    `define __UNARY_SEQUENCE_SVH__

class unary_sequence extends uvm_sequence#(unary_sequence_item);
    typedef unary_sequence this_type_t;
    `uvm_object_utils(unary_sequence);

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    parameter N = 32;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "unary_sequence");
        super.new(name);
    endfunction: new

    virtual task body();
        unary_sequence_item item;

        // Drive a small fixed batch of random stimulus. Increase as needed
        // for tighter coverage of the reduction operators.
        repeat(32) begin
            item = unary_sequence_item::type_id::create("item");

            start_item(item);
            if (!item.randomize())
                `uvm_fatal("unary_sequence", "Randomization failure")
            finish_item(item);
        end

        // Hit the deterministic corner cases as well so coverage of all-0
        // and all-1 vectors is guaranteed (essential for AND/NAND/OR/NOR).
        begin
            item = unary_sequence_item::type_id::create("item_all_zero");
            start_item(item);
            item.a = '0;
            finish_item(item);
        end
        begin
            item = unary_sequence_item::type_id::create("item_all_one");
            start_item(item);
            item.a = '1;
            finish_item(item);
        end
    endtask : body;

endclass: unary_sequence

`endif // __UNARY_SEQUENCE_SVH__

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Random plus all-0/all-1
//                                   corner-case stimulus for reduction DUTs.
//-----------------------------------------------------------------------------
