//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_erase.sv
//  Module:      ss_vdp1_erase
//  Description:
//      VDP1's erase/write (Saturn Gate 6 step 2, doc/SS_GATE6.md; VDP1 manual 4.4): fills an
//      area of one framebuffer with EWDR.
//
//      X1 and X3 count 8 dots of 16 bits or 16 dots of 8 bits, both 16 bytes; the area is
//      X1 to X3 - 1 and the lines Y1 to Y3, cut at the framebuffer's edges. With X1 >= X3 or
//      Y1 > Y3 the manual has one dot written, or 8 in the rotation and HDTV modes; 1 dot of 8
//      bits is written as the 16-bit word that holds it, EWDR being two dots there.
//
//      The console does this while it displays; here it is done at once, as fast as the memory
//      takes it, in bursts of up to 16 beats of 8 bytes. i_start with the settings on the other
//      inputs, which are kept; o_busy until the last write has been taken.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_vdp1_erase
(   input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Start (one clock)
    input  wire           i_buf,                // Framebuffer
    input  wire  [2:0]    i_tvm,                // TVMR's TVM
    input  wire  [15:0]   i_ewdr,
    input  wire  [15:0]   i_ewlr,
    input  wire  [15:0]   i_ewrr,
    output logic          o_busy,
    output logic          o_buf,                // The framebuffer being erased
    // Memory port client (ss_vdp1_mem): writes only
    output logic          o_req,
    output logic [19:3]   o_adr,
    output logic [3:0]    o_len,
    output logic [63:0]   o_wdat,
    output logic [7:0]    o_wstrb,
    input  wire           i_gnt
);
    // X in beats of 8 bytes, two to a unit of the registers
    wire         w_rot8 = (i_tvm == 3'd3);      // 512 bytes a line, 512 lines
    wire  [7:0]  w_x1   = {1'b0, i_ewlr[14:9], 1'b0};
    wire  [7:0]  w_x3   = {i_ewrr[15:9], 1'b0};
    wire  [7:0]  w_wide = w_rot8 ? 8'd64 : 8'd128;
    wire  [8:0]  w_bot  = w_rot8 ? 9'd511 : 9'd255;
    wire         w_one  = (w_x1 >= w_x3) || (i_ewlr[8:0] > i_ewrr[8:0]);
    wire         w_two  = |i_tvm[2:1] && !i_tvm[0];     // 8 dots of 16 bits
    wire  [7:0]  w_xend = w_one ? w_x1 + {7'd0, w_two} :
                          ((w_x3 > w_wide) ? w_wide : w_x3) - 8'd1;
    wire  [8:0]  w_yend = w_one ? i_ewlr[8:0] :
                          (i_ewrr[8:0] > w_bot) ? w_bot : i_ewrr[8:0];

    logic        r_rot8;
    logic [7:0]  r_x1, r_xend, r_x;
    logic [8:0]  r_y, r_yend;
    logic [15:0] r_dat;

    wire  [7:0]  w_left = r_xend - r_x;         // beats after this one in the line
    wire  [3:0]  w_room = ~r_x[3:0];            // and in its 128-byte block
    assign o_len   = (w_left > {4'd0, w_room}) ? w_room : w_left[3:0];
    assign o_req   = o_busy;
    assign o_adr   = r_rot8 ? {1'b1, o_buf, r_y[8:0], r_x[5:0]}
                            : {1'b1, o_buf, r_y[7:0], r_x[6:0]};
    assign o_wdat  = {4{r_dat}};
    wire  [7:0] w_next = r_x + {4'd0, o_len} + 8'd1;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_busy <= 1'b0; o_buf <= 1'b0; o_wstrb <= '0; r_rot8 <= 1'b0;
            r_x1 <= '0; r_xend <= '0; r_x <= '0; r_y <= '0; r_yend <= '0; r_dat <= '0;
        end else if (i_start) begin
            // an area past the edges has nothing to write
            o_busy  <= (w_x1 < w_wide) && (i_ewlr[8:0] <= w_bot);
            o_buf   <= i_buf;
            o_wstrb <= (w_one && i_tvm[2:1] == 2'b00) ? 8'hC0 : 8'hFF;
            r_rot8  <= w_rot8;
            r_x1    <= w_x1;
            r_x     <= w_x1;
            r_xend  <= w_xend;
            r_y     <= i_ewlr[8:0];
            r_yend  <= w_yend;
            r_dat   <= i_ewdr;
        end else if (o_busy && i_gnt) begin
            if (r_x + {4'd0, o_len} != r_xend) r_x <= w_next;
            else begin
                r_x <= r_x1;
                r_y <= r_y + 9'd1;
                if (r_y == r_yend) o_busy <= 1'b0;
            end
        end
    end

    wire unused = &{1'b0, i_ewlr[15]};
endmodule
`default_nettype wire
