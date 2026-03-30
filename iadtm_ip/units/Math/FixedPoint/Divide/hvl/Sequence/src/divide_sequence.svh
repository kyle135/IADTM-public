`ifndef __DIVIDESEQUENCE__SVH
    `define __DIVIDESEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Two test sequences for the divide verification environment.
//
//              DivideDirectedSequence — hand-picked boundary/corner-case
//              vectors covering unsigned and signed division edge cases.
//              ALL divisors are non-zero to avoid divide-by-zero.
//
//              DivideRandomSequence — configurable number of fully random
//              stimulus vectors with b constrained non-zero.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence
//---------------------------------------------------------------------------
class DivideDirectedSequence extends uvm_sequence #(divide_sequence_item);
    typedef DivideDirectedSequence this_type_t;
    `uvm_object_utils(DivideDirectedSequence)

    function new(string name = "DivideDirectedSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _a, bit [31:0] _b, bit _su);
        divide_sequence_item item;
        item = divide_sequence_item::type_id::create("item");
        start_item(item);
        item.a               = _a;
        item.b               = _b;
        item.signed_unsigned = _su;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── Unsigned divisions — identity / boundary ────────────
        send(32'h00000000, 32'h00000001, 1'b0);   // 0 / 1 = 0
        send(32'h00000001, 32'h00000001, 1'b0);   // 1 / 1 = 1
        send(32'hFFFFFFFF, 32'h00000001, 1'b0);   // max / 1 = max
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0);   // max / max = 1
        send(32'h00000064, 32'h0000000A, 1'b0);   // 100 / 10 = 10
        send(32'hFFFFFFFF, 32'h00000002, 1'b0);   // max / 2
        send(32'h80000000, 32'h00000001, 1'b0);   // MSB set / 1
        send(32'h80000000, 32'h00000002, 1'b0);   // MSB set / 2

        // ── Power-of-2 divisors (unsigned) ──────────────────────
        send(32'hDEADBEEF, 32'h00000004, 1'b0);   // arbitrary / 4
        send(32'hDEADBEEF, 32'h00000008, 1'b0);   // arbitrary / 8
        send(32'hDEADBEEF, 32'h00000010, 1'b0);   // arbitrary / 16
        send(32'hCAFEBABE, 32'h00000100, 1'b0);   // arbitrary / 256

        // ── Small quotient ──────────────────────────────────────
        send(32'h00000001, 32'hFFFFFFFF, 1'b0);   // 1 / max = 0
        send(32'h00000005, 32'h00000003, 1'b0);   // 5 / 3 = 1

        // ── Signed divisions ────────────────────────────────────
        send(32'hFFFFFFFF, 32'h00000001, 1'b1);   // -1 / 1 = -1
        send(32'h00000001, 32'hFFFFFFFF, 1'b1);   // 1 / -1 = -1
        send(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1);   // -1 / -1 = 1
        send(32'hFFFFFF80, 32'h00000002, 1'b1);   // -128 / 2 = -64
        send(32'h80000000, 32'hFFFFFFFF, 1'b1);   // -2^31 / -1 (signed overflow)
        send(32'h80000000, 32'h00000002, 1'b1);   // -2^31 / 2

        // ── Mixed: same values, different signed_unsigned ───────
        send(32'h80000000, 32'h00000001, 1'b1);   // signed: -2^31 / 1
        send(32'h7FFFFFFF, 32'h00000002, 1'b1);   // (2^31-1) / 2 signed
        send(32'h7FFFFFFF, 32'h7FFFFFFF, 1'b1);   // max_pos / max_pos signed = 1
    endtask : body

endclass : DivideDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence
//---------------------------------------------------------------------------
class DivideRandomSequence extends uvm_sequence #(divide_sequence_item);
    typedef DivideRandomSequence this_type_t;
    `uvm_object_utils(DivideRandomSequence)

    int num_tests = 1000;

    function new(string name = "DivideRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        divide_sequence_item item;
        repeat (num_tests) begin
            item = divide_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("DivideRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : DivideRandomSequence
`endif // __DIVIDESEQUENCE__SVH
