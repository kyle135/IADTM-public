//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ddr2_csr.sv
//  Module:      gx75_ddr2_csr
//  Description:
//      CPU access to DDR2 read calibration (AHB-Lite slave, word accesses, no
//      wait states), so the boot firmware can sweep the capture phase itself.
//      Runs on the CPU clock. The outputs are quasi-static values (o_phase,
//      o_cfg, o_own) and a toggle (o_run_tgl) for the controller and PLL
//      domains; the inputs from those domains are synchronized here, except the
//      capture history, which is static once a run has finished.
//
//      Offset (CPU physical 0x1001_0000 +)
//      0x00  [0] own: 1 = o_phase / o_cfg replace the host's values (BAR0
//            0x2018 / 0x2010) unless the host takes them back (BAR0 0x2028 [0])
//      0x04  capture-phase target [5:0]
//      0x08  configuration [31:0]: read slot per lane (4 bits each, lane 0 = [3:0])
//      0x0C  configuration [63:32]: [13:0] row, [16:14] bank, [17] rank of the
//            calibration burst
//      0x10  write [0]: start a calibration run; read: runs + operations
//            finished (8 bits, wraps), as BAR0 0x2020
//      0x14  read: [0] initialization done, [1] PLL locked, [2] phase stepping,
//            [13:8] capture phase reached
//      0x80 - 0xFC  capture history, word k = i_hist[32k +: 32] (slot s = words
//            2s, 2s+1; lane L = byte L of the slot)
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ddr2_csr
(   //------------------------------------------//---------------------------------------
    // CPU side (AHB-Lite)                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk,                    // CPU clock
    input  wire         rst_n,                  // Active-low reset
    input  wire         HSEL,
    input  wire         HWRITE,
    input  wire [1:0]   HTRANS,
    input  wire [31:0]  HADDR,
    input  wire [31:0]  HWDATA,
    input  wire         HREADY,
    output reg  [31:0]  HRDATA,
    output wire         HREADYOUT,              // Never stalls
    //------------------------------------------//---------------------------------------
    // DDR2 (other clock domains)               // Descriptions
    //------------------------------------------//---------------------------------------
    output reg          o_own,                  // CPU values in use
    output reg  [5:0]   o_phase,                // Capture-phase target
    output reg  [63:0]  o_cfg,                  // Configuration
    output reg          o_run_tgl,              // Toggle: calibration run
    input  wire [1023:0] i_hist,                // Capture history (static after a run)
    input  wire [7:0]   i_events,               // Events finished, Gray code (clk0)
    input  wire [2:0]   i_state,                // [0] init done, [1] PLL locked, [2] stepping
    input  wire [5:0]   i_phase_now             // Phase reached (scanclk domain)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg         r_wr;                           // Data phase of a write
    reg  [7:0]  r_addr;                         // Its byte offset
    reg  [7:0]  r_ev_s1, r_ev_s2;
    reg  [2:0]  r_st_s1, r_st_s2;
    reg  [5:0]  r_ph_s1, r_ph_s2;
    reg  [7:0]  w_ev_bin;
    wire        w_accept = HREADY & HSEL & HTRANS[1];

    always @(*) begin
        w_ev_bin[7] = r_ev_s2[7];
        for (int i = 6; i >= 0; i--)
            w_ev_bin[i] = w_ev_bin[i+1] ^ r_ev_s2[i];
    end

    assign HREADYOUT = 1'b1;

    //-----------------------------------------------------------------------------------
    // Registers: address phase captured, write data taken in the data phase
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_wr      <= 1'b0;
            r_addr    <= 8'd0;
            o_own     <= 1'b0;
            o_phase   <= 6'd46;
            o_cfg     <= 64'h0000_0000_6666_6666;
            o_run_tgl <= 1'b0;
            r_ev_s1 <= 8'd0; r_ev_s2 <= 8'd0;
            r_st_s1 <= 3'd0; r_st_s2 <= 3'd0;
            r_ph_s1 <= 6'd0; r_ph_s2 <= 6'd0;
        end
        else begin
            r_ev_s1 <= i_events;    r_ev_s2 <= r_ev_s1;
            r_st_s1 <= i_state;     r_st_s2 <= r_st_s1;
            r_ph_s1 <= i_phase_now; r_ph_s2 <= r_ph_s1;
            if (HREADY) begin
                r_wr   <= w_accept & HWRITE;
                r_addr <= {HADDR[7:2], 2'b00};
            end
            if (r_wr)
                case (r_addr)
                    8'h00: o_own         <= HWDATA[0];
                    8'h04: o_phase       <= HWDATA[5:0];
                    8'h08: o_cfg[31:0]   <= HWDATA;
                    8'h0C: o_cfg[63:32]  <= HWDATA;
                    8'h10: if (HWDATA[0]) o_run_tgl <= ~o_run_tgl;
                    default: ;
                endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Read data (data phase, from the captured address)
    //-----------------------------------------------------------------------------------
    always @(*) begin
        case (r_addr)
            8'h00:   HRDATA = {31'd0, o_own};
            8'h04:   HRDATA = {26'd0, o_phase};
            8'h08:   HRDATA = o_cfg[31:0];
            8'h0C:   HRDATA = o_cfg[63:32];
            8'h10:   HRDATA = {24'd0, w_ev_bin};
            8'h14:   HRDATA = {18'd0, r_ph_s2, 5'd0, r_st_s2};
            default: HRDATA = r_addr[7] ? i_hist[32*r_addr[6:2] +: 32] : 32'd0;
        endcase
    end

endmodule : gx75_ddr2_csr
`default_nettype wire
