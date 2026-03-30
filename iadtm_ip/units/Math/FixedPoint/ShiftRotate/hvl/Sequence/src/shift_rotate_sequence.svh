`ifndef __SHIFTROTATESEQUENCE__SVH
    `define __SHIFTROTATESEQUENCE__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_sequence                                           ║
// ║ Description : Two test sequences for the shift_rotate verification env.      ║
// ║               ShiftRotateDirectedSequence — hand-picked boundary /          ║
// ║               corner-case stimulus vectors covering all 6 mode combos.      ║
// ║               ShiftRotateRandomSequence — configurable random stimulus.     ║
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
class ShiftRotateDirectedSequence extends uvm_sequence #(shift_rotate_sequence_item);
    typedef ShiftRotateDirectedSequence this_type_t;
    `uvm_object_utils(ShiftRotateDirectedSequence)

    function new(string name = "ShiftRotateDirectedSequence");
        super.new(name);
    endfunction : new

    // Helper: create, constrain, and send one item
    //   _a    — operand
    //   _dir  — 0=left, 1=right
    //   _amt  — shift amount
    //   _type — 00=Logical, 01=Arithmetic, 10=Circular
    task send(bit [31:0] _a, bit _dir, bit [4:0] _amt, bit [1:0] _type);
        shift_rotate_sequence_item item;
        item = shift_rotate_sequence_item::type_id::create("item");
        start_item(item);
        item.a               = _a;
        item.shift_direction = _dir;
        item.shift_amount    = _amt;
        item.shift_type      = _type;
        finish_item(item);
    endtask : send

    virtual task body();
        // ── Logical shift left (type=00, dir=0) ─────────────────
        send(32'hA5A5A5A5, 1'b0, 5'd0,  2'b00);  // shift by 0
        send(32'hA5A5A5A5, 1'b0, 5'd1,  2'b00);  // shift by 1
        send(32'hA5A5A5A5, 1'b0, 5'd16, 2'b00);  // shift by 16
        send(32'hA5A5A5A5, 1'b0, 5'd31, 2'b00);  // shift by 31

        // ── Logical shift right (type=00, dir=1) ────────────────
        send(32'hA5A5A5A5, 1'b1, 5'd0,  2'b00);  // shift by 0
        send(32'hA5A5A5A5, 1'b1, 5'd1,  2'b00);  // shift by 1
        send(32'hA5A5A5A5, 1'b1, 5'd16, 2'b00);  // shift by 16
        send(32'hA5A5A5A5, 1'b1, 5'd31, 2'b00);  // shift by 31

        // ── Arithmetic shift left (type=01, dir=0) ──────────────
        send(32'h80000001, 1'b0, 5'd1,  2'b01);   // MSB set, shift 1
        send(32'h80000001, 1'b0, 5'd16, 2'b01);   // MSB set, shift 16
        send(32'h80000001, 1'b0, 5'd31, 2'b01);   // MSB set, shift 31

        // ── Arithmetic shift right (type=01, dir=1) ─────────────
        send(32'h80000001, 1'b1, 5'd1,  2'b01);   // MSB set, shift 1
        send(32'h80000001, 1'b1, 5'd16, 2'b01);   // MSB set, shift 16
        send(32'h80000001, 1'b1, 5'd31, 2'b01);   // MSB set, shift 31

        // ── Circular rotate left (type=10, dir=0) ───────────────
        send(32'hA5A5A5A5, 1'b0, 5'd1,  2'b10);   // rotate 1
        send(32'hA5A5A5A5, 1'b0, 5'd16, 2'b10);   // rotate 16
        send(32'hA5A5A5A5, 1'b0, 5'd31, 2'b10);   // rotate 31

        // ── Circular rotate right (type=10, dir=1) ──────────────
        send(32'hA5A5A5A5, 1'b1, 5'd1,  2'b10);   // rotate 1
        send(32'hA5A5A5A5, 1'b1, 5'd16, 2'b10);   // rotate 16
        send(32'hA5A5A5A5, 1'b1, 5'd31, 2'b10);   // rotate 31

        // ── All-ones with each shift type ───────────────────────
        send(32'hFFFFFFFF, 1'b0, 5'd4,  2'b00);   // Logical left
        send(32'hFFFFFFFF, 1'b1, 5'd4,  2'b00);   // Logical right
        send(32'hFFFFFFFF, 1'b1, 5'd4,  2'b01);   // Arithmetic right
        send(32'hFFFFFFFF, 1'b0, 5'd4,  2'b10);   // Circular left

        // ── Single bit patterns ─────────────────────────────────
        send(32'h00000001, 1'b0, 5'd15, 2'b00);   // LSB logical left 15
        send(32'h00000001, 1'b1, 5'd1,  2'b00);   // LSB logical right 1 (zeroes out)
        send(32'h80000000, 1'b1, 5'd1,  2'b01);   // MSB arith right 1  (sign-extend)
        send(32'h80000000, 1'b0, 5'd1,  2'b10);   // MSB circ left 1    (wraps to LSB)
        send(32'h00000001, 1'b1, 5'd1,  2'b10);   // LSB circ right 1   (wraps to MSB)
    endtask : body

endclass : ShiftRotateDirectedSequence


//---------------------------------------------------------------------------
// Random Sequence — configurable random stimulus
//---------------------------------------------------------------------------
class ShiftRotateRandomSequence extends uvm_sequence #(shift_rotate_sequence_item);
    typedef ShiftRotateRandomSequence this_type_t;
    `uvm_object_utils(ShiftRotateRandomSequence)

    int num_tests = 1000;

    function new(string name = "ShiftRotateRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        shift_rotate_sequence_item item;
        repeat (num_tests) begin
            item = shift_rotate_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("ShiftRotateRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : ShiftRotateRandomSequence
`endif // __SHIFTROTATESEQUENCE__SVH
