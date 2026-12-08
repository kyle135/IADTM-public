//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_gxb_analog.sv
//  Module:      gx75_gxb_analog
//  Description:
//      Transceiver reconfiguration for the PCIe quad: offset cancellation after
//      the PLL locks (as before), plus host-requested writes and reads of the
//      transmitter analog settings (VOD, 1st post-tap pre-emphasis) on all four
//      channels (HW-030). Runs on the 50 MHz reconfiguration clock.
//
//      The generated transmitter setting (pre-emphasis 1) makes the root port
//      see receive errors under DDR2 load; pre-emphasis off is clean. The block
//      writes i_vod / i_preemp (BAR0 reset values VOD 4, pre-emphasis 0) after
//      offset cancellation and again each time the PCIe core leaves reset,
//      because a link-down restores the generated values.
//
//      i_vod and i_preemp are quasi-static: the host writes them before it
//      toggles i_wr_tgl (write_all) or i_rd_tgl (read back from the channels).
//      o_status crosses back as quasi-static bits; read it when busy is 0:
//        [0]      busy (reconfiguration block busy, or a request in progress)
//        [1]      error (sticky, from alt_c3gxb_reconfig)
//        [7:4]    requests completed (wraps)
//        [19:8]   VOD per channel, 3 bits each (channel 0 = [10:8])
//        [39:20]  pre-emphasis per channel, 5 bits each (channel 0 = [24:20])
//      [39:8] are the values last written, or last read back.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_gxb_analog
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                   // 50 MHz reconfiguration clock
    input  wire        i_rst,                   // Offset-cancellation reset (PLL not locked)
    input  wire        i_core_rst_n,            // PCIe core reset (core clock domain)
    //------------------------------------------//---------------------------------------
    // Requests (PCIe core clock domain)        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [2:0]  i_vod,                   // VOD setting for all channels
    input  wire [4:0]  i_preemp,                // Pre-emphasis setting for all channels
    input  wire        i_wr_tgl,                // Toggle: write the settings
    input  wire        i_rd_tgl,                // Toggle: read the settings back
    output wire [39:0] o_status,                // See above
    //------------------------------------------//---------------------------------------
    // Transceiver                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [4:0]  i_reconfig_fromgxb,      // From the quad
    output wire [3:0]  o_reconfig_togxb,        // To the quad
    output wire        o_busy                   // To the hard IP (reconfig_busy)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    localparam [1:0] S_IDLE = 2'd0, S_START = 2'd1, S_WAIT = 2'd2;

    reg  [2:0]  r_wr_s, r_rd_s;                 // Toggle synchronizers; [2] = accepted
    reg  [2:0]  r_crst_s;                       // Core reset synchronizer (+ previous)
    reg         r_auto;                         // Write the settings (boot / link reset)
    reg  [1:0]  r_state;
    reg         r_is_read;                      // Request in progress is a read
    reg         r_write_all, r_read;            // One-cycle strobes
    reg  [1:0]  r_wait;                         // Cycles before busy is sampled
    reg  [3:0]  r_done;                         // Requests completed
    reg         r_error;
    reg  [2:0]  r_vod_s1, r_vod_s2;
    reg  [4:0]  r_pre_s1, r_pre_s2;
    wire        w_busy, w_error, w_data_valid;
    wire [11:0] w_vod_out;
    wire [19:0] w_pre_out;
    wire        w_wr_req = r_wr_s[2] ^ r_wr_s[1];
    wire        w_rd_req = r_rd_s[2] ^ r_rd_s[1];

    assign o_busy   = w_busy;
    assign o_status = {w_pre_out, w_vod_out, r_done, 2'b00, r_error,
                       w_busy | (r_state != S_IDLE)};

    //-----------------------------------------------------------------------------------
    // Request sequencing: one strobe while the block is idle, then wait for busy
    // to fall (write) or data_valid (read)
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (i_rst) begin
            r_wr_s      <= 3'd0;
            r_rd_s      <= 3'd0;
            r_crst_s    <= 3'd0;
            r_auto      <= 1'b1;
            r_state     <= S_IDLE;
            r_is_read   <= 1'b0;
            r_write_all <= 1'b0;
            r_read      <= 1'b0;
            r_wait      <= 2'd0;
            r_done      <= 4'd0;
            r_error     <= 1'b0;
            r_vod_s1 <= 3'd0; r_vod_s2 <= 3'd0;
            r_pre_s1 <= 5'd0; r_pre_s2 <= 5'd0;
        end
        else begin
            r_wr_s[1:0] <= {r_wr_s[0], i_wr_tgl};
            r_rd_s[1:0] <= {r_rd_s[0], i_rd_tgl};
            r_crst_s    <= {r_crst_s[1:0], i_core_rst_n};
            if (r_crst_s[1] && !r_crst_s[2]) r_auto <= 1'b1;   // core out of reset
            r_vod_s1 <= i_vod;    r_vod_s2 <= r_vod_s1;
            r_pre_s1 <= i_preemp; r_pre_s2 <= r_pre_s1;
            r_write_all <= 1'b0;
            r_read      <= 1'b0;
            if (w_error) r_error <= 1'b1;
            case (r_state)
                // A request stays pending (bit 2 differs from bit 1) until it is
                // taken here; writes first, and none while offset cancellation runs.
                S_IDLE:
                    if (!w_busy && (w_wr_req || r_auto)) begin
                        r_wr_s[2] <= r_wr_s[1];
                        r_auto    <= 1'b0;
                        r_is_read <= 1'b0;
                        r_state   <= S_START;
                    end
                    else if (!w_busy && w_rd_req) begin
                        r_rd_s[2] <= r_rd_s[1];
                        r_is_read <= 1'b1;
                        r_state   <= S_START;
                    end
                S_START: begin
                    r_write_all <= !r_is_read;
                    r_read      <=  r_is_read;
                    r_wait      <= 2'd3;
                    r_state     <= S_WAIT;
                end
                S_WAIT:
                    if (r_wait != 2'd0)
                        r_wait <= r_wait - 2'd1;
                    else if (!w_busy) begin
                        r_done  <= r_done + 4'd1;
                        r_state <= S_IDLE;
                    end
                default: r_state <= S_IDLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // ALTGX_RECONFIG (clearbox, ip/pcie_avmm/gx75_gxb_reconfig.cbx)
    //-----------------------------------------------------------------------------------
    gx75_gxb_reconfig u_reconfig
    (   .offset_cancellation_reset ( i_rst                  ),
        .reconfig_clk              ( i_clk                  ),
        .reconfig_fromgxb          ( i_reconfig_fromgxb     ),
        .reconfig_togxb            ( o_reconfig_togxb       ),
        .reconfig_mode_sel         ( 3'b000                 ),   // PMA analog controls
        .busy                      ( w_busy                 ),
        .error                     ( w_error                ),
        .data_valid                ( w_data_valid           ),
        .write_all                 ( r_write_all            ),
        .read                      ( r_read                 ),
        .tx_vodctrl                ( {4{r_vod_s2}}          ),
        .tx_preemp                 ( {4{r_pre_s2}}          ),
        .tx_vodctrl_out            ( w_vod_out              ),
        .tx_preemp_out             ( w_pre_out              ));

endmodule : gx75_gxb_analog
`default_nettype wire
