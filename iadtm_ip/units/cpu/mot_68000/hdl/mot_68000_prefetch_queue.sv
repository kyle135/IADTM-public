//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_prefetch_queue.sv
//  Module:      mot_68000_prefetch_queue
//  Description:
//      Gate 14 prefetch queue, step 2 (fetch-ahead enabled for the straight-line case).
//      Sits between mot_68000_fetch_controller's own commit outputs (already registered
//      once inside its internal mot_68000_instruction_prefix) and the rest of
//      mot_68000.sv. Genuine two-slot semantics:
//        - slot 0 (r_d0_*): the backing store for the currently-active/head entry.
//        - slot 1 (r_v1/r1_*): a single speculative entry fetched ahead of retire,
//          buffered here until the caller's i_pop says it's safe to promote.
//
//      The head (o_valid/o_opcode/...) is driven by a purely combinational,
//      i_pop-gated priority mux -- NOT by reading slot 0's register directly -- so
//      that a brand-new arrival is visible the very same cycle it's consumed, with
//      zero added latency:
//        - i_pop == 0: always show the held r_d0_* value (no change).
//        - i_pop == 1 and slot 1 occupied (r_v1): promote -- show r1_* this cycle;
//          o_valid pulses.
//        - i_pop == 1, slot 1 empty, and a push arrives this same cycle: bypass --
//          show i_push_* directly this cycle (identical to step 1's pass-through);
//          o_valid pulses.
//        - i_pop == 1 but nothing to advance to (underflow -- pop requested before
//          the speculative fetch has landed): hold r_d0_*; o_valid stays low. The
//          caller is expected to keep asserting i_pop every cycle until it does.
//      r_d0_* is updated (captured) at the clock edge whenever one of the above
//      "something new became the head" cases just occurred, so cycles after the
//      transition keep reading the right value with no live dependency on i_push_*/
//      r1_* once they've moved on.
//
//      A pure speculative push (i_push_valid with i_pop low) buffers into slot 1
//      only; it must never land there if slot 1 is already occupied (o_full, which
//      means r_v1) -- the caller is responsible for not overlapping two speculative
//      fetches at once. i_flush clears slot 1 only (a stale, not-yet-active
//      speculative entry); it does NOT touch slot 0, since flush discards a guess
//      that turned out wrong, never the instruction that's actually active.
//
//      An EARLIER version of this module re-registered the head itself on every
//      pop/push regardless of whether anything new had actually arrived, which added
//      a genuine extra pipeline cycle on every instruction (caught by the Gate 13
//      timing harness) -- the combinational bypass/promotion mux above is what avoids
//      reintroducing that bug while still supporting real two-deep buffering.
//
//  Date:        2026-10-05
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_prefetch_queue
(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ce,
    input  wire        i_flush,
    input  wire        i_push_valid,
    input  wire        i_push_err,
    input  wire [15:0] i_push_opcode,
    input  wire [15:0] i_push_ext1,
    input  wire [15:0] i_push_ext2,
    input  wire [15:0] i_push_ext3,
    input  wire [15:0] i_push_ext4,
    input  wire [ 2:0] i_push_instruction_words,
    input  wire [31:0] i_push_next_pc,
    input  wire        i_push_length_illegal,
    input  wire        i_pop,
    output logic        o_full,
    output logic        o_valid,
    output logic        o_err,
    output logic [15:0] o_opcode,
    output logic [15:0] o_ext1,
    output logic [15:0] o_ext2,
    output logic [15:0] o_ext3,
    output logic [15:0] o_ext4,
    output logic [ 2:0] o_instruction_words,
    output logic [31:0] o_next_pc,
    output logic        o_length_illegal
);
    // Slot 0: the head's backing store (the currently-active entry, held across
    // cycles between arrivals).
    logic [15:0] r_d0_opcode;
    logic [15:0] r_d0_ext1;
    logic [15:0] r_d0_ext2;
    logic [15:0] r_d0_ext3;
    logic [15:0] r_d0_ext4;
    logic [ 2:0] r_d0_instruction_words;
    logic [31:0] r_d0_next_pc;
    logic        r_d0_length_illegal;

    // Slot 1: the single speculative buffer.
    logic        r_v1;
    logic [15:0] r1_opcode;
    logic [15:0] r1_ext1;
    logic [15:0] r1_ext2;
    logic [15:0] r1_ext3;
    logic [15:0] r1_ext4;
    logic [ 2:0] r1_instruction_words;
    logic [31:0] r1_next_pc;
    logic        r1_length_illegal;

    // o_err is an independent, unconditional pass-through: fetch-bus errors and
    // commit-valid are mutually exclusive pulses in mot_68000_instruction_prefix
    // (if (i_err) ... else if (i_valid) ...), so o_err must never be gated behind
    // i_pop/i_push_valid/r_v1 the way the data outputs below are.
    assign o_err = i_push_err;

    // Head mux: see module header for the four cases.
    wire w_promote = i_pop && r_v1;
    wire w_bypass  = i_pop && !r_v1 && i_push_valid;

    assign o_valid             = w_promote || w_bypass;
    assign o_opcode            = !i_pop ? r_d0_opcode
                                : r_v1   ? r1_opcode
                                         : (i_push_valid ? i_push_opcode : r_d0_opcode);
    assign o_ext1              = !i_pop ? r_d0_ext1
                                : r_v1   ? r1_ext1
                                         : (i_push_valid ? i_push_ext1 : r_d0_ext1);
    assign o_ext2              = !i_pop ? r_d0_ext2
                                : r_v1   ? r1_ext2
                                         : (i_push_valid ? i_push_ext2 : r_d0_ext2);
    assign o_ext3              = !i_pop ? r_d0_ext3
                                : r_v1   ? r1_ext3
                                         : (i_push_valid ? i_push_ext3 : r_d0_ext3);
    assign o_ext4              = !i_pop ? r_d0_ext4
                                : r_v1   ? r1_ext4
                                         : (i_push_valid ? i_push_ext4 : r_d0_ext4);
    assign o_instruction_words = !i_pop ? r_d0_instruction_words
                                : r_v1   ? r1_instruction_words
                                         : (i_push_valid ? i_push_instruction_words
                                                          : r_d0_instruction_words);
    assign o_next_pc           = !i_pop ? r_d0_next_pc
                                : r_v1   ? r1_next_pc
                                         : (i_push_valid ? i_push_next_pc : r_d0_next_pc);
    assign o_length_illegal    = !i_pop ? r_d0_length_illegal
                                : r_v1   ? r1_length_illegal
                                         : (i_push_valid ? i_push_length_illegal
                                                          : r_d0_length_illegal);

    // o_full means "slot 1 is already occupied" -- the signal callers must check
    // before launching a new speculative push.
    assign o_full = r_v1;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_d0_opcode            <= 16'd0;
            r_d0_ext1              <= 16'd0;
            r_d0_ext2              <= 16'd0;
            r_d0_ext3              <= 16'd0;
            r_d0_ext4              <= 16'd0;
            r_d0_instruction_words <= 3'd0;
            r_d0_next_pc           <= 32'd0;
            r_d0_length_illegal    <= 1'b0;
            r_v1                   <= 1'b0;
            r1_opcode              <= 16'd0;
            r1_ext1                <= 16'd0;
            r1_ext2                <= 16'd0;
            r1_ext3                <= 16'd0;
            r1_ext4                <= 16'd0;
            r1_instruction_words   <= 3'd0;
            r1_next_pc             <= 32'd0;
            r1_length_illegal      <= 1'b0;
        end else if (i_ce) begin
            if (i_flush) begin
                // Discard a stale speculative entry only -- slot 0 (the active head) is
                // untouched.
                r_v1 <= 1'b0;
            end else begin
                if (i_pop) begin
                    if (r_v1) begin
                        // Promote slot 1 into the head for persistent holding.
                        r_d0_opcode            <= r1_opcode;
                        r_d0_ext1              <= r1_ext1;
                        r_d0_ext2              <= r1_ext2;
                        r_d0_ext3              <= r1_ext3;
                        r_d0_ext4              <= r1_ext4;
                        r_d0_instruction_words <= r1_instruction_words;
                        r_d0_next_pc           <= r1_next_pc;
                        r_d0_length_illegal    <= r1_length_illegal;
                    end else if (i_push_valid) begin
                        // Bypass: capture the live push for future holding.
                        r_d0_opcode            <= i_push_opcode;
                        r_d0_ext1              <= i_push_ext1;
                        r_d0_ext2              <= i_push_ext2;
                        r_d0_ext3              <= i_push_ext3;
                        r_d0_ext4              <= i_push_ext4;
                        r_d0_instruction_words <= i_push_instruction_words;
                        r_d0_next_pc           <= i_push_next_pc;
                        r_d0_length_illegal    <= i_push_length_illegal;
                    end
                    // Slot 1 is vacated by this pop (if it had anything); a push
                    // arriving this same cycle (concurrent with promoting an already-
                    // occupied slot 1) lands in the now-freed slot 1 below.
                    if (i_push_valid && r_v1) begin
                        r_v1       <= 1'b1;
                        r1_opcode  <= i_push_opcode;
                        r1_ext1    <= i_push_ext1;
                        r1_ext2    <= i_push_ext2;
                        r1_ext3    <= i_push_ext3;
                        r1_ext4    <= i_push_ext4;
                        r1_instruction_words <= i_push_instruction_words;
                        r1_next_pc           <= i_push_next_pc;
                        r1_length_illegal    <= i_push_length_illegal;
                    end else begin
                        r_v1 <= 1'b0;
                    end
                end else if (i_push_valid) begin
                    // Pure speculative push, no pop this cycle: buffer into slot 1.
                    // (Caller must respect o_full and never push while r_v1 is already
                    // set -- overlapping two outstanding speculative fetches is not
                    // supported.)
                    r_v1                  <= 1'b1;
                    r1_opcode             <= i_push_opcode;
                    r1_ext1               <= i_push_ext1;
                    r1_ext2               <= i_push_ext2;
                    r1_ext3               <= i_push_ext3;
                    r1_ext4               <= i_push_ext4;
                    r1_instruction_words  <= i_push_instruction_words;
                    r1_next_pc            <= i_push_next_pc;
                    r1_length_illegal     <= i_push_length_illegal;
                end
            end
        end
    end
endmodule : mot_68000_prefetch_queue
`default_nettype wire

