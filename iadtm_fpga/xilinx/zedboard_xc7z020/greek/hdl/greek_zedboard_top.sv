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
//      there for its DDR only: Greek's 64 MB are at 0x1000_0000. Greek stays in reset until
//      ps7_post_config has opened the way there (make program). The board's 100 MHz is Greek's
//      clock as it is.
//
//      Sound goes through the ADAU1761 codec to the headphone and line-out jacks, 48.8 kHz. The codec's
//      clock is 25 MHz, a quarter of Greek's, so its frame of 512 clocks is just one pair of samples.
//
//      BTNC: reset. LD0 blinks every 30 pictures; LD1 a dot came too late; LD2 a bus cycle went
//      where nothing is, or the DDR answered with an error; LD3 the SH-2 is running; LD4 the codec is set up; LD5 it never answered; LD7 out of reset. LD1 and LD2 stay on until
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
    output logic          o_vga_vs,
    output wire           o_ac_mclk,            // The codec's clock, 25 MHz
    output wire           o_ac_bclk,
    output wire           o_ac_lrclk,
    output wire           o_ac_sdata,           // To its DACs
    output wire           o_ac_adr0,            // I2C address bits: 1, 1 = 0x3B
    output wire           o_ac_adr1,
    inout  wire           io_ac_scl,
    inout  wire           io_ac_sda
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
    wire                  w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire  [3:0]           w_arlen;
    wire  [63:0]          w_rdata, w_wdata;
    wire  [1:0]           w_arid;
    wire  [5:0]           w_rid;
    wire  [1:0]           w_rresp, w_bresp;
    wire                  w_awvalid, w_awready, w_wvalid, w_wready, w_bvalid, w_bready;
    wire  [7:0]           w_wstrb;
    logic                 r_vs_n, r_blink;
    wire  signed [15:0]   w_left, w_right;
    wire                  w_sound, w_clk_ac, w_scl_oen, w_sda_oen, w_ac_ready, w_ac_error;
    logic [1:0]           r_div = 2'd0;
    logic                 r_new;                // Changes with each pair of samples
    (* ASYNC_REG = "TRUE" *)
    logic [2:0]           r_new_ac;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_rst_ac;
    logic signed [15:0]   r_left, r_right;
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
        .o_left      ( w_left      ), .o_right  ( w_right  ), .o_sound ( w_sound ),
        .o_araddr    ( w_araddr    ), .o_arid   ( w_arid    ), .o_arlen ( w_arlen ), .o_arvalid ( w_arvalid ),
        .i_arready   ( w_arready   ), .i_rdata  ( w_rdata   ), .i_rid   ( w_rid[1:0] ), .i_rresp  ( w_rresp   ),
        .i_rlast     ( w_rlast     ), .i_rvalid ( w_rvalid  ), .o_rready ( w_rready ),
        .o_awaddr    ( w_awaddr    ), .o_awvalid ( w_awvalid ), .i_awready ( w_awready ),
        .o_wdata     ( w_wdata     ), .o_wstrb  ( w_wstrb   ), .o_wvalid ( w_wvalid ), .i_wready ( w_wready ),
        .i_bresp     ( w_bresp     ), .i_bvalid ( w_bvalid  ), .o_bready ( w_bready ),
        .o_underflow ( w_underflow ), .o_fault  ( w_fault  ),
        .o_pc        (             ), .o_retire ( w_retire ));

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk    ( i_clk_100 ),
        .i_araddr  ( w_araddr  ), .i_arid   ( {4'd0, w_arid} ), .i_arlen  ( w_arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( w_arvalid ), .o_arready ( w_arready ),
        .o_rdata   ( w_rdata   ), .o_rid    ( w_rid     ), .o_rresp ( w_rresp ), .o_rlast ( w_rlast ),
        .o_rvalid  ( w_rvalid  ), .i_rready ( w_rready  ),
        .i_awaddr  ( w_awaddr  ), .i_awid   ( 6'd0      ), .i_awlen ( 4'd0    ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( w_awvalid ), .o_awready ( w_awready ),
        .i_wdata   ( w_wdata   ), .i_wid    ( 6'd0      ), .i_wstrb ( w_wstrb ), .i_wlast ( 1'b1   ),
        .i_wvalid  ( w_wvalid  ), .o_wready ( w_wready  ),
        .o_bid     (           ), .o_bresp  ( w_bresp   ), .o_bvalid ( w_bvalid ), .i_bready ( w_bready ),
        .o_fclk_resetn ( w_ps  ), .i_gpio   ( 64'd0     ), .o_gpio  (          ));

    //-----------------------------------------------------------------------------------
    // Sound. A pair stays for 2048 clocks, so it is still when r_new has come over
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk_100) begin : CODEC_CLOCK
        r_div <= r_div + 2'd1;
        if (!w_rst_n)     r_new <= 1'b0;
        else if (w_sound) r_new <= !r_new;
    end : CODEC_CLOCK

    always_ff @(posedge w_clk_ac) begin : CODEC_SIDE
        r_rst_ac <= {r_rst_ac[0], w_rst_n};
        r_new_ac <= {r_new_ac[1:0], r_new};
        if (r_new_ac[2] != r_new_ac[1]) begin
            r_left  <= w_left;
            r_right <= w_right;
        end
    end : CODEC_SIDE

    adau1761_out #( .AVERAGE ( 1'b0 ) ) u_codec (
        .i_clk     ( w_clk_ac  ), .i_rst_n   ( r_rst_ac[1] ),
        .i_left    ( r_left    ), .i_right   ( r_right     ),
        .o_bclk    ( o_ac_bclk ), .o_lrclk   ( o_ac_lrclk  ), .o_sdata ( o_ac_sdata ),
        .o_scl_oen ( w_scl_oen ), .i_scl     ( io_ac_scl   ), .o_sda_oen ( w_sda_oen ), .i_sda ( io_ac_sda ),
        .o_ready   ( w_ac_ready ), .o_error  ( w_ac_error  ));
    assign io_ac_scl = w_scl_oen ? 1'bz : 1'b0;     // Open drain (board and pin pull-ups)
    assign io_ac_sda = w_sda_oen ? 1'bz : 1'b0;
    assign o_ac_adr0 = 1'b1;
    assign o_ac_adr1 = 1'b1;
`ifdef XILINX_VIVADO
    BUFG u_bufg_ac ( .I ( r_div[1] ), .O ( w_clk_ac ) );
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) u_mclk (
        .C ( w_clk_ac ), .CE ( 1'b1 ), .D1 ( 1'b1 ), .D2 ( 1'b0 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .Q ( o_ac_mclk ));
`else
    assign w_clk_ac  = r_div[1];
    assign o_ac_mclk = w_clk_ac;
`endif

    always_ff @(posedge i_clk_100) begin : PINS
        o_vga_r  <= w_rgb[23:20];
        o_vga_g  <= w_rgb[15:12];
        o_vga_b  <= w_rgb[7:4];
        o_vga_hs <= w_hs_n;
        o_vga_vs <= w_vs_n;
        o_led    <= {w_rst_n, 1'b0, w_ac_error, w_ac_ready, w_rst_n && !(&r_quiet), w_fault, w_underflow, r_blink};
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
