//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_stack_unit.sv
//  Module:      mot_68000_stack_unit
//  Description:
//      Sequencer for the word bus transfers used by BSR/JSR, RTS, and RTR. Calls push
//      the return PC high word followed by the low word at SP-4 and SP-2. RTS pulls a
//      long PC; RTR pulls CCR first and then a long PC. The bus-cycle interface is kept
//      separate so the same sequencing works with the asynchronous bus and a future
//      bus-error/exception controller.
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
    input  wire [ 1:0] i_op,                     // 00=BSR/JSR push, 01=RTS, 10=RTR
    input  wire [31:0] i_sp,                     // Current A7
    input  wire [31:0] i_return_pc,              // PC to push for a call
    input  wire [31:0] i_target_pc,               // Destination PC for a call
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
    output logic [31:0] o_pc,                    // PC pulled by RTS/RTR
    output logic [ 7:0] o_ccr                    // CCR pulled by RTR
);

    localparam logic [1:0] OP_CALL = 2'b00;
    localparam logic [1:0] OP_RTS  = 2'b01;
    localparam logic [1:0] OP_RTR  = 2'b10;

    typedef enum logic [3:0] {IDLE, CALL_HI_REQ, CALL_HI_WAIT, CALL_LO_REQ,
                              CALL_LO_WAIT, RET_HI_REQ, RET_HI_WAIT, RET_LO_REQ,
                              RET_LO_WAIT, RTR_CCR_REQ, RTR_CCR_WAIT, RTR_PC_HI_REQ,
                              RTR_PC_HI_WAIT} state_t;
    state_t r_state;
    logic [1:0]  r_op;
    logic [31:0] r_sp;
    logic [31:0] r_return_pc;
    logic [31:0] r_target_pc;
    logic [15:0] r_first_word;
    logic [15:0] r_ccr_word;

    assign o_busy = (r_state != IDLE);
    assign o_sp   = r_sp;

    logic [31:0] w_sp_plus_2;
    logic [31:0] w_ret_lo_sp;

    assign w_sp_plus_2 = r_sp + 32'd2;
    assign w_ret_lo_sp = r_sp + (r_op == OP_RTR ? 32'd4 : 32'd2);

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
            o_done       <= 1'b0;
            o_err      <= 1'b0;
            o_pc         <= 32'd0;
            o_ccr        <= 8'd0;
        end else begin
            o_done  <= 1'b0;
            o_err <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_op        <= i_op;
                    r_return_pc <= i_return_pc;
                    r_target_pc <= i_target_pc;
                    r_sp        <= (i_op == OP_CALL) ? i_sp - 32'd4 : i_sp;
                    r_state     <= (i_op == OP_CALL) ? CALL_HI_REQ
                                  : (i_op == OP_RTR) ? RTR_CCR_REQ : RET_HI_REQ;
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
                default: r_state <= IDLE;
            endcase
        end
    end : STACK_FSM

endmodule : mot_68000_stack_unit
`default_nettype wire
