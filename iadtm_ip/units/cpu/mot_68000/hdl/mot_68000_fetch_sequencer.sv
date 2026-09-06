//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_fetch_sequencer.sv
//  Module:      mot_68000_fetch_sequencer
//  Description:
//      Bus-backed instruction fetch sequencer. After a start pulse it reads the opcode
//      word at the supplied PC, then waits for the decoded extension count before
//      reading one or two extension words in order. The caller receives an opcode-valid
//      pulse before supplying that count, then a valid pulse for the complete prefix.
//      The sequencer does not alter the architectural PC; that commit remains owned by
//      the CPU controller.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_fetch_sequencer
(   input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_start,
    input  wire [31:0] i_pc,
    input  wire [ 1:0] i_ext_words,
    input  wire        i_ext_words_valid,
    output logic        o_bus_req,
    output logic [23:0] o_bus_adr,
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
    output logic [15:0] o_ext2
);

    typedef enum logic [3:0] {IDLE, OPCODE_REQ, OPCODE_WAIT, OPCODE_HOLD, EXT1_REQ,
                              EXT1_WAIT, EXT2_REQ, EXT2_WAIT} state_t;
    state_t r_state;
    logic [31:0] r_pc;
    logic [1:0]  r_ext_words;

    logic [31:0] w_pc_plus_2;
    logic [31:0] w_pc_plus_4;

    assign o_busy = (r_state != IDLE);
    assign w_pc_plus_2 = r_pc + 32'd2;
    assign w_pc_plus_4 = r_pc + 32'd4;

    always_comb begin
        o_bus_req  = (r_state == OPCODE_REQ) || (r_state == EXT1_REQ) ||
                     (r_state == EXT2_REQ);
        o_bus_adr = r_pc[23:0];
        if (r_state == EXT1_REQ || r_state == EXT1_WAIT)
            o_bus_adr = w_pc_plus_2[23:0];
        else if (r_state == EXT2_REQ || r_state == EXT2_WAIT)
            o_bus_adr = w_pc_plus_4[23:0];
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state     <= IDLE;
            r_pc        <= 32'd0;
            r_ext_words <= 2'd0;
            o_valid     <= 1'b0;
            o_opcode_valid <= 1'b0;
            o_err     <= 1'b0;
            o_instruction_words <= 3'd0;
            o_next_pc <= 32'd0;
            o_opcode    <= 16'd0;
            o_ext1      <= 16'd0;
            o_ext2      <= 16'd0;
        end else begin
            o_valid <= 1'b0;
            o_opcode_valid <= 1'b0;
            o_err <= 1'b0;
            case (r_state)
                IDLE: if (i_start) begin
                    r_pc        <= i_pc;
                    r_state     <= OPCODE_REQ;
                end
                OPCODE_REQ: r_state <= OPCODE_WAIT;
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
                    o_instruction_words <= {1'b0, i_ext_words} + 3'd1;
                    o_next_pc <= r_pc + ({30'd0, i_ext_words} + 32'd1) * 32'd2;
                    r_state <= (i_ext_words == 2'd0) ? IDLE : EXT1_REQ;
                    if (i_ext_words == 2'd0) o_valid <= 1'b1;
                end
                EXT1_REQ: r_state <= EXT1_WAIT;
                EXT1_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_ext1  <= i_bus_rdat;
                        r_state <= (r_ext_words == 2'd1) ? IDLE : EXT2_REQ;
                        if (r_ext_words == 2'd1) o_valid <= 1'b1;
                    end
                end
                EXT2_REQ: r_state <= EXT2_WAIT;
                EXT2_WAIT: if (i_bus_done) begin
                    if (i_bus_err) begin o_err <= 1'b1; r_state <= IDLE; end
                    else begin
                        o_ext2  <= i_bus_rdat;
                        o_valid <= 1'b1;
                        r_state <= IDLE;
                    end
                end
                default: r_state <= IDLE;
            endcase
        end
    end
endmodule : mot_68000_fetch_sequencer
`default_nettype wire
