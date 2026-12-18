//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ml505_ejtag_tunnel.sv
//  Module:      ml505_ejtag_tunnel
//  Description:
//      Carries the CPU's EJTAG TAP (FEAT-086) over the FPGA's own JTAG port, so a probe
//      on the board's JTAG header reaches it with no extra pins. A W-bit register on one
//      of the FPGA's user instructions (BSCAN_VIRTEX5, CHAIN 3: USER3, IR 0x3E2) holds a
//      batch of up to N TCK cycles for the CPU's TAP. The system clock plays the batch
//      onto o_tck/o_tms/o_tdi, a TCK period of 2 * HALF clocks, and records TDO before
//      each rising edge. host/ejtag_bridge.py turns OpenOCD's remote_bitbang into these
//      batches.
//
//      Bits shifted in (bit 0 first), acted on at Update-DR:
//        [7:0]        0xE5 runs a batch; anything else only reads the status
//        [8]          TRST asserted (o_trst_n = 0) from this batch on
//        [9]          SRST asserted (o_srst = 1) from this batch on
//        [23:16]      n, the cycles in the batch (0 to N; 0 only sets TRST and SRST)
//        [24 + 2k]    TMS of cycle k
//        [25 + 2k]    TDI of cycle k
//      Bits captured (Capture-DR, bit 0 out first):
//        [7:0]        0x4A, an ID
//        [11:8]       1, the version
//        [13:12]      Gray-coded count of finished batches
//        [14]         a batch is running
//        [15]         TDO now (1 while the TAP does not drive it)
//        [23:16]      N
//        [24 + k]     TDO before the rising edge of cycle k of the last batch
//      A batch that arrives while one runs is dropped: the bridge waits for the count
//      to step and the busy bit to clear before it sends the next. The captured bits
//      cross from i_clk without synchronizers: the results are stable once busy is
//      clear, and the count is Gray-coded.
//
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ejtag_tunnel
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer N = 116,                  // Cycles per batch (W = 24 + 2N)
    parameter integer HALF = 12,                // i_clk cycles per TCK half period (see below)
    parameter integer CHAIN = 3                 // BSCAN instruction: 3 USER3 (0x3E2), 4 USER4 (0x3E3)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // System clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // The CPU's TAP                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_tck,               // TCK (a register: put it on a clock buffer)
    output logic           o_tms,               // TMS
    output logic           o_tdi,               // TDI
    output logic           o_trst_n,            // TRST*
    output logic           o_srst,              // System reset request from the probe
    input  wire            i_tdo,               // TDO (changes on the falling edge of TCK)
    input  wire            i_tdo_oe             // TDO is driven
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer     W       = 24 + 2 * N;
    localparam logic [7:0] CMD_RUN = 8'hE5;
    localparam logic [7:0] ID      = 8'h4A;
    localparam logic [3:0] VERSION = 4'd1;

    typedef enum logic [1:0] { S_IDLE, S_LOW, S_HIGH } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [W-1:0]   r_shift;                    // The shift register (DRCK domain)
    logic [2:0]     r_update_sync;              // Update-DR & SEL, synchronized to i_clk
    logic [2*N-1:0] r_cmd;                      // The running batch's TMS/TDI pairs
    logic [7:0]     r_n;                        // Its cycle count
    logic [7:0]     r_k;                        // The cycle being played
    logic [N-1:0]   r_res;                      // TDO samples
    logic [7:0]     r_div;                      // Half-period counter
    logic [1:0]     r_seq;                      // Finished batches (Gray code)
    logic [1:0]     r_tdo_sync;                 // TDO (or 1), synchronized
    state_t         r_state;                    // Player state

    // Combinational signals
    logic           c_update;                   // A scan's Update-DR just reached i_clk
    logic           c_busy;                     // A batch is running
    logic [W-1:0]   c_status;                   // Loaded at Capture-DR

    // Wire / connectivity signals (BSCAN outputs)
    wire            w_capture;                  // Capture-DR
    wire            w_drck;                     // TCK gated to Capture/Shift-DR
    wire            w_sel;                      // This instruction is current
    wire            w_shift;                    // Shift-DR
    wire            w_tdi;                      // TDI
    wire            w_update;                   // Update-DR

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_update = r_update_sync[1] & ~r_update_sync[2];
    assign c_busy   = (r_state != S_IDLE);

    always_comb begin : STATUS
        c_status        = '0;
        c_status[7:0]   = ID;
        c_status[11:8]  = VERSION;
        c_status[13:12] = r_seq;
        c_status[14]    = c_busy;
        c_status[15]    = r_tdo_sync[1];
        c_status[23:16] = 8'(N);
        c_status[24 +: N] = r_res;
    end : STATUS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // The JTAG side. No reset: every scan starts with Capture-DR.
    always_ff @(posedge w_drck) begin : SHIFT_REGISTER
        if (w_capture)
            r_shift <= c_status;
        else if (w_shift)
            r_shift <= {w_tdi, r_shift[W-1:1]};
    end : SHIFT_REGISTER

    // The system side. r_shift is stable once Update-DR has been seen here, and is
    // copied before the next scan can reach Capture-DR.
    always_ff @(posedge i_clk) begin : PLAYER
        if (!i_rst_n) begin
            r_update_sync <= '0;
            r_cmd         <= '0;
            r_n           <= '0;
            r_k           <= '0;
            r_res         <= '0;
            r_div         <= '0;
            r_seq         <= '0;
            r_tdo_sync    <= 2'b11;
            r_state       <= S_IDLE;
            o_tck         <= 1'b0;
            o_tms         <= 1'b1;
            o_tdi         <= 1'b0;
            o_trst_n      <= 1'b1;
            o_srst        <= 1'b0;
        end
        else begin
            r_update_sync <= {r_update_sync[1:0], w_update & w_sel};
            r_tdo_sync    <= {r_tdo_sync[0], i_tdo | ~i_tdo_oe};
            case (r_state)
                S_IDLE: begin
                    if (c_update && (r_shift[7:0] == CMD_RUN)) begin
                        o_trst_n <= ~r_shift[8];
                        o_srst   <= r_shift[9];
                        r_cmd    <= r_shift[24 +: 2*N];
                        r_n      <= r_shift[23:16];
                        r_k      <= '0;
                        r_div    <= 8'(HALF - 1);
                        o_tms    <= r_shift[24];
                        o_tdi    <= r_shift[25];
                        if (r_shift[23:16] == 8'd0)
                            r_seq <= {r_seq[0], ~r_seq[1]};     // Gray increment
                        else
                            r_state <= S_LOW;
                    end
                end
                S_LOW: begin                                    // TCK low, TMS/TDI set
                    if (r_div == 8'd0) begin
                        r_res[r_k] <= r_tdo_sync[1];
                        o_tck      <= 1'b1;
                        r_div      <= 8'(HALF - 1);
                        r_state    <= S_HIGH;
                    end
                    else
                        r_div <= r_div - 8'd1;
                end
                S_HIGH: begin                                   // TCK high
                    if (r_div == 8'd0) begin
                        o_tck <= 1'b0;
                        r_div <= 8'(HALF - 1);
                        if (r_k == r_n - 8'd1) begin
                            r_seq   <= {r_seq[0], ~r_seq[1]};
                            r_state <= S_IDLE;
                        end
                        else begin
                            r_k     <= r_k + 8'd1;
                            o_tms   <= r_cmd[2 * (r_k + 8'd1)];
                            o_tdi   <= r_cmd[2 * (r_k + 8'd1) + 1];
                            r_state <= S_LOW;
                        end
                    end
                    else
                        r_div <= r_div - 8'd1;
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end : PLAYER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    BSCAN_VIRTEX5 #(.JTAG_CHAIN(CHAIN)) u_bscan
    (   .CAPTURE ( w_capture  ),                // [O][1] Capture-DR
        .DRCK    ( w_drck     ),                // [O][1] Gated TCK
        .RESET   (            ),                // [O][1] Test-Logic-Reset (unused)
        .SEL     ( w_sel      ),                // [O][1] Instruction selected
        .SHIFT   ( w_shift    ),                // [O][1] Shift-DR
        .TDI     ( w_tdi      ),                // [O][1] TDI
        .UPDATE  ( w_update   ),                // [O][1] Update-DR
        .TDO     ( r_shift[0] ));               // [I][1] TDO
endmodule : ml505_ejtag_tunnel
`default_nettype wire
