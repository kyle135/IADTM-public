//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_joypad.sv
//  Module:      snes_joypad
//  Description:
//      5A22 joypad ports and auto-read.
//        $4016 write [0] latch; read [0] port 1 D0 (pulses CLK1)
//        $4017 read [1:0] port 2 D0/D1 (pulses CLK2), [4:2] read as 1
//        $4218-$421F JOY1L/H, JOY2L/H, JOY3L/H, JOY4L/H (auto-read results)
//      On i_start the block pulses the latch for one step, then samples all four data
//      lines and clocks both ports 16 times, one step per STEP_DOTS dots (17 steps, about
//      three lines), holding o_busy ($4212 bit 0) throughout. JOY1/JOY2 come from port 1/2
//      D0 and JOY3/JOY4 from port 1/2 D1; the first bit shifted in ends in bit 15. Results
//      are published at the end of the read. Manual $4016/$4017 access is ignored while busy.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_joypad #(
    parameter int STEP_DOTS = 60
)
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] System clock
    input  wire          i_rst_n,               // Active-low synchronous reset
    input  wire          i_dot_tick,            // One dot elapsed
    input  wire          i_start,               // Begin an auto-read
    input  wire          i_we,                  // Register write strobe
    input  wire          i_re,                  // Register read strobe
    input  wire  [15:0]  i_adr,                 // Register address
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [7:0]   i_dat,                 // Write data (only bit 0 is used)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [1:0]   i_port1,               // Port 1 {D1, D0}
    input  wire  [1:0]   i_port2,               // Port 2 {D1, D0}
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_dat,                 // Read data
    output logic         o_hit,                 // i_adr is a joypad register
    output logic         o_busy,                // Auto-read in progress
    output logic         o_latch,               // Controller latch
    output logic         o_clk1,                // Port 1 clock pulse
    output logic         o_clk2                 // Port 2 clock pulse
);

    logic        r_manual_latch;
    logic        r_active;
    logic [4:0]  r_step;
    logic [$clog2(STEP_DOTS)-1:0] r_dots;
    logic [15:0] r_sh [4];
    logic [15:0] r_joy [4];
    logic        w_step_end;
    logic        w_sample;

    assign w_step_end = r_active && i_dot_tick && (r_dots == $bits(r_dots)'(STEP_DOTS - 1));
    assign w_sample   = w_step_end && (r_step != 5'd0);
    assign o_busy     = r_active;
    assign o_latch    = r_manual_latch || (r_active && r_step == 5'd0);
    assign o_clk1     = w_sample || (!r_active && i_re && i_adr == 16'h4016);
    assign o_clk2     = w_sample || (!r_active && i_re && i_adr == 16'h4017);

    always_comb begin : READ_MUX
        o_hit = 1'b1;
        case (i_adr)
            16'h4016: o_dat = {7'b0000000, i_port1[0]};
            16'h4017: o_dat = {3'b000, 3'b111, i_port2[1:0]};
            16'h4218: o_dat = r_joy[0][7:0];
            16'h4219: o_dat = r_joy[0][15:8];
            16'h421A: o_dat = r_joy[1][7:0];
            16'h421B: o_dat = r_joy[1][15:8];
            16'h421C: o_dat = r_joy[2][7:0];
            16'h421D: o_dat = r_joy[2][15:8];
            16'h421E: o_dat = r_joy[3][7:0];
            16'h421F: o_dat = r_joy[3][15:8];
            default: begin o_dat = 8'h00; o_hit = 1'b0; end
        endcase
    end : READ_MUX

    always_ff @(posedge i_clk) begin : AUTO_READ
        if (!i_rst_n) begin
            r_manual_latch <= 1'b0;
            r_active       <= 1'b0;
            r_step         <= 5'd0;
            r_dots         <= '0;
            for (int i = 0; i < 4; i++) begin
                r_sh[i]  <= 16'h0000;
                r_joy[i] <= 16'h0000;
            end
        end
        else begin
            if (i_we && i_adr == 16'h4016) r_manual_latch <= i_dat[0];
            if (i_start && !r_active) begin
                r_active <= 1'b1;
                r_step   <= 5'd0;
                r_dots   <= '0;
            end
            else if (r_active && i_dot_tick) begin
                if (w_step_end) begin
                    r_dots <= '0;
                    r_step <= r_step + 5'd1;
                    if (r_step == 5'd16) begin
                        r_active <= 1'b0;
                        r_joy[0] <= {r_sh[0][14:0], i_port1[0]};
                        r_joy[1] <= {r_sh[1][14:0], i_port2[0]};
                        r_joy[2] <= {r_sh[2][14:0], i_port1[1]};
                        r_joy[3] <= {r_sh[3][14:0], i_port2[1]};
                    end
                    else if (r_step != 5'd0) begin
                        r_sh[0] <= {r_sh[0][14:0], i_port1[0]};
                        r_sh[1] <= {r_sh[1][14:0], i_port2[0]};
                        r_sh[2] <= {r_sh[2][14:0], i_port1[1]};
                        r_sh[3] <= {r_sh[3][14:0], i_port2[1]};
                    end
                end
                else begin
                    r_dots <= r_dots + 1'b1;
                end
            end
        end
    end : AUTO_READ

endmodule
`default_nettype wire
