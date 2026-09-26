//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_stack_unit.sv
//  Module:      mot_68000_stack_unit
//  Description:
//      Sequencer for the word bus transfers used by BSR/JSR, RTS, RTR, RTE, and (Gate 8)
//      exception entry. Calls push the return PC high word followed by the low word at
//      SP-4 and SP-2. RTS pulls a long PC; RTR and RTE both pull a word (CCR/SR) then a
//      long PC through the identical OP_RTR sequencing -- the only difference is which
//      output the caller reads: o_ccr (low byte only, for RTR) or the new o_sr (the full
//      pulled word, for RTE's whole-SR restore). EXCEPTION pushes the short-format
//      6-byte stack frame (SR at SP-6, PC high word at
//      SP-4, PC low word at SP-2 -- the same word layout RTR already reads back, just
//      writing the full SR instead of reading only its low byte), then reads the
//      2-word vector-table entry at i_exc_vector*4 and returns it via o_pc, mirroring
//      how RTS/RTR already return a pulled PC. The bus-cycle interface is kept separate
//      so the same sequencing works with the asynchronous bus and a future bus-error
//      controller.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_stack_unit
(   //------------------------------------------//---------------------------------------
    // Clock and reset                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                    // System clock
    input  wire        i_rst_n,                  // Active-low reset
    //------------------------------------------//---------------------------------------
    // Operation request                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_start,                  // One-cycle operation request
    input  wire [ 1:0] i_op,                     // 00=BSR/JSR push, 01=RTS, 10=RTR/RTE, 11=EXCEPTION
    input  wire [31:0] i_sp,                     // Current SP (SSP for EXCEPTION)
    input  wire [31:0] i_return_pc,              // PC to push for a call, or the saved PC for EXCEPTION
    input  wire [31:0] i_target_pc,               // Destination PC for a call
    input  wire [15:0] i_exc_sr,                 // EXCEPTION only: old SR to push
    input  wire [ 7:0] i_exc_vector,              // EXCEPTION only: vector number (table index)
    //------------------------------------------//---------------------------------------
    // Bus-cycle client interface                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_bus_req,               // One-cycle request pulse
    output logic        o_bus_wr,             // 1=write, 0=read
    output logic [23:0] o_bus_adr,              // Byte address
    output logic [15:0] o_bus_wdat,             // Word write data
    input  wire         i_bus_busy,              // Bus cycle active
    input  wire         i_bus_done,              // One-cycle completion pulse
    input  wire         i_bus_err,             // Completion ended in /BERR
    input  wire [15:0] i_bus_rdat,              // Captured read word
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_busy,                  // Stack operation active
    output logic        o_done,                  // One-cycle successful completion
    output logic        o_err,                 // One-cycle bus-error completion
    output logic [31:0] o_sp,                    // Resulting stack pointer
    output logic [31:0] o_pc,                    // PC pulled by RTS/RTR/RTE
    output logic [ 7:0] o_ccr,                   // CCR pulled by RTR (low byte of the pulled word)
    output logic [15:0] o_sr                     // Full word pulled by RTR/RTE (RTE's whole-SR restore)
);

    localparam logic [1:0] OP_CALL      = 2'b00;
    localparam logic [1:0] OP_RTS       = 2'b01;
    localparam logic [1:0] OP_RTR       = 2'b10; // Also used for RTE (see file header)
    localparam logic [1:0] OP_EXCEPTION = 2'b11;

    typedef enum logic [4:0] {IDLE, CALL_HI_REQ, CALL_HI_WAIT, CALL_LO_REQ,
                              CALL_LO_WAIT, RET_HI_REQ, RET_HI_WAIT, RET_LO_REQ,
                              RET_LO_WAIT, RTR_CCR_REQ, RTR_CCR_WAIT, RTR_PC_HI_REQ,
                              RTR_PC_HI_WAIT, EXC_SR_REQ, EXC_SR_WAIT, EXC_PCHI_REQ,
                              EXC_PCHI_WAIT, EXC_PCLO_REQ, EXC_PCLO_WAIT, EXC_VEC_HI_REQ,
                              EXC_VEC_HI_WAIT, EXC_VEC_LO_REQ, EXC_VEC_LO_WAIT} state_t;
    state_t r_state;
    logic [1:0]  r_op;
    logic [31:0] r_sp;
    logic [31:0] r_return_pc;
    logic [31:0] r_target_pc;
    logic [15:0] r_first_word;
    logic [15:0] r_ccr_word;
    logic [15:0] r_exc_sr;
    logic [ 7:0] r_exc_vector;

    assign o_busy = (r_state != IDLE);
    assign o_sp   = r_sp;

    logic [31:0] w_sp_plus_2;
    logic [31:0] w_sp_plus_4;
    logic [31:0] w_ret_lo_sp;
    logic [23:0] w_vec_byte_adr;

    assign w_sp_plus_2 = r_sp + 32'd2;
    assign w_sp_plus_4 = r_sp + 32'd4;
    assign w_ret_lo_sp = r_sp + (r_op == OP_RTR ? 32'd4 : 32'd2);
    // Vector table: 256 entries of one 32-bit (two-word) target address each, at
    // byte address i_exc_vector*4.
    assign w_vec_byte_adr = {14'd0, r_exc_vector, 2'b00};

    always_comb begin : BUS_COMMAND
        o_bus_req   = 1'b0;
        o_bus_wr = 1'b0;
        o_bus_adr  = r_sp[23:0];
        o_bus_wdat = 16'h0000;
        case (r_state)
            CALL_HI_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_wr = 1'b1;
                o_bus_adr  = r_sp[23:0];
                o_bus_wdat = r_return_pc[31:16];
            end
            CALL_LO_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_wr = 1'b1;
                o_bus_adr  = w_sp_plus_2[23:0];
                o_bus_wdat = r_return_pc[15:0];
            end
            RET_HI_REQ, RTR_CCR_REQ, RTR_PC_HI_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr  = r_sp[23:0];
                if (r_state == RTR_PC_HI_REQ)
                    o_bus_adr = w_sp_plus_2[23:0];
            end
            RET_LO_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr  = w_ret_lo_sp[23:0];
            end
            EXC_SR_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_wr = 1'b1;
                o_bus_adr  = r_sp[23:0];
                o_bus_wdat = r_exc_sr;
            end
            EXC_PCHI_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_wr = 1'b1;
                o_bus_adr  = w_sp_plus_2[23:0];
                o_bus_wdat = r_return_pc[31:16];
            end
            EXC_PCLO_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_wr = 1'b1;
                o_bus_adr  = w_sp_plus_4[23:0];
                o_bus_wdat = r_return_pc[15:0];
            end
            EXC_VEC_HI_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr  = w_vec_byte_adr;
            end
            EXC_VEC_LO_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr  = w_vec_byte_adr + 24'd2;
            end
            default: begin end
        endcase
    end : BUS_COMMAND

    always_ff @(posedge i_clk or negedge i_rst_n) begin : STACK_FSM
        if (!i_rst_n) begin
            r_state      <= IDLE;
            r_op         <= OP_CALL;
            r_sp         <= 32'd0;
            r_return_pc  <= 32'd0;
            r_target_pc  <= 32'd0;
            r_first_word <= 16'd0;
            r_ccr_word   <= 16'd0;
            r_exc_sr     <= 16'd0;
            r_exc_vector <= 8'd0;
            o_done       <= 1'b0;
            o_err      <= 1'b0;
            o_pc         <= 32'd0;
            o_ccr        <= 8'd0;
            o_sr         <= 16'd0;
        end else begin
            o_done  <= 1'b0;
            o_err <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_op         <= i_op;
                    r_return_pc  <= i_return_pc;
                    r_target_pc  <= i_target_pc;
                    r_exc_sr     <= i_exc_sr;
                    r_exc_vector <= i_exc_vector;
                    r_sp         <= (i_op == OP_CALL)      ? i_sp - 32'd4
                                   : (i_op == OP_EXCEPTION) ? i_sp - 32'd6 : i_sp;
                    r_state      <= (i_op == OP_CALL)      ? CALL_HI_REQ
                                   : (i_op == OP_EXCEPTION) ? EXC_SR_REQ
                                   : (i_op == OP_RTR)       ? RTR_CCR_REQ : RET_HI_REQ;
                end
                CALL_HI_REQ: r_state <= CALL_HI_WAIT;
                CALL_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else              r_state <= CALL_LO_REQ;
                end
                CALL_LO_REQ: r_state <= CALL_LO_WAIT;
                CALL_LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_pc   <= r_target_pc;
                        o_done <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                RET_HI_REQ: r_state <= RET_HI_WAIT;
                RET_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= RET_LO_REQ; end
                end
                RTR_CCR_REQ: r_state <= RTR_CCR_WAIT;
                RTR_CCR_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_ccr_word <= i_bus_rdat; r_state <= RTR_PC_HI_REQ; end
                end
                RTR_PC_HI_REQ: r_state <= RTR_PC_HI_WAIT;
                RTR_PC_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= RET_LO_REQ; end
                end
                RET_LO_REQ: r_state <= RET_LO_WAIT;
                RET_LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        if (r_op == OP_RTR) begin
                            o_ccr <= r_ccr_word[7:0];
                            o_sr  <= r_ccr_word;
                            o_pc  <= {r_first_word, i_bus_rdat};
                            r_sp  <= r_sp + 32'd6;
                        end else begin
                            o_pc <= {r_first_word, i_bus_rdat};
                            r_sp <= r_sp + 32'd4;
                        end
                        o_done  <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                EXC_SR_REQ: r_state <= EXC_SR_WAIT;
                EXC_SR_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else              r_state <= EXC_PCHI_REQ;
                end
                EXC_PCHI_REQ: r_state <= EXC_PCHI_WAIT;
                EXC_PCHI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else              r_state <= EXC_PCLO_REQ;
                end
                EXC_PCLO_REQ: r_state <= EXC_PCLO_WAIT;
                EXC_PCLO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else              r_state <= EXC_VEC_HI_REQ;
                end
                EXC_VEC_HI_REQ: r_state <= EXC_VEC_HI_WAIT;
                EXC_VEC_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= EXC_VEC_LO_REQ; end
                end
                EXC_VEC_LO_REQ: r_state <= EXC_VEC_LO_WAIT;
                EXC_VEC_LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_pc    <= {r_first_word, i_bus_rdat};
                        o_done  <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                default: r_state <= IDLE;
            endcase
        end
    end : STACK_FSM

endmodule : mot_68000_stack_unit
`default_nettype wire
