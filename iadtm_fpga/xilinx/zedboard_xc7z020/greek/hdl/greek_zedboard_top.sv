//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_zedboard_top.sv
//  Module:      greek_zedboard_top
//  Description:
//      Greek (iadtm_ip/units/consoles/greek) on the ZedBoard's PL, without the processing
//      system: the demo from the boot ROM, its picture on the 12-bit VGA port (the top 4 bits of
//      each colour). The board's 100 MHz is Greek's clock as it is.
//
//      BTNC: reset. LD0 blinks every 30 pictures; LD1 a dot came too late; LD2 a bus cycle went
//      where nothing is; LD3 the SH-2 is running; LD7 out of reset. LD1 and LD2 stay on until
//      reset.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
`include "greek_zedboard_hex.svh"                // GREEK_ZED_HEX (make)
module greek_zedboard_top
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire           i_btn_c,              // BTNC: reset
    output logic [7:0]    o_led,                // LD7-LD0
    output logic [3:0]    o_vga_r,
    output logic [3:0]    o_vga_g,
    output logic [3:0]    o_vga_b,
    output logic          o_vga_hs,
    output logic          o_vga_vs
);
    logic [15:0]          r_rst_sr = 16'd0;     // Reset at the start and with BTNC
    logic [1:0]           r_btn    = 2'b11;
    wire                  w_rst_n  = r_rst_sr[15];
    wire                  w_hs_n, w_vs_n, w_underflow, w_fault, w_retire;
    wire  [23:0]          w_rgb;
    logic                 r_vs_n, r_blink;
    logic [4:0]           r_pictures;
    logic [19:0]          r_quiet;              // Clocks since the SH-2's last instruction

    always_ff @(posedge i_clk_100) begin : RESET
        r_btn    <= {r_btn[0], i_btn_c};
        r_rst_sr <= r_btn[1] ? 16'd0 : {r_rst_sr[14:0], 1'b1};
    end : RESET

    greek #( .HEX_FILE ( `GREEK_ZED_HEX ) ) u_greek (
        .i_clk       ( i_clk_100   ), .i_rst_n  ( w_rst_n  ),
        .o_pix_ce    (             ), .o_hs_n   ( w_hs_n   ), .o_vs_n ( w_vs_n ),
        .o_de        (             ), .o_rgb    ( w_rgb    ),
        .o_underflow ( w_underflow ), .o_fault  ( w_fault  ),
        .o_pc        (             ), .o_retire ( w_retire ));

    always_ff @(posedge i_clk_100) begin : PINS
        o_vga_r  <= w_rgb[23:20];
        o_vga_g  <= w_rgb[15:12];
        o_vga_b  <= w_rgb[7:4];
        o_vga_hs <= w_hs_n;
        o_vga_vs <= w_vs_n;
        o_led    <= {w_rst_n, 3'b000, w_rst_n && !(&r_quiet), w_fault, w_underflow, r_blink};
    end : PINS

    always_ff @(posedge i_clk_100) begin : LIGHTS
        r_vs_n <= w_vs_n;
        if (!w_rst_n) begin
            r_pictures <= 5'd0;
            r_blink    <= 1'b0;
            r_quiet    <= '1;
        end
        else begin
            if (r_vs_n && !w_vs_n) begin
                r_pictures <= (r_pictures == 5'd29) ? 5'd0 : r_pictures + 5'd1;
                if (r_pictures == 5'd29) r_blink <= !r_blink;
            end
            if (w_retire)        r_quiet <= '0;
            else if (!(&r_quiet)) r_quiet <= r_quiet + 1'b1;
        end
    end : LIGHTS
endmodule : greek_zedboard_top
`default_nettype wire
