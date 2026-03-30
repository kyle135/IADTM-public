`ifndef __COUNTLEADINGSEQUENCE__SVH
    `define __COUNTLEADINGSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Two test sequences for the count_leading verification
//              environment.
//
//              CountLeadingDirectedSequence — hand-picked boundary /
//              corner-case stimulus vectors.
//
//              CountLeadingRandomSequence — configurable number of fully
//              random stimulus vectors for statistical coverage.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence — boundary / corner-case stimulus
//---------------------------------------------------------------------------
class CountLeadingDirectedSequence extends uvm_sequence #(count_leading_sequence_item);
    typedef CountLeadingDirectedSequence this_type_t;
    `uvm_object_utils(CountLeadingDirectedSequence)

    function new(string name = "CountLeadingDirectedSequence");
        super.new(name);
    endfunction : new

    // Helper: create, constrain, and send one item
    task send(bit [31:0] _a);
        count_leading_sequence_item item;
        item = count_leading_sequence_item::type_id::create("item");
        start_item(item);
        item.a = _a;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── All zeros / all ones ────────────────────────────────
        send(32'h00000000);   // CLZ=32(overflow->0), CLO=0
        send(32'hFFFFFFFF);   // CLZ=0, CLO=32(overflow->0)

        // ── Single-bit patterns ─────────────────────────────────
        send(32'h80000000);   // MSB set:     CLZ=0,  CLO=1
        send(32'h00000001);   // Only LSB:    CLZ=31, CLO=0
        send(32'h40000000);   // Bit 30:      CLZ=1,  CLO=0

        // ── Leading-ones runs ───────────────────────────────────
        send(32'hC0000000);   // Bits 31-30:  CLZ=0,  CLO=2
        send(32'hF0000000);   // Upper nibble: CLZ=0, CLO=4
        send(32'hFF000000);   // Upper byte:  CLZ=0,  CLO=8
        send(32'hFFFF0000);   // Upper half:  CLZ=0,  CLO=16

        // ── Leading-zeros runs ──────────────────────────────────
        send(32'h0000FFFF);   // Lower half:  CLZ=16, CLO=0
        send(32'h000000FF);   // Lower byte:  CLZ=24, CLO=0

        // ── Alternating bit patterns ────────────────────────────
        send(32'hAAAAAAAA);   // 1010...: CLZ=0,  CLO=1
        send(32'h55555555);   // 0101...: CLZ=1,  CLO=0

        // ── Near-boundary patterns ──────────────────────────────
        send(32'h7FFFFFFF);   // All but MSB:  CLZ=1,  CLO=0
        send(32'hFFFFFFFE);   // All but LSB:  CLZ=0,  CLO=31
    endtask : body

endclass : CountLeadingDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence — configurable random stimulus
//---------------------------------------------------------------------------
class CountLeadingRandomSequence extends uvm_sequence #(count_leading_sequence_item);
    typedef CountLeadingRandomSequence this_type_t;
    `uvm_object_utils(CountLeadingRandomSequence)

    int num_tests = 1000;

    function new(string name = "CountLeadingRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        count_leading_sequence_item item;
        repeat (num_tests) begin
            item = count_leading_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("CountLeadingRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : CountLeadingRandomSequence
`endif // __COUNTLEADINGSEQUENCE__SVH
