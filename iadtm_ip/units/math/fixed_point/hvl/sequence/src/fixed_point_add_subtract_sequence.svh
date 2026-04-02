`ifndef __FIXEDPOINTADDSUBTRACTSEQUENCE__SVH
    `define __FIXEDPOINTADDSUBTRACTSEQUENCE__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_sequence                                 ║
// ║ Description : Two test sequences for the fixed_point_add_subtract verification ║
// ║               environment.                                                  ║
// ║               FixedPointAddSubtractDirectedSequence — hand-picked boundary  ║
// ║               / corner-case stimulus vectors for add and subtract modes.    ║
// ║               FixedPointAddSubtractRandomSequence — configurable random     ║
// ║               stimulus.                                                     ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Sequence — boundary / corner-case stimulus
//---------------------------------------------------------------------------
class FixedPointAddSubtractDirectedSequence extends uvm_sequence #(fixed_point_add_subtract_sequence_item);
    typedef FixedPointAddSubtractDirectedSequence this_type_t;
    `uvm_object_utils(FixedPointAddSubtractDirectedSequence)

    function new(string name = "FixedPointAddSubtractDirectedSequence");
        super.new(name);
    endfunction : new

    // Helper: create, constrain, and send one item
    //   _sub — 0=add, 1=subtract
    //   _a   — operand A
    //   _b   — operand B
    //   _ci  — carry/borrow input
    //   _su  — 0=unsigned, 1=signed
    task send(bit _sub, bit [31:0] _a, bit [31:0] _b, bit _ci, bit _su);
        fixed_point_add_subtract_sequence_item item;
        item = fixed_point_add_subtract_sequence_item::type_id::create("item");
        start_item(item);
        item.subtract        = _sub;
        item.a               = _a;
        item.b               = _b;
        item.ci              = _ci;
        item.signed_unsigned = _su;
        finish_item(item);
    endtask : send

    virtual task body();
        // ══════════════════════════════════════════════════════════
        // Addition tests (subtract=0)
        // ══════════════════════════════════════════════════════════

        // ── Zero + Zero ─────────────────────────────────────────
        send(1'b0, 32'h00000000, 32'h00000000, 1'b0, 1'b0); // c=0, co=0
        // ── Unsigned overflow ───────────────────────────────────
        send(1'b0, 32'hFFFFFFFF, 32'h00000001, 1'b0, 1'b0); // c=0, co=1
        // ── Signed overflow (positive + positive → negative) ────
        send(1'b0, 32'h7FFFFFFF, 32'h00000001, 1'b0, 1'b1); // signed overflow
        // ── Carry-in only ───────────────────────────────────────
        send(1'b0, 32'h00000000, 32'h00000000, 1'b1, 1'b0); // c=1, co=0
        // ── Max + 0 + carry ─────────────────────────────────────
        send(1'b0, 32'hFFFFFFFF, 32'h00000000, 1'b1, 1'b0); // c=0, co=1
        // ── Arbitrary addition ──────────────────────────────────
        send(1'b0, 32'h12345678, 32'h87654321, 1'b0, 1'b0); // c=0x99999999
        // ── Signed: most-negative + most-negative ───────────────
        send(1'b0, 32'h80000000, 32'h80000000, 1'b0, 1'b1); // signed overflow
        // ── 1 + 1 unsigned ──────────────────────────────────────
        send(1'b0, 32'h00000001, 32'h00000001, 1'b0, 1'b0); // c=2, co=0
        // ── Max + Max unsigned ──────────────────────────────────
        send(1'b0, 32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0, 1'b0); // c=0xFFFFFFFE, co=1
        // ── Carry propagation ───────────────────────────────────
        send(1'b0, 32'h0000FFFF, 32'h00000001, 1'b0, 1'b0); // c=0x00010000, co=0

        // ══════════════════════════════════════════════════════════
        // Subtraction tests (subtract=1)
        // ══════════════════════════════════════════════════════════

        // ── Simple subtract (5-3) ───────────────────────────────
        send(1'b1, 32'h00000005, 32'h00000003, 1'b0, 1'b0); // c=2, co=1 (no borrow)
        // ── Underflow (3-5) unsigned ────────────────────────────
        send(1'b1, 32'h00000003, 32'h00000005, 1'b0, 1'b0); // c=0xFFFFFFFE, co=0 (borrow)
        // ── Zero minus zero ─────────────────────────────────────
        send(1'b1, 32'h00000000, 32'h00000000, 1'b0, 1'b0); // c=0, co=1
        // ── 0 - 1 ──────────────────────────────────────────────
        send(1'b1, 32'h00000000, 32'h00000001, 1'b0, 1'b0); // c=0xFFFFFFFF, co=0
        // ── Subtract with borrow-in (5-3-1) ────────────────────
        send(1'b1, 32'h00000005, 32'h00000003, 1'b1, 1'b0); // c=1, co=1
        // ── Signed underflow (most-negative - 1) ────────────────
        send(1'b1, 32'h80000000, 32'h00000001, 1'b0, 1'b1); // signed underflow
        // ── Max - Max ───────────────────────────────────────────
        send(1'b1, 32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0, 1'b0); // c=0, co=1
        // ── Identity subtract (x - 0) ──────────────────────────
        send(1'b1, 32'hDEADBEEF, 32'h00000000, 1'b0, 1'b0); // c=0xDEADBEEF, co=1
        // ── Self subtract ───────────────────────────────────────
        send(1'b1, 32'h12345678, 32'h12345678, 1'b0, 1'b0); // c=0, co=1
        // ── Subtract with borrow causing extra decrement ────────
        send(1'b1, 32'h00000001, 32'h00000000, 1'b1, 1'b0); // c=0, co=1
    endtask : body

endclass : FixedPointAddSubtractDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence — configurable random stimulus
//---------------------------------------------------------------------------
class FixedPointAddSubtractRandomSequence extends uvm_sequence #(fixed_point_add_subtract_sequence_item);
    typedef FixedPointAddSubtractRandomSequence this_type_t;
    `uvm_object_utils(FixedPointAddSubtractRandomSequence)

    int num_tests = 1000;

    function new(string name = "FixedPointAddSubtractRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fixed_point_add_subtract_sequence_item item;
        repeat (num_tests) begin
            item = fixed_point_add_subtract_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FixedPointAddSubtractRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FixedPointAddSubtractRandomSequence
`endif // __FIXEDPOINTADDSUBTRACTSEQUENCE__SVH
