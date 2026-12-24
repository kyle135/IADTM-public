//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_fetch_sequencer.sv
//  Module:      mot_68000_fetch_sequencer
//  Description:
//      Bus-backed instruction fetch sequencer. After a start pulse it reads the opcode
//      word at the supplied PC, then waits for the decoded extension count before
//      reading up to four extension words in order (a 68000 instruction is at most
//      five words: MOVE.L (xxx).L,(xxx).L). The caller receives an opcode-valid
//      pulse before supplying that count, then a valid pulse for the complete prefix.
//      The sequencer does not alter the architectural PC; that commit remains owned by
//      the CPU controller. A start pulse restarts it from any state (the prefix being
//      assembled is abandoned) and strobes o_cancel so the read port drops the word it
//      was waiting for.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_fetch_sequencer
(   input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ce,
    input  wire        i_start,
    input  wire [31:0] i_pc,
    input  wire [ 2:0] i_ext_words,
    input  wire        i_ext_words_valid,
    input  wire [ 1:0] i_late,                  // Report the instruction when all but this many words are here
    output wire         o_late_any,             // One of those words is being waited for
    output wire         o_late_wait,            // The last of them is
    output wire         o_all,                  // Every word is here
    output logic        o_late_bad,             // One of them ended in /BERR (until the next start)
    output logic        o_bus_req,
    output logic [23:0] o_bus_adr,
    output logic        o_cancel,
    input  wire        i_bus_done,
    input  wire        i_bus_err,
    input  wire [15:0] i_bus_rdat,
    output logic        o_busy,
    output logic        o_valid,
    output logic        o_opcode_valid,
    output logic        o_err,
    output logic [ 2:0] o_instruction_words,
    output logic [31:0] o_next_pc,
    output logic [15:0] o_opcode,
    output logic [15:0] o_ext1,
    output logic [15:0] o_ext2,
    output logic [15:0] o_ext3,
    output logic [15:0] o_ext4
);

    typedef enum logic [1:0] {IDLE, OPCODE_WAIT, OPCODE_HOLD, EXT_WAIT} state_t;
    state_t      r_state;
    logic [31:0] r_pc;
    logic [ 2:0] r_ext_words;                   // Extension words this instruction has
    logic [ 1:0] r_late;                        // Words still to come after o_valid
    logic [ 1:0] r_ext_idx;                     // Extension word being fetched (0-3)
    logic [31:0] w_ext_adr;                     // Address of extension word r_ext_idx
    logic [31:0] w_nxt_adr;                     // ...and of the one after it
    logic        w_ext_go;                      // The count arrives and there are extension words

    assign o_busy    = (r_state != IDLE);
    assign o_cancel  = i_start;
    assign o_all       = (r_state == IDLE);
    assign o_late_any  = (r_state == EXT_WAIT) &&
                         ({1'b0, r_ext_idx} + {1'b0, r_late} >= r_ext_words);
    assign o_late_wait = (r_state == EXT_WAIT) && (r_late != 2'd0) &&
                         ({1'b0, r_ext_idx} + 3'd1 == r_ext_words);
    assign w_ext_adr = r_pc + {29'd0, r_ext_idx, 1'b0} + 32'd2;
    assign w_nxt_adr = w_ext_adr + 32'd2;
    assign w_ext_go  = (r_state == OPCODE_HOLD) && i_ext_words_valid && (i_ext_words != 3'd0);

    // Gate 13: every read is requested in the state that decides it (a start, the extension
    // count, a word arriving), so the read port is asked a state sooner than a request state
    // of its own would.
    always_comb begin
        o_bus_req = i_start || w_ext_go ||
                    ((r_state == EXT_WAIT) && i_bus_done && !i_bus_err &&
                     ({1'b0, r_ext_idx} + 3'd1 != r_ext_words));
        o_bus_adr = i_start ? i_pc[23:0]
                  : (r_state == OPCODE_HOLD) ? r_pc[23:0] + 24'd2
                                             : w_nxt_adr[23:0];
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state     <= IDLE;
            r_pc        <= 32'd0;
            r_ext_words <= 3'd0;
            r_ext_idx   <= 2'd0;
            r_late      <= 2'd0;
            o_late_bad  <= 1'b0;
            o_valid     <= 1'b0;
            o_opcode_valid <= 1'b0;
            o_err       <= 1'b0;
            o_instruction_words <= 3'd0;
            o_next_pc   <= 32'd0;
            o_opcode    <= 16'd0;
            o_ext1      <= 16'd0;
            o_ext2      <= 16'd0;
            o_ext3      <= 16'd0;
            o_ext4      <= 16'd0;
        end else if (i_ce) begin
            o_valid <= 1'b0;
            o_opcode_valid <= 1'b0;
            o_err <= 1'b0;
            if (i_start) begin
                r_pc    <= i_pc;
                o_late_bad <= 1'b0;
                r_state <= OPCODE_WAIT;
            end else
            case (r_state)
                IDLE: ;
                OPCODE_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_opcode <= i_bus_rdat;
                        o_opcode_valid <= 1'b1;
                        r_state  <= OPCODE_HOLD;
                    end
                end
                OPCODE_HOLD: if (i_ext_words_valid) begin
                    r_ext_words <= i_ext_words;
                    r_late      <= i_late;
                    r_ext_idx   <= 2'd0;
                    o_instruction_words <= i_ext_words + 3'd1;
                    o_next_pc <= r_pc + ({29'd0, i_ext_words} + 32'd1) * 32'd2;
                    r_state <= (i_ext_words == 3'd0) ? IDLE : EXT_WAIT;
                    if (i_ext_words == {1'b0, i_late}) o_valid <= 1'b1;
                end
                EXT_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin
                        o_err      <= !o_late_any;
                        o_late_bad <= o_late_any;
                        r_state    <= IDLE;
                    end
                    else begin
                        case (r_ext_idx)
                            2'd0: o_ext1 <= i_bus_rdat;
                            2'd1: o_ext2 <= i_bus_rdat;
                            2'd2: o_ext3 <= i_bus_rdat;
                            default: o_ext4 <= i_bus_rdat;
                        endcase
                        o_valid <= ({1'b0, r_ext_idx} + {1'b0, r_late} + 3'd1 == r_ext_words);
                        if ({1'b0, r_ext_idx} + 3'd1 == r_ext_words) begin
                            r_state <= IDLE;
                        end else begin
                            r_ext_idx <= r_ext_idx + 2'd1;
                        end
                    end
                end
                default: r_state <= IDLE;
            endcase
        end
    end
    // Unread: address bits above A23.
    logic w_unused;
    assign w_unused = &{1'b0, w_ext_adr[31:24], w_nxt_adr[31:24]};

endmodule : mot_68000_fetch_sequencer
`default_nettype wire
