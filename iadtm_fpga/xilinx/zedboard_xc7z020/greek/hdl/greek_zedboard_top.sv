//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_zedboard_top.sv
//  Module:      greek_zedboard_top
//  Description:
//      Greek (iadtm_ip/units/consoles/greek) on the ZedBoard: the program from the boot ROM, its
//      picture on the 12-bit VGA port (the top 4 bits of each colour). The processing system is
//      there for its DDR only: Greek's 32 MB are at 0x1000_0000. Greek stays in reset until
//      ps7_post_config has opened the way there (make program). The board's 100 MHz is Greek's
//      clock as it is.
//
//      BTNC: reset. LD0 blinks every 30 pictures; LD1 a dot came too late; LD2 a bus cycle went
//      where nothing is, or the DDR answered with an error; LD3 the SH-2 is running; LD7 out of reset. LD1 and LD2 stay on until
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
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_ps     = 2'b00;     // The processing system is set up
    wire                  w_ps;
    wire                  w_rst_n  = r_rst_sr[15];
    wire                  w_hs_n, w_vs_n, w_underflow, w_fault, w_retire;
    wire  [23:0]          w_rgb;
    wire  [31:0]          w_araddr, w_awaddr;
    wire                  w_arid, w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire  [3:0]           w_arlen;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [5:0]           w_rid;
    wire  [1:0]           w_rresp, w_bresp;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [7:0]           w_wstrb;
    logic                 r_vs_n, r_blink;
    logic [4:0]           r_pictures;
    logic [19:0]          r_quiet;              // Clocks since the SH-2's last instruction

    always_ff @(posedge i_clk_100) begin : RESET
        r_btn    <= {r_btn[0], i_btn_c};
        r_ps     <= {r_ps[0], w_ps};
        r_rst_sr <= (r_btn[1] || !r_ps[1]) ? 16'd0 : {r_rst_sr[14:0], 1'b1};
    end : RESET

    greek #( .HEX_FILE ( `GREEK_ZED_HEX ) ) u_greek (
        .i_clk       ( i_clk_100   ), .i_rst_n  ( w_rst_n  ),
        .o_pix_ce    (             ), .o_hs_n   ( w_hs_n   ), .o_vs_n ( w_vs_n ),
        .o_de        (             ), .o_rgb    ( w_rgb    ),
        .o_araddr    ( w_araddr    ), .o_arid   ( w_arid    ), .o_arlen ( w_arlen ), .o_arvalid ( w_arvalid ),
        .i_arready   ( w_arready   ), .i_rdata  ( w_rdata   ), .i_rid   ( w_rid[0] ), .i_rresp  ( w_rresp   ),
        .i_rlast     ( w_rlast     ), .i_rvalid ( w_rvalid  ), .o_rready ( w_rready ),
        .o_awaddr    ( w_awaddr    ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata     ( w_wdata     ), .o_wstrb  ( w_wstrb   ), .o_wvalid ( w_wvalid ), .i_wready ( w_wready ),
        .i_bresp     ( w_bresp     ), .i_bvalid ( w_bvalid  ), .o_bready ( w_bready ),
        .o_underflow ( w_underflow ), .o_fault  ( w_fault  ),
        .o_pc        (             ), .o_retire ( w_retire ));

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( i_clk_100 ),
        .i_araddr  ( w_araddr  ), .i_arid   ( {5'd0, w_arid} ), .i_arlen  ( w_arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid    ( w_rid     ), .o_rresp ( w_rresp ), .o_rlast ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid   ( 6'd0      ), .i_awlen ( 4'd0    ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid    ( 6'd0      ), .i_wstrb ( w_wstrb ), .i_wlast ( 1'b1   ),
        .i_wvalid  ( w_wvalid  ), .o_wready ( w_wready  ),
        .o_bid     (           ), .o_bresp  ( w_bresp   ), .o_bvalid ( w_bvalid ), .i_bready ( w_bready ),
        .o_fclk_resetn ( w_ps  ), .i_gpio   ( 64'd0     ), .o_gpio  (          ));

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
