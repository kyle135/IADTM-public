//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        scn2681.sv
//  Module:      scn2681
//  Description:
//      Signetics SCN2681 dual asynchronous receiver/transmitter: two scn2681_channel
//      blocks, the baud rate generator, the 16-bit counter/timer, the interrupt
//      registers, the seven-pin input port with its change detectors and the eight-pin
//      output port. One clock domain: the 3.6864 MHz crystal is a clock enable.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module scn2681
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_x1_en,              // One pulse per 3.6864 MHz crystal cycle
    //------------------------------------------//---------------------------------------
    // Register bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write strobe, one clock an access
    input  wire           i_rd,                 // Read strobe, one clock an access
    input  wire  [3:0]    i_adr,                // Register, A3-A0
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_rdat,               // Read data, combinational from i_adr
    output logic          o_irq_n,              // Interrupt request, active low
    //------------------------------------------//---------------------------------------
    // Serial and port pins                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rxd_a,              // Channel A receive data
    output wire           o_txd_a,              // Channel A transmit data
    input  wire           i_rxd_b,              // Channel B receive data
    output wire           o_txd_b,              // Channel B transmit data
    input  wire  [6:0]    i_ip,                 // Input port IP0-IP6
    output logic [7:0]    o_op                  // Output port OP0-OP7
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] ADR_SR_A   = 4'h1;   // Status A; write: clock select A
    localparam logic [3:0] ADR_IPCR   = 4'h4;   // Input port change; write: ACR
    localparam logic [3:0] ADR_ISR    = 4'h5;   // Interrupt status; write: IMR
    localparam logic [3:0] ADR_CTU    = 4'h6;   // Counter/timer, high byte
    localparam logic [3:0] ADR_CTL    = 4'h7;   // Counter/timer, low byte
    localparam logic [3:0] ADR_SR_B   = 4'h9;   // Status B; write: clock select B
    localparam logic [3:0] ADR_IP     = 4'hD;   // Input port; write: OPCR
    localparam logic [3:0] ADR_START  = 4'hE;   // Start counter; write: set output bits
    localparam logic [3:0] ADR_STOP   = 4'hF;   // Stop counter; write: reset output bits
    localparam logic [6:0] SAMPLE_DIV = 7'd96;  // Input port samples: 3.6864 MHz / 96

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registers
    logic [ 7:0] r_csr [2];                     // Clock selects: receiver, transmitter
    logic [ 7:0] r_acr;                         // Auxiliary control register
    logic [ 7:0] r_imr;                         // Interrupt mask
    logic [ 7:0] r_opcr;                        // Output port configuration
    logic [ 7:0] r_opr;                         // Output port register
    logic [15:0] r_ct_preset;                   // CTUR, CTLR
    logic [ 7:0] c_isr;                         // Interrupt status

    // Pins
    logic [ 8:0] r_sync_0;                      // First synchronizer stage
    logic [ 8:0] r_sync_1;                      // Second stage: RxDB, RxDA, IP6-IP0
    wire  [ 6:0] w_ip;                          // Synchronized input port
    logic [ 6:0] r_samp_cnt;                    // Input port sample divider
    logic        r_samp_valid;                  // The first sample was taken
    logic [ 3:0] r_samp;                        // IP3-IP0 at the last sample
    logic [ 3:0] r_level;                       // ... and as two samples agreed on
    logic [ 3:0] r_delta;                       // Changes since IPCR was read

    // Channels, A first
    wire  [ 7:0] w_mr [2];                      // Mode register pointed at
    wire  [ 7:0] w_sr [2];                      // Status register
    wire  [ 7:0] w_rhr [2];                     // Receive holding register
    wire  [ 1:0] w_tx_rdy;                      // Transmitter ready
    wire  [ 1:0] w_rx_int;                      // Receiver ready or FIFO full
    wire  [ 1:0] w_delta_break;                 // Change in break
    wire  [ 1:0] w_tx_wave;                     // Transmitter clocks
    wire  [ 1:0] w_txc_1x;                      // Transmitter 1x clocks
    wire  [ 1:0] w_rxc_1x;                      // Receiver 1x clocks
    wire  [ 1:0] w_txd;                         // Transmit data
    wire  [ 1:0] w_rts_block;                   // Hold RTS high
    wire  [ 1:0] w_rts_clr;                     // Clear RTS in the output port register

    // Counter/timer
    logic [15:0] r_ct;                          // Count
    logic        r_ct_run;                      // Counter mode: counting
    logic        r_ct_out;                      // Output wave
    logic        r_ct_ready;                    // Counter ready, ISR[3]
    logic [ 3:0] r_ct_pre;                      // Divide by 16
    logic        r_ct_src;                      // Clock source on the previous clock
    logic        c_ct_src;                      // Clock source other than the crystal
    logic        c_ct_raw;                      // Clock source edge, before the divider
    logic        c_ct_tick;                     // Count now
    wire         w_timer;                       // Timer mode, not counter mode
    wire         w_ct_div16;                    // This source is divided by 16
    wire         w_ct_start;                    // Start counter command
    wire         w_ct_stop;                     // Stop counter command

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_ip       = r_sync_1[6:0];
    assign o_txd_a    = w_txd[0];
    assign o_txd_b    = w_txd[1];

    assign w_timer    = r_acr[6];
    assign w_ct_div16 = (r_acr[6:4] == 3'd3) || (r_acr[6:4] == 3'd5) || (r_acr[6:4] == 3'd7);
    assign w_ct_start = i_rd && (i_adr == ADR_START);
    assign w_ct_stop  = i_rd && (i_adr == ADR_STOP);

    always_comb begin : COUNTER_CLOCK
        case (r_acr[6:4])
            3'd1:    c_ct_src = w_txc_1x[0];
            3'd2:    c_ct_src = w_txc_1x[1];
            default: c_ct_src = w_ip[2];
        endcase
        case (r_acr[6:4])
            3'd3, 3'd6, 3'd7: c_ct_raw = i_x1_en;
            default:          c_ct_raw = c_ct_src && !r_ct_src;
        endcase
        c_ct_tick = c_ct_raw && (!w_ct_div16 || (r_ct_pre == 4'd15));
    end : COUNTER_CLOCK

    assign c_isr   = {|(r_delta & r_acr[3:0]), w_delta_break[1], w_rx_int[1], w_tx_rdy[1],
                      r_ct_ready,              w_delta_break[0], w_rx_int[0], w_tx_rdy[0]};
    assign o_irq_n = ~|(c_isr & r_imr);

    always_comb begin : READ_DATA
        case (i_adr)
            4'h0:     o_rdat = w_mr[0];
            ADR_SR_A: o_rdat = w_sr[0];
            4'h3:     o_rdat = w_rhr[0];
            ADR_IPCR: o_rdat = {r_delta, w_ip[3:0]};
            ADR_ISR:  o_rdat = c_isr;
            ADR_CTU:  o_rdat = r_ct[15:8];
            ADR_CTL:  o_rdat = r_ct[7:0];
            4'h8:     o_rdat = w_mr[1];
            ADR_SR_B: o_rdat = w_sr[1];
            4'hB:     o_rdat = w_rhr[1];
            ADR_IP:   o_rdat = {1'b1, w_ip};
            default:  o_rdat = 8'hFF;           // Reserved, and the counter commands
        endcase
    end : READ_DATA

    // The pins are the complement of the register, or of the status bit put there.
    always_comb begin : OUTPUT_PORT
        o_op      = ~r_opr;
        o_op[1:0] = ~r_opr[1:0] | w_rts_block;
        case (r_opcr[1:0])
            2'b01:   o_op[2] = w_tx_wave[0];
            2'b10:   o_op[2] = w_txc_1x[0];
            2'b11:   o_op[2] = w_rxc_1x[0];
            default: o_op[2] = ~r_opr[2];
        endcase
        case (r_opcr[3:2])
            2'b01:   o_op[3] = r_ct_out;
            2'b10:   o_op[3] = w_txc_1x[1];
            2'b11:   o_op[3] = w_rxc_1x[1];
            default: o_op[3] = ~r_opr[3];
        endcase
        if (r_opcr[4]) o_op[4] = ~w_rx_int[0];
        if (r_opcr[5]) o_op[5] = ~w_rx_int[1];
        if (r_opcr[6]) o_op[6] = ~w_tx_rdy[0];
        if (r_opcr[7]) o_op[7] = ~w_tx_rdy[1];
    end : OUTPUT_PORT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_csr[0]    <= '0;
            r_csr[1]    <= '0;
            r_acr       <= '0;
            r_imr       <= '0;
            r_opcr      <= '0;
            r_opr       <= '0;
            r_ct_preset <= '0;
        end
        else begin
            r_opr[1:0] <= r_opr[1:0] & ~w_rts_clr;
            if (i_wr) begin
                case (i_adr)
                    ADR_SR_A:  r_csr[0]          <= i_wdat;
                    ADR_SR_B:  r_csr[1]          <= i_wdat;
                    ADR_IPCR:  r_acr             <= i_wdat;
                    ADR_ISR:   r_imr             <= i_wdat;
                    ADR_CTU:   r_ct_preset[15:8] <= i_wdat;
                    ADR_CTL:   r_ct_preset[ 7:0] <= i_wdat;
                    ADR_IP:    r_opcr            <= i_wdat;
                    ADR_START: r_opr             <= r_opr | i_wdat;
                    ADR_STOP:  r_opr             <= r_opr & ~i_wdat;
                    default: ;                  // The channels decode their own
                endcase
            end
        end
    end : REGISTERS

    always_ff @(posedge i_clk) begin : INPUT_PORT
        if (!i_rst_n) begin
            r_sync_0     <= '1;
            r_sync_1     <= '1;
            r_samp_cnt   <= '0;
            r_samp_valid <= 1'b0;
            r_samp       <= '0;
            r_level      <= '0;
            r_delta      <= '0;
        end
        else begin
            r_sync_0 <= {i_rxd_b, i_rxd_a, i_ip};
            r_sync_1 <= r_sync_0;
            if (i_rd && (i_adr == ADR_IPCR))
                r_delta <= '0;
            if (i_x1_en) begin
                r_samp_cnt <= r_samp_cnt + 7'd1;
                if (r_samp_cnt == SAMPLE_DIV - 7'd1) begin
                    r_samp_cnt   <= '0;
                    r_samp_valid <= 1'b1;
                    r_samp       <= w_ip[3:0];
                    if (!r_samp_valid)
                        r_level <= w_ip[3:0];   // The levels at reset are not a change
                    else begin
                        // A new level counts when two samples in a row show it.
                        for (int i = 0; i < 4; i++) begin
                            if ((w_ip[i] == r_samp[i]) && (w_ip[i] != r_level[i])) begin
                                r_level[i] <= w_ip[i];
                                r_delta[i] <= 1'b1;
                            end
                        end
                    end
                end
            end
        end
    end : INPUT_PORT

    // Timer mode always runs: a square wave of twice the preset, ready once a cycle.
    // Counter mode counts down from a start command, through 0 and on to FFFF.
    always_ff @(posedge i_clk) begin : COUNTER_TIMER
        if (!i_rst_n) begin
            r_ct       <= '0;
            r_ct_run   <= 1'b0;
            r_ct_out   <= 1'b1;
            r_ct_ready <= 1'b0;
            r_ct_pre   <= '0;
            r_ct_src   <= 1'b0;
        end
        else begin
            r_ct_src <= c_ct_src;
            if (c_ct_raw)
                r_ct_pre <= r_ct_pre + 4'd1;

            if (c_ct_tick && w_timer) begin
                if (r_ct <= 16'd1) begin
                    r_ct     <= r_ct_preset;
                    r_ct_out <= !r_ct_out;
                    if (!r_ct_out)
                        r_ct_ready <= 1'b1;
                end
                else
                    r_ct <= r_ct - 16'd1;
            end
            else if (c_ct_tick && r_ct_run) begin
                r_ct <= r_ct - 16'd1;
                if (r_ct == 16'd1) begin
                    r_ct_out   <= 1'b0;
                    r_ct_ready <= 1'b1;
                end
            end

            if (w_ct_start) begin
                r_ct     <= r_ct_preset;
                r_ct_out <= 1'b1;
                r_ct_run <= !w_timer;
                r_ct_pre <= '0;
            end
            if (w_ct_stop) begin
                r_ct_ready <= 1'b0;
                r_ct_run   <= 1'b0;
                if (!w_timer)
                    r_ct_out <= 1'b1;
            end
            if (i_wr && (i_adr == ADR_IPCR) && (i_wdat[6] != w_timer)) begin
                r_ct_run <= 1'b0;               // The other mode starts afresh
                r_ct_out <= 1'b1;
            end
        end
    end : COUNTER_TIMER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    genvar gi;
    generate
        for (gi = 0; gi < 2; gi = gi + 1) begin : GEN_CHANNEL
            wire w_sel = (i_adr[3] == gi);      // Access to this channel's registers
            wire w_tx_x1;                       // Transmitter clock is 1x
            wire w_rx_wave;                     // Receiver clock
            wire w_rx_x1;                       // ... is 1x

            scn2681_clock_select
            u_tx_clock                                     //----------------------------
            (   //-----------------------------------------//----------------------------
                // Port Group                              // Direction, width, description
                //-----------------------------------------//----------------------------
                .i_clk          ( i_clk                 ), // [I][1]   Clock
                .i_rst_n        ( i_rst_n               ), // [I][1]   Reset active-low
                .i_x1_en        ( i_x1_en               ), // [I][1]   Crystal pulse
                .i_timer        ( r_ct_out              ), // [I][1]   Counter/timer wave
                .i_ip           ( w_ip[3 + 2*gi]        ), // [I][1]   IP3 (A), IP5 (B)
                .i_set          ( r_acr[7]              ), // [I][1]   Baud rate set
                .i_sel          ( r_csr[gi][3:0]        ), // [I][4]   Clock select
                .o_wave         ( w_tx_wave[gi]         ), // [O][1]   Clock
                .o_x1_mode      ( w_tx_x1               )); // [O][1]  1x clock

            scn2681_clock_select
            u_rx_clock                                     //----------------------------
            (   //-----------------------------------------//----------------------------
                // Port Group                              // Direction, width, description
                //-----------------------------------------//----------------------------
                .i_clk          ( i_clk                 ), // [I][1]   Clock
                .i_rst_n        ( i_rst_n               ), // [I][1]   Reset active-low
                .i_x1_en        ( i_x1_en               ), // [I][1]   Crystal pulse
                .i_timer        ( r_ct_out              ), // [I][1]   Counter/timer wave
                .i_ip           ( w_ip[4 + 2*gi]        ), // [I][1]   IP4 (A), IP6 (B)
                .i_set          ( r_acr[7]              ), // [I][1]   Baud rate set
                .i_sel          ( r_csr[gi][7:4]        ), // [I][4]   Clock select
                .o_wave         ( w_rx_wave             ), // [O][1]   Clock
                .o_x1_mode      ( w_rx_x1               )); // [O][1]  1x clock

            scn2681_channel
            u_channel                                      //----------------------------
            (   //-----------------------------------------//----------------------------
                // Port Group                              // Direction, width, description
                //-----------------------------------------//----------------------------
                .i_clk          ( i_clk                 ), // [I][1]   Clock
                .i_rst_n        ( i_rst_n               ), // [I][1]   Reset active-low
                .i_tx_wave      ( w_tx_wave[gi]         ), // [I][1]   Transmitter clock
                .i_tx_x1        ( w_tx_x1               ), // [I][1]   ... is 1x
                .i_rx_wave      ( w_rx_wave             ), // [I][1]   Receiver clock
                .i_rx_x1        ( w_rx_x1               ), // [I][1]   ... is 1x
                .o_txc_1x       ( w_txc_1x[gi]          ), // [O][1]   Transmitter 1x clock
                .o_rxc_1x       ( w_rxc_1x[gi]          ), // [O][1]   Receiver 1x clock
                .i_mr_wr        ( i_wr && w_sel && (i_adr[2:0] == 3'd0) ), // [I][1] MR
                .i_mr_rd        ( i_rd && w_sel && (i_adr[2:0] == 3'd0) ), // [I][1] MR
                .i_cr_wr        ( i_wr && w_sel && (i_adr[2:0] == 3'd2) ), // [I][1] CR
                .i_thr_wr       ( i_wr && w_sel && (i_adr[2:0] == 3'd3) ), // [I][1] THR
                .i_rhr_rd       ( i_rd && w_sel && (i_adr[2:0] == 3'd3) ), // [I][1] RHR
                .i_wdat         ( i_wdat                ), // [I][8]   Write data
                .o_mr           ( w_mr[gi]              ), // [O][8]   Mode register
                .o_sr           ( w_sr[gi]              ), // [O][8]   Status register
                .o_rhr          ( w_rhr[gi]             ), // [O][8]   Received character
                .o_tx_rdy       ( w_tx_rdy[gi]          ), // [O][1]   Transmitter ready
                .o_rx_int       ( w_rx_int[gi]          ), // [O][1]   Receiver interrupt
                .o_delta_break  ( w_delta_break[gi]     ), // [O][1]   Change in break
                .i_rxd          ( r_sync_1[7 + gi]      ), // [I][1]   Receive data
                .o_txd          ( w_txd[gi]             ), // [O][1]   Transmit data
                .i_cts_n        ( w_ip[gi]              ), // [I][1]   CTS: IP0 (A), IP1 (B)
                .o_rts_block    ( w_rts_block[gi]       ), // [O][1]   Hold RTS high
                .o_rts_clr      ( w_rts_clr[gi]         )); // [O][1]  Clear RTS
        end : GEN_CHANNEL
    endgenerate

endmodule : scn2681
`default_nettype wire
