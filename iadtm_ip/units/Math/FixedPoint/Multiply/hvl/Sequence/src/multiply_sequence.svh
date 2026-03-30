`ifndef __MULTIPLYSEQUENCE__SVH
    `define __MULTIPLYSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Two test sequences for the multiply verification environment.
//
//              MultiplyDirectedSequence — hand-picked boundary/corner-case
//              vectors covering unsigned and signed multiplication edge cases.
//
//              MultiplyRandomSequence — configurable number of fully random
//              stimulus vectors with randomised signed_unsigned mode.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence
//---------------------------------------------------------------------------
class MultiplyDirectedSequence extends uvm_sequence #(multiply_sequence_item);
    typedef MultiplyDirectedSequence this_type_t;
    `uvm_object_utils(MultiplyDirectedSequence)

    function new(string name = "MultiplyDirectedSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _a, bit [31:0] _b, bit _su);
        multiply_sequence_item item;
        item = multiply_sequence_item::type_id::create("item");
        start_item(item);
        item.a               = _a;
        item.b               = _b;
        item.signed_unsigned = _su;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── Unsigned multiplications ────────────────────────────
        send(32'h00000000, 32'h00000000, 1'b0);   // 0 * 0 = 0
        send(32'h00000001, 32'h00000001, 1'b0);   // 1 * 1 = 1
        send(32'h00000000, 32'hFFFFFFFF, 1'b0);   // 0 * max = 0
        send(32'hFFFFFFFF, 32'h00000000, 1'b0);   // max * 0 = 0
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0);   // max * max
        send(32'h80000000, 32'h00000002, 1'b0);   // MSB set * 2
        send(32'h00000002, 32'h80000000, 1'b0);   // 2 * MSB set
        send(32'hAAAAAAAA, 32'h55555555, 1'b0);   // alternating bits
        send(32'h55555555, 32'hAAAAAAAA, 1'b0);   // alternating bits (swapped)
        send(32'hDEADBEEF, 32'hCAFEBABE, 1'b0);   // arbitrary large values

        // ── Signed multiplications ──────────────────────────────
        send(32'h00000000, 32'h00000000, 1'b1);   // 0 * 0 = 0 signed
        send(32'h00000001, 32'h00000001, 1'b1);   // 1 * 1 = 1 signed
        send(32'hFFFFFFFF, 32'h00000001, 1'b1);   // -1 * 1 = -1
        send(32'h00000001, 32'hFFFFFFFF, 1'b1);   // 1 * -1 = -1
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1);   // -1 * -1 = 1
        send(32'h80000000, 32'h00000002, 1'b1);   // -2^31 * 2 (signed overflow)
        send(32'h7FFFFFFF, 32'h00000002, 1'b1);   // (2^31-1) * 2 (signed overflow)
        send(32'h80000000, 32'h80000000, 1'b1);   // -2^31 * -2^31
        send(32'h80000000, 32'h7FFFFFFF, 1'b1);   // -2^31 * (2^31-1)
        send(32'h7FFFFFFF, 32'h7FFFFFFF, 1'b1);   // (2^31-1) * (2^31-1)

        // ── Mixed: same values, different signed_unsigned ───────
        send(32'h80000000, 32'h00000001, 1'b0);   // unsigned
        send(32'h80000000, 32'h00000001, 1'b1);   // signed
    endtask : body

endclass : MultiplyDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence
//---------------------------------------------------------------------------
class MultiplyRandomSequence extends uvm_sequence #(multiply_sequence_item);
    typedef MultiplyRandomSequence this_type_t;
    `uvm_object_utils(MultiplyRandomSequence)

    int num_tests = 1000;

    function new(string name = "MultiplyRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        multiply_sequence_item item;
        repeat (num_tests) begin
            item = multiply_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("MultiplyRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : MultiplyRandomSequence
`endif // __MULTIPLYSEQUENCE__SVH
