`ifndef __ADDSEQUENCE__SVH
    `define __ADDSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Two test sequences for the adder verification environment.
//
//              AddDirectedSequence — 20 hand-picked boundary / corner-case
//              stimulus vectors (all-zeros, all-ones, MSB patterns, etc.).
//
//              AddRandomSequence — configurable number of fully random
//              stimulus vectors for statistical coverage.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence — boundary / corner-case stimulus
//---------------------------------------------------------------------------
class AddDirectedSequence extends uvm_sequence #(add_sequence_item);
    typedef AddDirectedSequence this_type_t;
    `uvm_object_utils(AddDirectedSequence)

    function new(string name = "AddDirectedSequence");
        super.new(name);
    endfunction : new

    // Helper: create, constrain, and send one item
    task send(bit [31:0] _a, bit [31:0] _b, bit _ci);
        add_sequence_item item;
        item = add_sequence_item::type_id::create("item");
        start_item(item);
        item.a  = _a;
        item.b  = _b;
        item.ci = _ci;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── Zero / identity ─────────────────────────────────────
        send(32'h00000000, 32'h00000000, 1'b0);   //  0 + 0
        send(32'h00000000, 32'h00000000, 1'b1);   //  0 + 0 + 1
        send(32'h00000001, 32'h00000000, 1'b0);   //  1 + 0
        send(32'h00000001, 32'h00000001, 1'b0);   //  1 + 1

        // ── All-ones / overflow ─────────────────────────────────
        send(32'hFFFFFFFF, 32'h00000001, 1'b0);   //  max + 1 (carry)
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0);   //  max + max
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1);   //  max + max + 1
        send(32'h00000000, 32'hFFFFFFFF, 1'b0);   //  0 + max
        send(32'h00000000, 32'hFFFFFFFF, 1'b1);   //  0 + max + 1 (carry)

        // ── MSB / sign-bit patterns ─────────────────────────────
        send(32'h80000000, 32'h80000000, 1'b0);   //  MSB + MSB
        send(32'h80000000, 32'h7FFFFFFF, 1'b0);   //  MSB + ~MSB
        send(32'h80000000, 32'h7FFFFFFF, 1'b1);   //  MSB + ~MSB + 1
        send(32'h7FFFFFFF, 32'h00000001, 1'b0);   //  max_pos + 1 (signed OV)
        send(32'h7FFFFFFF, 32'h7FFFFFFF, 1'b0);   //  max_pos + max_pos

        // ── Alternating bit patterns ────────────────────────────
        send(32'hAAAAAAAA, 32'h55555555, 1'b0);   //  AA..A + 55..5 = FF..F
        send(32'h55555555, 32'hAAAAAAAA, 1'b1);   //  55..5 + AA..A + 1 = carry

        // ── Arbitrary / smoke patterns ──────────────────────────
        send(32'h12345678, 32'h9ABCDEF0, 1'b0);
        send(32'hDEADBEEF, 32'hCAFEBABE, 1'b0);
        send(32'hFFFFFFFE, 32'h00000001, 1'b0);   //  almost_max + 1
        send(32'hFFFFFFFE, 32'h00000001, 1'b1);   //  almost_max + 1 + 1 (carry)
    endtask : body

endclass : AddDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence — configurable random stimulus
//---------------------------------------------------------------------------
class AddRandomSequence extends uvm_sequence #(add_sequence_item);
    typedef AddRandomSequence this_type_t;
    `uvm_object_utils(AddRandomSequence)

    int num_tests = 1000;

    function new(string name = "AddRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        add_sequence_item item;
        repeat (num_tests) begin
            item = add_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("AddRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : AddRandomSequence
`endif // __ADDSEQUENCE__SVH
