//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sdram_hy57v641620_controller.sv
//  Module:      sdram_hy57v641620_controller
//  Description:
//      Minimal single-request SDR SDRAM controller for HY57V641620 (64 Mbit, x16).
//      Intended for low-bandwidth accesses (the 6502 user RAM on the EP4CE6 boards,
//      apb_sdram's SD_HY57V641620 engine).
//
//      Features:
//        - JEDEC-style init: power-up wait, PRECHARGE ALL, 2x AUTO REFRESH, LOAD MODE
//        - Mode register: burst length 1, sequential, CAS latency CAS_LATENCY, A8-A11 0
//        - Single 16-bit read/write command interface, byte masks on L/U DQM
//        - Auto-precharge on each access
//        - Periodic auto-refresh when idle (tREFI 7.8 us)
//
//      Timing: every command gap (tRP, tRC, tRCD, tRAS, tWR + tRP, tMRD) is derived
//      from CLK_HZ and the T_*_NS parameters. The defaults are conservative values for
//      the HY57V641620 family; check them against the fitted part's speed grade.
//      Read data is captured at the CAS_LATENCY-th clock after the READ command edge,
//      plus RD_CAP_CYC clocks for boards whose clock forwarding or flight time moves
//      the data later. o_sd_clk is i_clk (same edge); above ~50 MHz forward a
//      phase-shifted clock instead and tune RD_CAP_CYC.
//
//  Date:        2026-06-03 (timing and mode register reworked 2026-12-08)
//---------------------------------------------------------------------------------------
`default_nettype none
module sdram_hy57v641620_controller
#(
    parameter integer CLK_HZ      = 25_000_000, // i_clk frequency
    parameter integer CAS_LATENCY = 2,          // 2 or 3 (written to the mode register)
    parameter integer RD_CAP_CYC  = 0,          // extra read-capture delay, clocks
    parameter integer T_RCD_NS    = 20,         // ACTIVE -> READ/WRITE
    parameter integer T_RP_NS     = 20,         // PRECHARGE period
    parameter integer T_RC_NS     = 70,         // ACTIVE/REFRESH -> ACTIVE/REFRESH
    parameter integer T_RAS_NS    = 49,         // ACTIVE -> PRECHARGE (min)
    parameter integer T_WR_CYC    = 2           // last write data -> PRECHARGE, clocks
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

    // Nanoseconds to clocks, rounded up.
    function automatic int ns2cyc(input int ns);
        ns2cyc = int'((longint'(ns) * longint'(CLK_HZ) + 64'd999_999_999) / 64'd1_000_000_000);
    endfunction

    function automatic int max2(input int a, input int b);
        max2 = (a > b) ? a : b;
    endfunction

    localparam int INIT_WAIT_CYCLES = CLK_HZ / 5_000;                 // 200 us
    localparam int REFRESH_CYCLES   = int'((longint'(CLK_HZ) * 78) / 10_000_000); // 7.8 us
    localparam int C_RCD = max2(ns2cyc(T_RCD_NS), 1);
    localparam int C_RP  = max2(ns2cyc(T_RP_NS),  1);
    localparam int C_RC  = max2(ns2cyc(T_RC_NS),  1);
    localparam int C_RAS = max2(ns2cyc(T_RAS_NS), 1);

    // Each gap below is in clocks between the two commands on the pins. The FSM's
    // own path between two commands already takes the number of clocks noted, and
    // the r_counter wait adds the rest.
    //   PRECHARGE ALL -> REFRESH:   tRP          (path 2 through ST_WAIT)
    //   REFRESH -> REFRESH / LMR:   tRC          (path 2 through ST_WAIT)
    //   REFRESH -> ACTIVE:          tRC          (path 3: WAIT, IDLE, ACTIVATE)
    //   ACTIVE -> READ/WRITE:       max(tRCD, tRAS - 1), so the auto-precharge that
    //                               starts one clock after a BL1 access meets tRAS
    //                               (path 2: WAIT_RCD, then the command)
    //   WRITE -> ACTIVE/REFRESH:    tWR + tRP, and tRC from the ACTIVE (path 3 + N_WR)
    //   READ  -> ACTIVE/REFRESH:    1 + tRP, and tRC from the ACTIVE
    //                               (path CAS_LATENCY + RD_CAP_CYC + 3, + N_RD + 1)
    localparam int N_PRE = max2(C_RP - 2, 0);
    localparam int N_REF = max2(C_RC - 2, 0);
    localparam int N_RFA = max2(C_RC - 3, 0);
    localparam int N_RCD = max2(max2(C_RCD, C_RAS - 1) - 2, 0);
    localparam int G_AC  = N_RCD + 2;                                  // ACTIVE -> READ/WRITE
    localparam int N_WR  = max2(max2(T_WR_CYC + C_RP, C_RC - G_AC) - 3, 0);
    localparam int N_RD  = max2(max2(1 + C_RP, C_RC - G_AC) - (CAS_LATENCY + RD_CAP_CYC + 3), 0);
    localparam int N_CAS = CAS_LATENCY + RD_CAP_CYC - 1;

    // Burst length 1 (A2:A0 = 000), sequential (A3 = 0), CAS latency in A6:A4,
    // standard operation (A8:A7 = 00), burst write (A9 = 0), A11:A10 = 0.
    localparam logic [11:0] MODE_REG_VALUE = 12'(CAS_LATENCY << 4);

    // Elaboration-time checks for the simulators. Quartus 18.0 Standard does not
    // accept $error in a generate block (syntax error 10170), so synthesis skips them.
    // synthesis translate_off
    if (CAS_LATENCY != 2 && CAS_LATENCY != 3) begin : gen_bad_cas
        $error("sdram_hy57v641620_controller: CAS_LATENCY must be 2 or 3");
    end
    if (INIT_WAIT_CYCLES > 65535) begin : gen_bad_clk
        $error("sdram_hy57v641620_controller: CLK_HZ too high for the 16-bit init counter");
    end
    // synthesis translate_on

    typedef enum logic [4:0] {
        ST_RESET_WAIT  = 5'd0,
        ST_INIT_PRE    = 5'd1,
        ST_INIT_REF1   = 5'd2,
        ST_INIT_MRS    = 5'd4,
        ST_IDLE        = 5'd5,
        ST_REFRESH     = 5'd6,
        ST_ACTIVATE    = 5'd7,
        ST_WAIT_RCD    = 5'd8,
        ST_READ_CMD    = 5'd9,
        ST_WAIT_CAS    = 5'd10,
        ST_READ_DATA   = 5'd11,
        ST_WRITE_CMD   = 5'd12,
        ST_WRITE_WAIT  = 5'd13,
        ST_WAIT        = 5'd14
    } state_t;

    state_t      r_state;
    state_t      r_next;           // ST_WAIT's successor
    logic [15:0] r_counter;
    logic [2:0]  r_init_refs;      // init AUTO REFRESHes still to issue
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
            r_next            <= ST_IDLE;
            r_counter         <= 16'd0;
            r_init_refs       <= 3'd0;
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

            if (r_refresh_counter < 16'(REFRESH_CYCLES))
                r_refresh_counter <= r_refresh_counter + 16'd1;

            unique case (r_state)
                ST_RESET_WAIT: begin
                    if (r_counter < 16'(INIT_WAIT_CYCLES)) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else begin
                        r_counter <= 16'd0;
                        r_state   <= ST_INIT_PRE;
                    end
                end

                // PRECHARGE ALL, then tRP.
                ST_INIT_PRE: begin
                    o_sd_cs_n   <= 1'b0;
                    o_sd_ras_n  <= 1'b0;
                    o_sd_we_n   <= 1'b0;
                    o_sd_a[10]  <= 1'b1;
                    r_init_refs <= 3'd2;
                    r_counter   <= 16'(N_PRE);
                    r_next      <= ST_INIT_REF1;
                    r_state     <= ST_WAIT;
                end

                // Two AUTO REFRESHes, each followed by tRC.
                ST_INIT_REF1: begin
                    o_sd_cs_n   <= 1'b0;
                    o_sd_ras_n  <= 1'b0;
                    o_sd_cas_n  <= 1'b0;
                    r_init_refs <= r_init_refs - 3'd1;
                    r_counter   <= 16'(N_REF);
                    r_next      <= (r_init_refs == 3'd1) ? ST_INIT_MRS : ST_INIT_REF1;
                    r_state     <= ST_WAIT;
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
                    r_state    <= ST_IDLE;     // tMRD (2): IDLE and ACTIVATE come first
                end

                // Count r_counter down to 0, then go to r_next.
                ST_WAIT: begin
                    if (r_counter != 16'd0)
                        r_counter <= r_counter - 16'd1;
                    else
                        r_state   <= r_next;
                end

                ST_IDLE: begin
                    if (r_refresh_counter >= 16'(REFRESH_CYCLES)) begin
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
                    r_counter  <= 16'(N_RFA);
                    r_next     <= ST_IDLE;
                    r_state    <= ST_WAIT;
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
                    if (r_counter != 16'(N_RCD)) begin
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

                // The READ is on the pins one clock after ST_READ_CMD; its data is
                // captured CAS_LATENCY + RD_CAP_CYC clocks after that, in ST_READ_DATA.
                ST_WAIT_CAS: begin
                    if (r_counter != 16'(N_CAS)) begin
                        r_counter <= r_counter + 16'd1;
                    end
                    else begin
                        r_state <= ST_READ_DATA;
                    end
                end

                ST_READ_DATA: begin
                    o_rsp_rdata <= io_sd_dq;
                    o_rsp_valid <= 1'b1;
                    r_counter   <= 16'(N_RD);
                    r_next      <= ST_IDLE;
                    r_state     <= (N_RD == 0) ? ST_IDLE : ST_WAIT;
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
                    if (r_counter != 16'(N_WR)) begin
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
