`ifndef __COMPARESEQUENCE__SVH
    `define __COMPARESEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Two test sequences for the compare verification environment.
//
//              CompareDirectedSequence — hand-picked boundary/corner-case
//              vectors covering unsigned and signed comparison edge cases.
//
//              CompareRandomSequence — configurable number of fully random
//              stimulus vectors with randomised signed_unsigned mode.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence
//---------------------------------------------------------------------------
class CompareDirectedSequence extends uvm_sequence #(compare_sequence_item);
    typedef CompareDirectedSequence this_type_t;
    `uvm_object_utils(CompareDirectedSequence)

    function new(string name = "CompareDirectedSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _a, bit [31:0] _b, bit _su);
        compare_sequence_item item;
        item = compare_sequence_item::type_id::create("item");
        start_item(item);
        item.a               = _a;
        item.b               = _b;
        item.signed_unsigned = _su;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── Unsigned comparisons ────────────────────────────────
        send(32'h00000000, 32'h00000000, 1'b0);   // eq
        send(32'h00000001, 32'h00000000, 1'b0);   // gt
        send(32'h00000000, 32'h00000001, 1'b0);   // lt
        send(32'hFFFFFFFF, 32'h00000000, 1'b0);   // gt (max vs 0)
        send(32'h00000000, 32'hFFFFFFFF, 1'b0);   // lt (0 vs max)
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0);   // eq (max vs max)
        send(32'h80000000, 32'h7FFFFFFF, 1'b0);   // gt unsigned (MSB set > MSB clear)
        send(32'h7FFFFFFF, 32'h80000000, 1'b0);   // lt unsigned
        send(32'hDEADBEEF, 32'hCAFEBABE, 1'b0);   // gt
        send(32'hCAFEBABE, 32'hDEADBEEF, 1'b0);   // lt

        // ── Signed comparisons ──────────────────────────────────
        send(32'h00000000, 32'h00000000, 1'b1);   // eq (0 == 0)
        send(32'h00000001, 32'hFFFFFFFF, 1'b1);   // gt (+1 > -1)
        send(32'hFFFFFFFF, 32'h00000001, 1'b1);   // lt (-1 < +1)
        send(32'h80000000, 32'h7FFFFFFF, 1'b1);   // lt (-2^31 < +2^31-1)
        send(32'h7FFFFFFF, 32'h80000000, 1'b1);   // gt (+2^31-1 > -2^31)
        send(32'h80000000, 32'h80000000, 1'b1);   // eq (-2^31 == -2^31)
        send(32'hFFFFFFFF, 32'hFFFFFFFE, 1'b1);   // gt (-1 > -2)
        send(32'hFFFFFFFE, 32'hFFFFFFFF, 1'b1);   // lt (-2 < -1)
        send(32'h80000001, 32'h80000000, 1'b1);   // gt (-2^31+1 > -2^31)
        send(32'h7FFFFFFE, 32'h7FFFFFFF, 1'b1);   // lt

        // ── Mixed: same values, different signed_unsigned ───────
        send(32'h80000000, 32'h00000001, 1'b0);   // gt unsigned
        send(32'h80000000, 32'h00000001, 1'b1);   // lt signed
    endtask : body

endclass : CompareDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence
//---------------------------------------------------------------------------
class CompareRandomSequence extends uvm_sequence #(compare_sequence_item);
    typedef CompareRandomSequence this_type_t;
    `uvm_object_utils(CompareRandomSequence)

    int num_tests = 1000;

    function new(string name = "CompareRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        compare_sequence_item item;
        repeat (num_tests) begin
            item = compare_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("CompareRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : CompareRandomSequence
`endif // __COMPARESEQUENCE__SVH
