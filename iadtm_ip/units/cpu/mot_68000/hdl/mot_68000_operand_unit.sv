//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_operand_unit.sv
//  Module:      mot_68000_operand_unit
//  Description:
//      Data-operand bus sequencer: reads or writes one operand of byte, word, or long
//      size. A byte is one byte-lane cycle (/UDS for an even address, /LDS for an odd
//      one); a word is one cycle; a long is two word cycles, the high word at the
//      address and the low word at address+2. Read data comes back zero-extended to 32
//      bits (a byte from whichever lane its address selects). The caller checks
//      alignment first -- a word or long at an odd address is an address error the
//      68000 raises before any bus cycle -- so this unit assumes it is given a legal
//      address. A bus error on either cycle ends the operation with o_err.
//
//      Gate 13: the unit is Mealy so that consecutive bus cycles are back to back. A
//      start is requested from the bus in the very state it is accepted; a long's low
//      word is requested in the state its high word completes; and a start arriving in
//      the state the previous operation completes (o_done, a strobe in the bus cycle's
//      S7, with the read data o_rdat valid in that same state) is accepted at once, so
//      a read-modify-write or a MOVE reads and writes with no idle clock between. A bus
//      error is still reported one state later (registered o_err).
//
//  Date:        2026-09-27
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_operand_unit
(   //------------------------------------------//---------------------------------------
    // Clock and reset                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rst_n,                // Active-low reset
    input  wire         i_ce,                   // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Operation request                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_start,                // One-cycle request
    input  wire         i_wr,                   // 1=write, 0=read
    input  wire  [ 1:0] i_size,                 // 00=byte, 01=word, 10=long
    input  wire  [31:0] i_adr,                  // Operand byte address
    input  wire  [31:0] i_wdat,                 // Write data (right-aligned for byte/word)
    input  wire         i_abort,                // Give up the operation: its cycle has not gone out
    input  wire         i_program,              // 1=program space (PC-relative read)
    input  wire         i_low_first,            // A long's low word goes first (else its high word)
    //------------------------------------------//---------------------------------------
    // Bus-cycle client interface                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_bus_req,              // One-cycle request pulse
    output logic        o_bus_wr,               // 1=write, 0=read
    output logic        o_bus_byte,             // Byte transfer (lane from o_bus_adr[0])
    output logic [23:0] o_bus_adr,              // Byte address
    output logic [15:0] o_bus_wdat,             // Word (or low-byte) write data
    output logic        o_bus_program,          // Program space for this cycle
    input  wire         i_bus_done,             // One-cycle completion pulse
    input  wire         i_bus_err,              // Completion ended in /BERR
    input  wire  [15:0] i_bus_rdat,             // Captured read word
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_busy,                 // Operation in progress
    output logic        o_last,                 // The cycle requested, waiting or running is the operation's final one
    output logic        o_done,                 // One-cycle successful completion
    output logic        o_err,                  // One-cycle bus-error completion
    output logic [31:0] o_rdat                  // Read operand, zero-extended
);

    typedef enum logic [1:0] {IDLE, HI_WAIT, LO_WAIT} state_t;     // HI_WAIT: a long's first word
    state_t      r_state;
    logic        r_wr;
    logic [ 1:0] r_size;
    logic [31:0] r_adr;
    logic        r_low_first;
    logic [15:0] r_wdat;                        // A long's second word of write data (the first goes out at the accept)
    logic        r_program;
    logic [15:0] r_hi;                          // First word of a long read
    logic [31:0] r_rdat;                        // Last operand read
    logic        r_err;                         // Registered error pulse
    logic        w_fin;                         // The last bus cycle of the operation ends (S7)
    logic        w_hi_fin;                      // A long's high word ends: its low word follows
    logic        w_low_first;                   // The new operation is a long, low word first
    logic        w_accept;                      // A new operation is accepted this state
    logic [31:0] w_rdat_now;                    // The operand being completed, zero-extended

    assign w_fin         = (r_state == LO_WAIT) && i_bus_done;
    assign w_hi_fin      = (r_state == HI_WAIT) && i_bus_done && !i_bus_err;
    assign w_low_first   = i_low_first && (i_size == 2'b10);
    assign w_accept      = i_start && ((r_state == IDLE) || (w_fin && !i_bus_err));
    assign w_rdat_now    = (r_size == 2'b00) ? {24'd0, r_adr[0] ? i_bus_rdat[7:0] : i_bus_rdat[15:8]}
                         : (r_size == 2'b01) ? {16'd0, i_bus_rdat}
                         : r_low_first ? {i_bus_rdat, r_hi} : {r_hi, i_bus_rdat};

    assign o_busy        = (r_state != IDLE);
    assign o_last        = w_accept ? (i_size != 2'b10) : (w_hi_fin || (r_state == LO_WAIT));
    assign o_bus_req     = w_accept || w_hi_fin;
    assign o_bus_wr      = w_accept ? i_wr : r_wr;
    assign o_bus_byte    = w_accept ? (i_size == 2'b00) : (r_size == 2'b00);
    assign o_bus_program = w_accept ? i_program : r_program;
    // A long's first cycle is its high word at the address and the second its low word, or
    // the other way round.
    assign o_bus_adr     = w_accept ? i_adr[23:0] + {22'd0, w_low_first, 1'b0}
                                    : r_adr[23:0] + {22'd0, !r_low_first, 1'b0};
    assign o_bus_wdat    = w_accept ? (((i_size == 2'b10) && !w_low_first) ? i_wdat[31:16] : i_wdat[15:0])
                                    : r_wdat;
    assign o_done        = w_fin && !i_bus_err;
    assign o_err         = r_err;
    assign o_rdat        = w_fin ? w_rdat_now : r_rdat;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : OPERAND_FSM
        if (!i_rst_n) begin
            r_state   <= IDLE;
            r_wr      <= 1'b0;
            r_size    <= 2'b01;
            r_adr     <= 32'd0;
            r_wdat    <= 16'd0;
            r_program <= 1'b0;
            r_low_first <= 1'b0;
            r_hi      <= 16'd0;
            r_rdat    <= 32'd0;
            r_err     <= 1'b0;
        end else if (i_ce) begin
            r_err <= 1'b0;
            if (w_accept) begin
                r_wr      <= i_wr;
                r_size    <= i_size;
                r_adr     <= i_adr;
                r_wdat    <= w_low_first ? i_wdat[31:16] : i_wdat[15:0];
                r_low_first <= w_low_first;
                r_program <= i_program;
                r_state   <= (i_size == 2'b10) ? HI_WAIT : LO_WAIT;
            end
            case (r_state)
                HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin r_err <= 1'b1; r_state <= IDLE; end
                    else begin r_hi <= i_bus_rdat; r_state <= LO_WAIT; end
                end
                LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) r_err <= 1'b1;
                    else           r_rdat <= w_rdat_now;
                    if (!w_accept) r_state <= IDLE;
                end
                default: ;
            endcase
            if (i_abort) r_state <= IDLE;
        end
    end : OPERAND_FSM

    // Unread: address bits above A23.
    logic w_unused;
    assign w_unused = &{1'b0, r_adr[31:24]};

endmodule : mot_68000_operand_unit
`default_nettype wire
