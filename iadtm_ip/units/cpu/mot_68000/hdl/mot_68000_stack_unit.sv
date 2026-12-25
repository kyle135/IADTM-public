//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_stack_unit.sv
//  Module:      mot_68000_stack_unit
//  Description:
//      Sequencer for the word bus transfers used by BSR/JSR, RTS, RTR, RTE, exception
//      entry, interrupt entry, the reset vector load, and CHK's memory-operand read.
//
//      CALL pushes the return PC high word then low word at SP-4/SP-2. With i_call_wait
//      (JSR) it first waits for i_call_go, the destination's first word read, as the 68000
//      reads it before pushing; i_call_abort (that read ended in /BERR) ends the CALL with
//      nothing pushed and SP unchanged, so the bus error is taken as the chip takes it.
//      RTS pulls a long
//      PC; RTR and RTE both pull a word (CCR/SR) then a long PC through the identical
//      OP_RTR sequencing -- the caller reads o_ccr (low byte, RTR) or o_sr (the full
//      word, RTE).
//
//      Exception entry pushes a frame of word-sized fields below SP, then reads the 2-word
//      vector-table entry at vector*4 and returns it via o_pc. The words go out in the
//      68000's order, which is not address order: PC lo, SR, PC hi, and for the long frame
//      then the instruction register, access address lo, status word, access address hi.
//      The frames, lowest address first:
//        EXCEPTION      (groups 1/2, 6 bytes):  SR, PC hi, PC lo
//        EXCEPTION_LONG (group 0, 14 bytes):    status word (R/W, I/N, FC), access
//                                               address hi/lo, instruction register,
//                                               SR, PC hi, PC lo
//      INTERRUPT pushes the short frame's PC lo, then runs an interrupt-acknowledge (IACK)
//      read in CPU space at address $FFFFF0 | level<<1 | 1. /DTACK returns the vector number on D7-D0;
//      /VPA requests the autovector (24 + level); /BERR makes it a spurious interrupt
//      (vector 24) rather than a bus error. It then pushes SR and PC hi and fetches the
//      vector like EXCEPTION.
//      RESET_BOOT reads the reset vectors -- initial SSP from byte address 0, initial
//      PC from 4 -- and returns them via o_sp/o_pc.
//      READ is a single operand word read at i_target_pc (data space, or program space
//      for a PC-relative operand when i_read_program is set). The word is returned via
//      o_sr; o_pc returns i_return_pc and o_sp returns i_sp unchanged, so the caller's
//      generic completion plumbing simply continues at the next instruction.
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
    input  wire        i_ce,                     // Clock enable: state changes only when high
    //------------------------------------------//---------------------------------------
    // Operation request                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_start,                  // One-cycle operation request
    input  wire [ 2:0] i_op,                     // See OP_* below
    input  wire [31:0] i_sp,                     // Current SP (SSP for exception/interrupt entry)
    input  wire [31:0] i_return_pc,              // PC to push for a call, or the stacked PC on entry
    input  wire [31:0] i_target_pc,              // Destination PC for a call
    input  wire [15:0] i_exc_sr,                 // Entry only: SR to push
    input  wire [ 7:0] i_exc_vector,             // EXCEPTION/_LONG only: vector number
    input  wire [15:0] i_exc_status,             // EXCEPTION_LONG only: R/W, I/N, FC status word
    input  wire [31:0] i_exc_access,             // EXCEPTION_LONG only: faulting access address
    input  wire [15:0] i_exc_ir,                 // EXCEPTION_LONG only: instruction register
    input  wire        i_exc_ir_next,            // ...is the next opcode instead: i_next_ir, when pushed
    input  wire [15:0] i_next_ir,                // The next instruction's opcode (read by then)
    input  wire [ 2:0] i_int_level,              // INTERRUPT only: level being acknowledged
    input  wire        i_read_program,           // READ only: 1=program space, 0=data space
    input  wire        i_call_wait,              // CALL only: push after the target's first word
    input  wire        i_call_go,                // The target's first word was read: push now
    input  wire        i_call_abort,             // It ended in /BERR: no push, done at once
    //------------------------------------------//---------------------------------------
    // Bus-cycle client interface                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         o_ret_now,               // A return's last word arrives (without an error)...
    output wire  [31:0] o_ret_pc,                // ...making this PC
    output wire         o_ret_s,                 // ...and, for RTE, this S bit
    output logic        o_bus_req,               // One-cycle request pulse
    output logic        o_bus_wr,                // 1=write, 0=read
    output logic [23:0] o_bus_adr,               // Byte address
    output logic [15:0] o_bus_wdat,              // Word write data
    output logic [ 1:0] o_bus_space,             // 00=data, 01=program, 10=CPU space (IACK)
    input  wire         i_bus_busy,              // Bus cycle active
    input  wire         i_bus_done,              // One-cycle completion pulse
    input  wire         i_bus_err,               // Completion ended in /BERR
    input  wire         i_bus_vpa,               // IACK completion ended in /VPA
    input  wire [15:0]  i_bus_rdat,              // Captured read word
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic        o_busy,                  // Stack operation active
    output logic        o_done,                  // One-cycle successful completion
    output logic        o_err,                   // One-cycle bus-error completion
    output logic        o_proc_exc,              // Current/last op is exception processing
    output logic        o_call_odd,              // CALL with i_call_wait: the word was read, but i_sp is odd
    output wire  [ 7:0] o_vector,                // The last exception's vector
    output logic [31:0] o_sp,                    // Resulting stack pointer
    output logic [31:0] o_pc,                    // Pulled/vectored/reset PC
    output logic [ 7:0] o_ccr,                   // CCR pulled by RTR (low byte of the pulled word)
    output logic [15:0] o_sr                     // Full word pulled by RTR/RTE, or READ's word
);

    localparam logic [2:0] OP_CALL           = 3'b000;
    /* verilator lint_off UNUSEDPARAM */       // RTS is the fall-through case below
    localparam logic [2:0] OP_RTS            = 3'b001;
    /* verilator lint_on UNUSEDPARAM */
    localparam logic [2:0] OP_RTR            = 3'b010; // Also used for RTE
    localparam logic [2:0] OP_EXCEPTION      = 3'b011;
    localparam logic [2:0] OP_EXCEPTION_LONG = 3'b100;
    localparam logic [2:0] OP_INTERRUPT      = 3'b101;
    localparam logic [2:0] OP_RESET_BOOT     = 3'b110;
    localparam logic [2:0] OP_READ           = 3'b111;

    localparam logic [1:0] SPACE_DATA    = 2'b00;
    localparam logic [1:0] SPACE_PROGRAM = 2'b01;
    localparam logic [1:0] SPACE_CPU     = 2'b10;

    localparam logic [7:0] VEC_SPURIOUS  = 8'd24;

    typedef enum logic [4:0] {IDLE, CALL_HI_REQ, CALL_HI_WAIT, CALL_LO_REQ,
                              CALL_LO_WAIT, RET_HI_REQ, RET_HI_WAIT, RET_LO_REQ,
                              RET_LO_WAIT, RTR_CCR_REQ, RTR_CCR_WAIT, RTR_PC_HI_REQ,
                              RTR_PC_HI_WAIT, IACK_REQ, IACK_WAIT, PUSH_REQ, PUSH_WAIT,
                              VEC_HI_REQ, VEC_HI_WAIT, VEC_LO_REQ, VEC_LO_WAIT,
                              BOOT_SSP_HI_REQ, BOOT_SSP_HI_WAIT, BOOT_SSP_LO_REQ,
                              BOOT_SSP_LO_WAIT, BOOT_PC_HI_REQ, BOOT_PC_HI_WAIT,
                              BOOT_PC_LO_REQ, BOOT_PC_LO_WAIT, READ_REQ,
                              READ_WAIT, CALL_FETCH} state_t;
    state_t r_state;
    logic [2:0]        r_op;
    logic [31:0]       r_sp;
    logic [31:0]       r_return_pc;
    logic [31:0]       r_target_pc;
    logic [15:0]       r_first_word;
    logic [15:0]       r_ccr_word;
    logic [ 7:0]       r_vector;
    logic [ 2:0]       r_int_level;
    logic              r_read_program;
    logic [6:0][15:0]  r_frame;                  // Entry frame words, index 0 at the lowest address
    logic [ 2:0]       r_push_idx;               // Pushes made so far (w_word: which word that is)
    logic [ 2:0]       r_push_last;
    logic              r_ir_next;                // Push i_next_ir as IR (and in the status word)

    assign o_busy     = (r_state != IDLE);
    assign o_ret_now  = (r_state == RET_LO_WAIT) && i_bus_done && !i_bus_err;
    assign o_ret_pc   = {r_first_word, i_bus_rdat};
    assign o_ret_s    = r_ccr_word[13];
    assign o_sp       = r_sp;
    assign o_vector   = r_vector;
    assign o_proc_exc = (r_op == OP_EXCEPTION) || (r_op == OP_EXCEPTION_LONG) ||
                        (r_op == OP_INTERRUPT) || (r_op == OP_RESET_BOOT);

    logic [31:0] w_sp_plus_2;
    logic [31:0] w_ret_lo_sp;
    logic [31:0] w_push_adr;
    logic [23:0] w_vec_byte_adr;
    logic [23:0] w_iack_adr;
    logic        w_entry;
    logic        w_long;

    assign w_sp_plus_2    = r_sp + 32'd2;
    assign w_ret_lo_sp    = r_sp + (r_op == OP_RTR ? 32'd4 : 32'd2);
    assign w_vec_byte_adr = {14'd0, r_vector, 2'b00};
    assign w_iack_adr     = {20'hFFFFF, r_int_level, 1'b1};
    assign w_entry        = (i_op == OP_EXCEPTION) || (i_op == OP_EXCEPTION_LONG) ||
                            (i_op == OP_INTERRUPT);
    assign w_long         = (i_op == OP_EXCEPTION_LONG);

    // Gate 13: back-to-back cycles. When a cycle completes (the strobe comes in S7 of the
    // cycle) and another follows, its request is made in that very state, so the cycle
    // engine takes it at once and starts it with no idle clock. w_nreq is the request
    // state the completing wait state leads to, w_cs the state whose command is driven.
    logic [ 4:0] w_nreq, w_cs;
    logic        w_chain;
    logic        w_ret_now;
    logic [ 2:0] w_idx, w_word;
    logic        w_iack_next;                    // INTERRUPT: the IACK follows the first push
    assign w_iack_next = (r_op == OP_INTERRUPT) && (r_push_idx == 3'd0);
    always_comb begin : NEXT_REQUEST
        case (r_state)
            CALL_HI_WAIT:     w_nreq = CALL_LO_REQ;
            RET_HI_WAIT:      w_nreq = RET_LO_REQ;
            RTR_CCR_WAIT:     w_nreq = RTR_PC_HI_REQ;
            RTR_PC_HI_WAIT:   w_nreq = RET_LO_REQ;
            IACK_WAIT:        w_nreq = PUSH_REQ;
            PUSH_WAIT:        w_nreq = (r_push_idx == r_push_last) ? VEC_HI_REQ
                                     : w_iack_next                 ? IACK_REQ : PUSH_REQ;
            VEC_HI_WAIT:      w_nreq = VEC_LO_REQ;
            BOOT_SSP_HI_WAIT: w_nreq = BOOT_SSP_LO_REQ;
            BOOT_SSP_LO_WAIT: w_nreq = BOOT_PC_HI_REQ;
            BOOT_PC_HI_WAIT:  w_nreq = BOOT_PC_LO_REQ;
            default:          w_nreq = IDLE;
        endcase
    end : NEXT_REQUEST
    assign w_chain = (w_nreq != IDLE) && i_bus_done && (!i_bus_err || (r_state == IACK_WAIT));
    // JSR's first push is requested in the state its destination's first word completes.
    assign w_cs    = w_chain ? w_nreq : ((r_state == CALL_FETCH) && i_call_go && !i_call_abort && !r_sp[0]) ? CALL_HI_REQ
                   : w_ret_now ? RET_HI_REQ : r_state;
    // A return's first read is requested as the operation starts.
    assign w_ret_now = (r_state == IDLE) && i_start && ((i_op == OP_RTS) || (i_op == OP_RTR));
    assign w_idx   = (w_chain && (r_state == PUSH_WAIT) && (w_nreq == PUSH_REQ)) ? r_push_idx + 3'd1
                                                                                  : r_push_idx;
    // The frame word each push writes: PC lo, SR, PC hi (and IR, access lo, status, access hi).
    always_comb begin : PUSH_ORDER
        if (r_push_last == 3'd2)
            case (w_idx)
                3'd0:    w_word = 3'd2;
                3'd1:    w_word = 3'd0;
                default: w_word = 3'd1;
            endcase
        else
            case (w_idx)
                3'd0:    w_word = 3'd6;
                3'd1:    w_word = 3'd4;
                3'd2:    w_word = 3'd5;
                3'd3:    w_word = 3'd3;
                3'd4:    w_word = 3'd2;
                3'd5:    w_word = 3'd0;
                default: w_word = 3'd1;
            endcase
    end : PUSH_ORDER
    assign w_push_adr = r_sp + {28'd0, w_word, 1'b0};

    always_comb begin : BUS_COMMAND
        o_bus_req   = 1'b0;
        o_bus_wr    = 1'b0;
        o_bus_adr   = r_sp[23:0];
        o_bus_wdat  = 16'h0000;
        o_bus_space = SPACE_DATA;
        case (w_cs)
            CALL_HI_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_wr   = 1'b1;
                o_bus_adr  = r_sp[23:0];
                o_bus_wdat = r_return_pc[31:16];
            end
            CALL_LO_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_wr   = 1'b1;
                o_bus_adr  = w_sp_plus_2[23:0];
                o_bus_wdat = r_return_pc[15:0];
            end
            RET_HI_REQ, RTR_CCR_REQ, RTR_PC_HI_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_adr  = w_ret_now ? i_sp[23:0] : r_sp[23:0];
                if (w_cs == RTR_PC_HI_REQ)
                    o_bus_adr = w_sp_plus_2[23:0];
            end
            RET_LO_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_adr  = w_ret_lo_sp[23:0];
            end
            IACK_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr   = w_iack_adr;
                o_bus_space = SPACE_CPU;
            end
            PUSH_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_wr   = 1'b1;
                o_bus_adr  = w_push_adr[23:0];
                o_bus_wdat = r_frame[w_word];
                if (r_ir_next && (w_word == 3'd3)) o_bus_wdat       = i_next_ir;
                if (r_ir_next && (w_word == 3'd0)) o_bus_wdat[15:5] = i_next_ir[15:5];
            end
            VEC_HI_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_adr  = w_vec_byte_adr;
            end
            VEC_LO_REQ: begin
                o_bus_req  = 1'b1;
                o_bus_adr  = w_vec_byte_adr + 24'd2;
            end
            READ_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_adr   = r_target_pc[23:0];
                o_bus_space = r_read_program ? SPACE_PROGRAM : SPACE_DATA;
            end
            BOOT_SSP_HI_REQ, BOOT_SSP_LO_REQ, BOOT_PC_HI_REQ, BOOT_PC_LO_REQ: begin
                o_bus_req   = 1'b1;
                o_bus_space = SPACE_PROGRAM;
                case (w_cs)
                    BOOT_SSP_HI_REQ: o_bus_adr = 24'h000000;
                    BOOT_SSP_LO_REQ: o_bus_adr = 24'h000002;
                    BOOT_PC_HI_REQ:  o_bus_adr = 24'h000004;
                    default:         o_bus_adr = 24'h000006;
                endcase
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
            r_vector     <= 8'd0;
            r_int_level  <= 3'd0;
            r_read_program <= 1'b0;
            r_frame      <= '0;
            r_push_idx   <= 3'd0;
            r_push_last  <= 3'd0;
            r_ir_next    <= 1'b0;
            o_done       <= 1'b0;
            o_err        <= 1'b0;
            o_call_odd   <= 1'b0;
            o_pc         <= 32'd0;
            o_ccr        <= 8'd0;
            o_sr         <= 16'd0;
        end else if (i_ce) begin
            o_done <= 1'b0;
            o_err  <= 1'b0;
            o_call_odd <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_op        <= i_op;
                    r_return_pc <= i_return_pc;
                    r_target_pc <= i_target_pc;
                    r_vector    <= i_exc_vector;
                    r_int_level <= i_int_level;
                    r_read_program <= i_read_program;
                    r_push_idx  <= 3'd0;
                    r_push_last <= w_long ? 3'd6 : 3'd2;
                    r_ir_next   <= w_long && i_exc_ir_next;
                    r_frame     <= w_long
                                   ? {i_return_pc[15:0], i_return_pc[31:16], i_exc_sr, i_exc_ir,
                                      i_exc_access[15:0], i_exc_access[31:16], i_exc_status}
                                   : {16'd0, 16'd0, 16'd0, 16'd0,
                                      i_return_pc[15:0], i_return_pc[31:16], i_exc_sr};
                    r_sp        <= (i_op == OP_CALL) ? i_sp - 32'd4
                                 : w_long            ? i_sp - 32'd14
                                 : w_entry           ? i_sp - 32'd6 : i_sp;
                    r_state     <= (i_op == OP_CALL)       ? (i_call_wait ? CALL_FETCH : CALL_HI_REQ)
                                 : w_entry                 ? PUSH_REQ
                                 : (i_op == OP_RESET_BOOT) ? BOOT_SSP_HI_REQ
                                 : (i_op == OP_READ)       ? READ_REQ
                                 : (i_op == OP_RTR)        ? RTR_CCR_WAIT : RET_HI_WAIT;
                end
                // JSR: the 68000 reads the destination's first word before it pushes the
                // return address, so a bus error there leaves the stack untouched.
                CALL_FETCH: if (i_call_abort) begin
                    r_sp    <= r_sp + 32'd4;
                    o_pc    <= r_target_pc;
                    o_done  <= 1'b1;
                    r_state <= IDLE;
                end else if (i_call_go && r_sp[0]) begin
                    o_call_odd <= 1'b1;             // An address error: the caller takes it from here
                    r_state    <= IDLE;
                end else if (i_call_go) r_state <= CALL_HI_WAIT;
                CALL_HI_REQ: r_state <= CALL_HI_WAIT;
                CALL_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else              r_state <= CALL_LO_WAIT;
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
                RET_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= RET_LO_WAIT; end
                end
                RTR_CCR_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_ccr_word <= i_bus_rdat; r_state <= RTR_PC_HI_WAIT; end
                end
                RTR_PC_HI_REQ: r_state <= RTR_PC_HI_WAIT;
                RTR_PC_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= RET_LO_WAIT; end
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
                // /BERR on IACK means no device answered: a spurious interrupt, not a
                // bus error -- it never raises o_err.
                IACK_REQ: r_state <= IACK_WAIT;
                IACK_WAIT: if (i_bus_done) begin
                    r_vector <= i_bus_err ? VEC_SPURIOUS
                              : i_bus_vpa ? VEC_SPURIOUS + {5'd0, r_int_level}
                                          : i_bus_rdat[7:0];
                    r_state  <= PUSH_WAIT;
                end
                PUSH_REQ: r_state <= PUSH_WAIT;
                PUSH_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else if (r_push_idx == r_push_last) r_state <= VEC_HI_WAIT;
                    else begin
                        r_push_idx <= r_push_idx + 3'd1;
                        r_state    <= w_iack_next ? IACK_WAIT : PUSH_WAIT;
                    end
                end
                VEC_HI_REQ: r_state <= VEC_HI_WAIT;
                VEC_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= VEC_LO_WAIT; end
                end
                VEC_LO_REQ: r_state <= VEC_LO_WAIT;
                VEC_LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_pc    <= {r_first_word, i_bus_rdat};
                        o_done  <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                READ_REQ: r_state <= READ_WAIT;
                READ_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_sr    <= i_bus_rdat;
                        o_pc    <= r_return_pc;
                        o_done  <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                BOOT_SSP_HI_REQ: r_state <= BOOT_SSP_HI_WAIT;
                BOOT_SSP_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= BOOT_SSP_LO_WAIT; end
                end
                BOOT_SSP_LO_REQ: r_state <= BOOT_SSP_LO_WAIT;
                BOOT_SSP_LO_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_sp <= {r_first_word, i_bus_rdat}; r_state <= BOOT_PC_HI_WAIT; end
                end
                BOOT_PC_HI_REQ: r_state <= BOOT_PC_HI_WAIT;
                BOOT_PC_HI_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin r_first_word <= i_bus_rdat; r_state <= BOOT_PC_LO_WAIT; end
                end
                BOOT_PC_LO_REQ: r_state <= BOOT_PC_LO_WAIT;
                BOOT_PC_LO_WAIT: if (i_bus_done) begin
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

    // Unread: the bus-busy status, and address bits above A23.
    logic w_unused;
    assign w_unused = &{1'b0, i_bus_busy, w_sp_plus_2[31:24], w_ret_lo_sp[31:24], w_push_adr[31:24]};

endmodule : mot_68000_stack_unit
`default_nettype wire
