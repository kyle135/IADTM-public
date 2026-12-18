//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_duo_board.sv
//  Module:      tg16_duo_board
//  Description:
//      The TurboDuo on the ZedBoard, without its clocks, its PS7 and its codec (so a bench
//      can run it against modelled DDR and SD card): tg16 with CD_ENA and
//      EXTERNAL_CART_ENA, the external cartridge bus (the Super System Card's ROM, Super
//      RAM and CD RAM, and with AC_ENA the Arcade Card's 2 MB) in the PS DDR through
//      tg16_ddr_cart, and the disc from an SD card through tg16_sd_disc. Backup RAM,
//      ADPCM RAM, VRAM and work RAM stay in block RAM. With CD_ENA = 0 and SGX_ENA
//      (make bit SGX=1) it is a SuperGrafx: the HuCard, up to 1 MB, in the DDR, no CD
//      unit (the SD card is not used).
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_duo_board
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CACHE_ADR = 16,      // Cartridge cache: 64 KB of block RAM
    parameter logic [31:0] BASE      = 32'h1000_0000, // The HuCard image in the DDR
    parameter int          SD_HALF_SLOW = 43,   // SD clock: 250 kHz while setting up ...
    parameter int          SD_HALF_FAST = 2,    // ... then 5.37 MHz
    parameter int          SD_HALF_ALT  = 4,    // ... or 2.68 MHz with i_sd_slow
    parameter bit          AC_ENA    = 1'b1,    // The Arcade Card (FEAT-050), its RAM at BASE + 2 MB
    parameter bit          CD_ENA    = 1'b1,    // The CD-ROM unit and System Card (0: a HuCard
                                                // from the DDR, no Super RAM; the SD card unused)
    parameter bit          SGX_ENA   = 1'b0     // The SuperGrafx (FEAT-050; with CD_ENA = 0)
)
(   //------------------------------------------//---------------------------------------
    // Clock, reset, pad                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] 21.477 MHz master clock
    input  wire           i_rst_n,              // Active low, synchronous
    input  wire  [7:0]    i_pad,                // Pressed = 1: Run Sel II I Left Down Right Up
    input  wire           i_sgx,                // SGX_ENA: SuperGrafx mode (0: PC Engine mode)
    input  wire  [3:0]    i_pad6,               // VI V IV III
    input  wire           i_pad6_ena,           // A six-button pad
    //------------------------------------------//---------------------------------------
    // Picture and sound                        // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_vga_hs,
    output wire           o_vga_vs,
    output wire           o_vga_de,
    output wire  [7:0]    o_vga_r,
    output wire  [7:0]    o_vga_g,
    output wire  [7:0]    o_vga_b,
    output wire signed [15:0] o_audio_left,     // (PSG + CD audio + 8 ADPCM) / 2
    output wire signed [15:0] o_audio_right,
    output wire           o_frame,              // Toggles each vertical blank
    output wire  [7:0]    o_gpio,               // CPU output port (bit 0: the pad's SEL)
    //------------------------------------------//---------------------------------------
    // SD card (SPI)                            // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_cs,
    output wire           o_sd_sclk,
    output wire           o_sd_mosi,
    input  wire           i_sd_miso,
    input  wire           i_sd_slow,            // SD clock after setup: SD_HALF_ALT, not SD_HALF_FAST
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_disc,               // The SD card is set up (a disc in the drive)
    output wire           o_sd_busy,            // A sector or the header is being read
    output wire           o_sd_err,             // The card failed (sticky)
    output wire  [2:0]    o_sd_err_code,        // 1 CMD0 .. 6 data token
    output wire           o_ddr_err,            // The DDR failed or never answered (sticky)
    output wire  [1:0]    o_cd_play_state,      // CD audio: 0 playing, 2 paused, 3 stopped
    output wire           o_sd_v2,              // The card answered CMD8 (v2)
    output wire           o_sd_hc,              // ... and is high capacity (block addresses)
    output logic          o_hdr_asked,          // The drive asked for the header (since reset)
    output logic          o_hdr_done,           // ... and got all 512 bytes
    output logic          o_hdr_ok,             // ... and they began "IADTMPCE"
    output logic [15:0]   o_sectors,            // Sectors the drive asked for (saturating)
    output logic [19:0]   o_lba,                // The last one
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64-bit (to S_AXI_HP0)       // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [31:0]   o_araddr,
    output wire           o_arvalid,
    input  wire           i_arready,
    output wire  [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output wire           o_rready,
    output wire  [31:0]   o_awaddr,
    output wire           o_awvalid,
    input  wire           i_awready,
    output wire  [63:0]   o_wdata,
    output wire  [7:0]    o_wstrb,
    output wire           o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output wire           o_bready
);

    //-----------------------------------------------------------------------------------
    // The console
    //-----------------------------------------------------------------------------------
    wire                  w_img_req, w_img_hdr, w_img_valid;
    wire  [19:0]          w_img_lba;
    wire  [7:0]           w_img_data;
    wire                  w_cart_cs, w_cart_wr, w_cart_ready, w_cart_ena, w_cart_ac;
    wire  [20:0]          w_cart_adr;
    wire  [7:0]           w_cart_wdat, w_cart_rdat;

    tg16 #(
        .CARTRIDGE_ENA      ( 1'b1              ),
        .CD_ENA             ( CD_ENA            ),
        .EXTERNAL_CART_ENA  ( 1'b1              ),
        .AC_ENA             ( AC_ENA && CD_ENA  ),
        .SGX_ENA            ( SGX_ENA           ),
        .CART_BYTES         ( 8192              )   // (no block RAM HuCard: unused)
    ) u_tg16 (
        .i_clk              ( i_clk             ),
        .i_rst_n            ( i_rst_n           ),
        .i_pad              ( i_pad             ),
        .i_pad6             ( i_pad6            ),
        .i_pad6_ena         ( i_pad6_ena        ),
        .i_sgx              ( i_sgx             ),
        .i_cart_we          ( 1'b0              ),
        .i_cart_wadr        ( '0                ),
        .i_cart_wdat        ( 8'h00             ),
        .o_cart_cs          ( w_cart_cs         ),
        .o_cart_wr          ( w_cart_wr         ),
        .o_cart_adr         ( w_cart_adr        ),
        .o_cart_wdat        ( w_cart_wdat       ),
        .i_cart_rdat        ( w_cart_rdat       ),
        .i_cart_ready       ( w_cart_ready      ),
        .o_cart_ena         ( w_cart_ena        ),
        .o_cart_ac          ( w_cart_ac         ),
        .i_cd_img_present   ( o_disc            ),
        .o_cd_img_req       ( w_img_req         ),
        .o_cd_img_hdr       ( w_img_hdr         ),
        .o_cd_img_lba       ( w_img_lba         ),
        .i_cd_img_valid     ( w_img_valid       ),
        .i_cd_img_data      ( w_img_data        ),
        .o_cd_play_state    ( o_cd_play_state   ),
        .o_cd_play_lba      (                   ),
        .o_cd_adpcm         (                   ),
        .o_cd_left          (                   ),
        .o_cd_right         (                   ),
        .o_vga_hsync        ( o_vga_hs          ),
        .o_vga_vsync        ( o_vga_vs          ),
        .o_vga_de           ( o_vga_de          ),
        .o_vga_r            ( o_vga_r           ),
        .o_vga_g            ( o_vga_g           ),
        .o_vga_b            ( o_vga_b           ),
        .o_audio            (                   ),
        .o_audio_left       ( o_audio_left      ),
        .o_audio_right      ( o_audio_right     ),
        .o_frame            ( o_frame           ),
        .o_gpio             ( o_gpio            ));

    //-----------------------------------------------------------------------------------
    // The cartridge bus in the DDR
    //-----------------------------------------------------------------------------------
    tg16_ddr_cart #(
        .CACHE_ADR  ( CACHE_ADR     ),
        .BASE       ( BASE          ),
        .CD_RAM     ( CD_ENA        )
    ) u_cart (
        .i_clk      ( i_clk         ), .i_rst_n    ( i_rst_n       ),
        .i_cs       ( w_cart_cs     ), .i_wr       ( w_cart_wr     ), .i_adr  ( w_cart_adr  ), .i_ac ( w_cart_ac ),
        .i_wdat     ( w_cart_wdat   ), .o_rdat     ( w_cart_rdat   ), .o_ready ( w_cart_ready ),
        .i_ena      ( w_cart_ena    ),
        .o_busy     (               ), .o_err      ( o_ddr_err     ), .o_fill ( ),
        .o_araddr   ( o_araddr      ), .o_arvalid  ( o_arvalid     ), .i_arready ( i_arready ),
        .o_arlen    ( o_arlen       ),
        .i_rdata    ( i_rdata       ), .i_rresp    ( i_rresp       ), .i_rlast   ( i_rlast   ),
        .i_rvalid   ( i_rvalid      ), .o_rready   ( o_rready      ),
        .o_awaddr   ( o_awaddr      ), .o_awvalid  ( o_awvalid     ), .i_awready ( i_awready ),
        .o_wdata    ( o_wdata       ), .o_wstrb    ( o_wstrb       ),
        .o_wvalid   ( o_wvalid      ), .i_wready   ( i_wready      ),
        .i_bresp    ( i_bresp       ), .i_bvalid   ( i_bvalid      ), .o_bready  ( o_bready  ));

    //-----------------------------------------------------------------------------------
    // The disc on the SD card
    //-----------------------------------------------------------------------------------
    tg16_sd_disc #(
        .HALF_SLOW  ( SD_HALF_SLOW  ),
        .HALF_FAST  ( SD_HALF_FAST  ),
        .HALF_ALT   ( SD_HALF_ALT   )
    ) u_sd (
        .i_clk      ( i_clk         ), .i_rst_n    ( i_rst_n       ),
        .o_cs       ( o_sd_cs       ), .o_sclk     ( o_sd_sclk     ),
        .o_mosi     ( o_sd_mosi     ), .i_miso     ( i_sd_miso     ), .i_slow ( i_sd_slow ),
        .i_base     ( 32'd0         ), .i_hold     ( 1'b0          ), .o_parked   (               ),
        .o_present  ( o_disc        ),
        .i_req      ( w_img_req     ), .i_hdr      ( w_img_hdr     ), .i_lba ( w_img_lba ),
        .o_valid    ( w_img_valid   ), .o_data     ( w_img_data    ),
        .o_busy     ( o_sd_busy     ), .o_err      ( o_sd_err      ),
        .o_err_code ( o_sd_err_code ), .o_v2 ( o_sd_v2 ), .o_hc ( o_sd_hc ));

    //-----------------------------------------------------------------------------------
    // Disc diagnostics: the image port as the drive sees it
    //-----------------------------------------------------------------------------------
    localparam logic [63:0] MAGIC = "IADTMPCE";
    logic                 r_dbg_hdr;
    logic [9:0]           r_dbg_i;
    logic [7:0]           r_dbg_match;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_dbg_hdr <= 1'b0; r_dbg_i <= '0; r_dbg_match <= '0;
            o_hdr_asked <= 1'b0; o_hdr_done <= 1'b0; o_hdr_ok <= 1'b0;
            o_sectors <= '0; o_lba <= '0;
        end else begin
            if (w_img_req) begin
                r_dbg_hdr <= w_img_hdr; r_dbg_i <= '0;
                if (w_img_hdr) begin
                    o_hdr_asked <= 1'b1; o_hdr_done <= 1'b0; o_hdr_ok <= 1'b0; r_dbg_match <= '0;
                end else begin
                    o_lba <= w_img_lba;
                    if (o_sectors != 16'hFFFF) o_sectors <= o_sectors + 16'd1;
                end
            end else if (w_img_valid && r_dbg_hdr) begin
                r_dbg_i <= r_dbg_i + 10'd1;
                if (r_dbg_i < 10'd8 && w_img_data == MAGIC[63 - 8 * r_dbg_i[2:0] -: 8])
                    r_dbg_match[r_dbg_i[2:0]] <= 1'b1;
                if (r_dbg_i == 10'd511) begin
                    o_hdr_done <= 1'b1; o_hdr_ok <= (r_dbg_match == 8'hFF);
                end
            end
        end
    end

endmodule
`default_nettype wire
