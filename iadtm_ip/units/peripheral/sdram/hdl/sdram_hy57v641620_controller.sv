//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_hy57v641620_controller.sv
//  Module:      sdram_hy57v641620_controller
//  Description:
//      Minimal single-request SDR SDRAM controller for HY57V641620 (64 Mbit, x16).
//      Intended for low-bandwidth APB-driven accesses on the 25 MHz Cyclone IV top.
//
//      Features:
//        - JEDEC-style init sequence (power-up wait, precharge-all, 2x refresh, MRS)
//        - Single 16-bit read/write command interface
//        - Auto-precharge on each access
//        - Periodic auto-refresh when idle
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module sdram_hy57v641620_controller
#(
    parameter integer CLK_HZ = 25_000_000
) (
    input  wire         i_clk,
    input  wire         i_rst_n,

    input  wire         i_cmd_valid,
    input  wire         i_cmd_write,
    input  wire [23:0]  i_cmd_addr,
    input  wire [15:0]  i_cmd_wdata,
    input  wire [1:0]   i_cmd_wstrb,
    output wire         o_cmd_ready,

    output logic        o_rsp_valid,
    output logic [15:0] o_rsp_rdata,

    output logic        o_init_done,
    output wire         o_busy,

    output wire         o_sd_clk,
    output logic        o_sd_cke,
    output logic        o_sd_cs_n,
    output logic        o_sd_ras_n,
    output logic        o_sd_cas_n,
    output logic        o_sd_we_n,
    output logic        o_sd_ldqm,
    output logic        o_sd_udqm,
    output logic [1:0]  o_sd_bs,
    output logic [11:0] o_sd_a,
    inout  wire [15:0]  io_sd_dq
);

    localparam int INIT_WAIT_CYCLES    = (CLK_HZ / 5_000);
    localparam int REFRESH_CYCLES       = (CLK_HZ * 78) / 10_000_000;
    localparam int T_RCD_CYCLES         = 1;
    localparam int CAS_LATENCY_CYCLES   = 2;
    localparam int WRITE_RECOVERY_CYCLES = 2;

    localparam logic [11:0] MODE_REG_VALUE = 12'h121;

    typedef enum logic [4:0] {
        ST_RESET_WAIT  = 5'd0,
        ST_INIT_PRE    = 5'd1,
        ST_INIT_REF1   = 5'd2,
        ST_INIT_REF2   = 5'd3,
        ST_INIT_MRS    = 5'd4,
        ST_IDLE        = 5'd5,
        ST_REFRESH     = 5'd6,
        ST_ACTIVATE    = 5'd7,
        ST_WAIT_RCD    = 5'd8,
        ST_READ_CMD    = 5'd9,
        ST_WAIT_CAS    = 5'd10,
        ST_READ_DATA   = 5'd11,
        ST_WRITE_CMD   = 5'd12,
        ST_WRITE_WAIT  = 5'd13
    } state_t;

    state_t      r_state;
    logic [15:0] r_counter;
    logic [15:0] r_refresh_counter;

    logic [23:0] r_cmd_addr;
    logic [15:0] r_cmd_wdata;
    logic [1:0]  r_cmd_wstrb;
    logic        r_cmd_write;

    logic [15:0] r_dq_out;
    logic        r_dq_oe;

    wire [11:0] w_row_addr;
    wire [7:0]  w_col_addr;
    wire [1:0]  w_bank_addr;

    assign w_col_addr  = r_cmd_addr[7:0];
    assign w_bank_addr = r_cmd_addr[9:8];
    assign w_row_addr  = r_cmd_addr[21:10];

    // Only addr[21:0] feed the row/bank/column; the upper bits are unused here.
    wire w_unused = &{1'b0, r_cmd_addr[23:22]};

    assign io_sd_dq = r_dq_oe ? r_dq_out : 16'hzzzz;

    assign o_sd_clk   = i_clk;
    assign o_busy     = (r_state != ST_IDLE);
    assign o_cmd_ready = o_init_done && (r_state == ST_IDLE);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : SDRAM_CTRL
        if (!i_rst_n) begin
            r_state           <= ST_RESET_WAIT;
            r_counter         <= 16'd0;
            r_refresh_counter <= 16'd0;

            r_cmd_addr        <= 24'd0;
            r_cmd_wdata       <= 16'd0;
            r_cmd_wstrb       <= 2'b11;
            r_cmd_write       <= 1'b0;

            o_rsp_valid       <= 1'b0;
            o_rsp_rdata       <= 16'd0;
            o_init_done       <= 1'b0;

            r_dq_out          <= 16'd0;
            r_dq_oe           <= 1'b0;

            o_sd_cke          <= 1'b0;
            o_sd_cs_n         <= 1'b1;
            o_sd_ras_n        <= 1'b1;
            o_sd_cas_n        <= 1'b1;
            o_sd_we_n         <= 1'b1;
            o_sd_ldqm         <= 1'b0;
            o_sd_udqm         <= 1'b0;
            o_sd_bs           <= 2'b00;
            o_sd_a            <= 12'd0;
        end
        else begin
            o_rsp_valid <= 1'b0;

            // Default command on each cycle is NOP.
            o_sd_cke   <= 1'b1;
            o_sd_cs_n  <= 1'b1;
            o_sd_ras_n <= 1'b1;
            o_sd_cas_n <= 1'b1;
            o_sd_we_n  <= 1'b1;
            o_sd_ldqm  <= 1'b0;
            o_sd_udqm  <= 1'b0;
            o_sd_bs    <= 2'b00;
            o_sd_a     <= 12'd0;
            r_dq_oe    <= 1'b0;

            if (r_refresh_counter < REFRESH_CYCLES[15:0])
                r_refresh_counter <= r_refresh_counter + 16'd1;

            unique case (r_state)
                ST_RESET_WAIT: begin
                    if (r_counter < INIT_WAIT_CYCLES[15:0]) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else begin
                        r_counter <= 16'd0;
                        r_state   <= ST_INIT_PRE;
                    end
                end

                ST_INIT_PRE: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_we_n  <= 1'b0;
                    o_sd_a[10] <= 1'b1;
                    r_state    <= ST_INIT_REF1;
                end

                ST_INIT_REF1: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    r_state    <= ST_INIT_REF2;
                end

                ST_INIT_REF2: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    r_state    <= ST_INIT_MRS;
                end

                ST_INIT_MRS: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    o_sd_we_n  <= 1'b0;
                    o_sd_bs    <= 2'b00;
                    o_sd_a     <= MODE_REG_VALUE;
                    o_init_done <= 1'b1;
                    r_refresh_counter <= 16'd0;
                    r_state    <= ST_IDLE;
                end

                ST_IDLE: begin
                    if (r_refresh_counter >= REFRESH_CYCLES[15:0]) begin
                        r_refresh_counter <= 16'd0;
                        r_state <= ST_REFRESH;
                    end
                    else if (i_cmd_valid) begin
                        r_cmd_addr  <= i_cmd_addr;
                        r_cmd_wdata <= i_cmd_wdata;
                        r_cmd_wstrb <= i_cmd_wstrb;
                        r_cmd_write <= i_cmd_write;
                        r_state     <= ST_ACTIVATE;
                    end
                end

                ST_REFRESH: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    r_state    <= ST_IDLE;
                end

                ST_ACTIVATE: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_ras_n <= 1'b0;
                    o_sd_bs    <= w_bank_addr;
                    o_sd_a     <= w_row_addr;
                    r_counter  <= 16'd0;
                    r_state    <= ST_WAIT_RCD;
                end

                ST_WAIT_RCD: begin
                    if (r_counter < T_RCD_CYCLES[15:0]) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else if (r_cmd_write) begin
                        r_state <= ST_WRITE_CMD;
                    end
                    else begin
                        r_state <= ST_READ_CMD;
                    end
                end

                ST_READ_CMD: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    o_sd_bs    <= w_bank_addr;
                    o_sd_a[10] <= 1'b1;
                    o_sd_a[7:0] <= w_col_addr;
                    r_counter  <= 16'd0;
                    r_state    <= ST_WAIT_CAS;
                end

                ST_WAIT_CAS: begin
                    if (r_counter < CAS_LATENCY_CYCLES[15:0]) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else begin
                        r_state <= ST_READ_DATA;
                    end
                end

                ST_READ_DATA: begin
                    o_rsp_rdata <= io_sd_dq;
                    o_rsp_valid <= 1'b1;
                    r_state     <= ST_IDLE;
                end

                ST_WRITE_CMD: begin
                    o_sd_cs_n  <= 1'b0;
                    o_sd_cas_n <= 1'b0;
                    o_sd_we_n  <= 1'b0;
                    o_sd_bs    <= w_bank_addr;
                    o_sd_a[10] <= 1'b1;
                    o_sd_a[7:0] <= w_col_addr;

                    o_sd_ldqm  <= ~r_cmd_wstrb[0];
                    o_sd_udqm  <= ~r_cmd_wstrb[1];
                    r_dq_out   <= r_cmd_wdata;
                    r_dq_oe    <= 1'b1;

                    r_counter  <= 16'd0;
                    r_state    <= ST_WRITE_WAIT;
                end

                ST_WRITE_WAIT: begin
                    if (r_counter < WRITE_RECOVERY_CYCLES[15:0]) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else begin
                        o_rsp_valid <= 1'b1;
                        r_state     <= ST_IDLE;
                    end
                end

                default: begin
                    r_state <= ST_RESET_WAIT;
                end
            endcase
        end
    end : SDRAM_CTRL

endmodule : sdram_hy57v641620_controller
`default_nettype wire
