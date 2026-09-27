//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
//  Date:        2026-09-27
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_operand_unit
(   //------------------------------------------//---------------------------------------
    // Clock and reset                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // System clock
    input  wire         i_rst_n,                // Active-low reset
    //------------------------------------------//---------------------------------------
    // Operation request                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_start,                // One-cycle request
    input  wire         i_wr,                   // 1=write, 0=read
    input  wire  [ 1:0] i_size,                 // 00=byte, 01=word, 10=long
    input  wire  [31:0] i_adr,                  // Operand byte address
    input  wire  [31:0] i_wdat,                 // Write data (right-aligned for byte/word)
    input  wire         i_program,              // 1=program space (PC-relative read)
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
    output logic        o_done,                 // One-cycle successful completion
    output logic        o_err,                  // One-cycle bus-error completion
    output logic [31:0] o_rdat                  // Read operand, zero-extended
);

    typedef enum logic [2:0] {IDLE, HI_REQ, HI_WAIT, LO_REQ, LO_WAIT} state_t;
    state_t      r_state;
    logic        r_wr;
    logic [ 1:0] r_size;
    logic [31:0] r_adr;
    logic [31:0] r_wdat;
    logic        r_program;
    logic [15:0] r_hi;                          // High word of a long read

    assign o_busy        = (r_state != IDLE);
    assign o_bus_req     = (r_state == HI_REQ) || (r_state == LO_REQ);
    assign o_bus_wr      = r_wr;
    assign o_bus_byte    = (r_size == 2'b00);
    assign o_bus_program = r_program;
    // A long's first cycle is its high word at the address, the second its low word.
    assign o_bus_adr     = ((r_state == LO_REQ) || (r_state == LO_WAIT)) && (r_size == 2'b10)
                         ? r_adr[23:0] + 24'd2 : r_adr[23:0];
    assign o_bus_wdat    = ((r_state == HI_REQ) || (r_state == HI_WAIT)) ? r_wdat[31:16]
                                                                         : r_wdat[15:0];

    always_ff @(posedge i_clk or negedge i_rst_n) begin : OPERAND_FSM
        if (!i_rst_n) begin
            r_state   <= IDLE;
            r_wr      <= 1'b0;
            r_size    <= 2'b01;
            r_adr     <= 32'd0;
            r_wdat    <= 32'd0;
            r_program <= 1'b0;
            r_hi      <= 16'd0;
            o_done    <= 1'b0;
            o_err     <= 1'b0;
            o_rdat    <= 32'd0;
        end else begin
            o_done <= 1'b0;
            o_err  <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_wr      <= i_wr;
                    r_size    <= i_size;
                    r_adr     <= i_adr;
                    r_wdat    <= i_wdat;
                    r_program <= i_program;
                    r_state   <= (i_size == 2'b10) ? HI_REQ : LO_REQ;
                end
                HI_REQ: r_state <= HI_WAIT;
                HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_hi <= i_bus_rdat; r_state <= LO_REQ; end
                end
                LO_REQ: r_state <= LO_WAIT;
                LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin
                        o_err <= 1'b1;
                    end else begin
                        o_done <= 1'b1;
                        case (r_size)
                            2'b00:   o_rdat <= {24'd0, r_adr[0] ? i_bus_rdat[7:0] : i_bus_rdat[15:8]};
                            2'b01:   o_rdat <= {16'd0, i_bus_rdat};
                            default: o_rdat <= {r_hi, i_bus_rdat};
                        endcase
                    end
                    r_state <= IDLE;
                end
                default: r_state <= IDLE;
            endcase
        end
    end : OPERAND_FSM

    // Unread: address bits above A23.
    logic w_unused;
    assign w_unused = &{1'b0, r_adr[31:24]};

endmodule : mot_68000_operand_unit
`default_nettype wire
