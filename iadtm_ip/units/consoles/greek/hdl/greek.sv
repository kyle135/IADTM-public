//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek.sv
//  Module:      greek
//  Description:
//      Greek, a console of our own: an SH-2, the sprite engine with the triangle engine's picture behind it, the
//      sample engine, work RAM, a way to DDR, a 640 x 480 picture and stereo sound. doc/GREEK_GATES.md says what is built and what isn't.
//
//      One clock of 100 MHz. The SH-2 moves in one of every CPU_DIV, so it runs at 50 MHz,
//      with hit_sh2's shorter paths (FAST). greek_bus has the address map. The sprite engine's interrupt comes at level 8, vector 68,
//      the triangle engine's at level 6, vector 67.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module greek
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter              HEX_FILE = "greek_demo.hex", // The program (greek_bus)
    parameter int          CPU_DIV  = 2,        // Clocks for one of the SH-2's, 2 to 8
    parameter logic [31:0] DDR_BASE = 32'h1000_0000 // Where Greek's 256 MB are on the DDR port: bits 27:0 are 0
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock, 100 MHz
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Display                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_pix_ce,            // The outputs below are a new pixel's
    output logic           o_hs_n,              // Horizontal sync, active low
    output logic           o_vs_n,              // Vertical sync, active low
    output logic           o_de,                // The pixel is in the picture
    output logic [23:0]    o_rgb,               // {R, G, B}
    //------------------------------------------//---------------------------------------
    // Sound, 48.8 kHz: every 2048 clocks       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic signed [15:0] o_left,
    output logic signed [15:0] o_right,
    output logic           o_sound,             // Pulse: a new pair; it stays until the next
    //------------------------------------------//---------------------------------------
    // Game pads, synchronous to i_clk          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_pads,              // Player 1: 15 there, 14 i_sticks are real, 11:0 {Start, Select, R, L, X, Y, A, B, Right, Left, Down, Up}; player 2: 16 bits up
    input  wire  [31:0]    i_sticks,            // Player 1's {right Y, right X, left Y, left X}, signed bytes, 0 in the middle; right and down are more
    //------------------------------------------//---------------------------------------
    // DDR, AXI3, 64 bits, INCR (greek_ddr)     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,
    output logic [1:0]     o_arid,
    output logic [3:0]     o_arlen,
    output logic           o_arvalid,
    input  wire            i_arready,
    input  wire  [63:0]    i_rdata,
    input  wire  [1:0]     i_rid,
    input  wire  [1:0]     i_rresp,
    input  wire            i_rlast,
    input  wire            i_rvalid,
    output logic           o_rready,
    output logic [31:0]    o_awaddr,            // One beat a burst, WLAST always 1
    output logic           o_awvalid,
    input  wire            i_awready,
    output logic [63:0]    o_wdata,
    output logic [7:0]     o_wstrb,
    output logic           o_wvalid,
    input  wire            i_wready,
    input  wire  [1:0]     i_bresp,
    input  wire            i_bvalid,
    output logic           o_bready,
    //------------------------------------------//---------------------------------------
    // Monitor                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_underflow,         // Stays 1: a dot came too late
    output logic           o_fault,             // Stays 1: a bus cycle to where nothing is, or a DDR error
    output logic [31:0]    o_pc,                // The SH-2's last instruction
    output logic           o_retire             // One clock an instruction
);
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic            r_ce;                      // The SH-2's clocks
    logic [2:0]      r_div;
    logic            r_sh2_rst_n;               // Its reset, which ends just after one of them
    logic [3:0]      r_irl;
    wire             w_req, w_we, w_burst, w_ready;
    wire  [26:0]     w_adr;
    wire  [3:0]      w_be;
    wire  [31:0]     w_wdat, w_rdat, w_rdat_mate;
    wire  [26:0]     w_cyc_adr;                 // The cycle that greek_bus has taken
    wire             w_cyc_we;
    wire  [3:0]      w_cyc_be;
    wire  [31:0]     w_cyc_wdat;
    wire             w_ram_ena;
    wire  [16:2]     w_ram_adr;
    wire             w_ram_pair;
    wire  [31:0]     w_ram_wdat, w_ram_rdat, w_ram_rdat_mate;
    wire             w_psel, w_penable;
    wire             w_se_psel = w_psel && !w_cyc_adr[12], w_sm_psel = w_psel && w_cyc_adr[12];
    wire  [31:0]     w_te_araddr;               // Textures
    wire  [3:0]      w_te_arlen;
    wire  [2:0]      w_te_arsize;
    wire  [1:0]      w_te_arburst;
    wire             w_te_arvalid, w_te_arready, w_te_rlast, w_te_rvalid, w_te_rready;
    wire  [63:0]     w_te_rdata;
    wire  [1:0]      w_te_rresp;
    wire             w_te_psel, w_te_pready, w_te_pslverr, w_te_irq;
    wire  [31:0]     w_te_prdata;
    wire             w_se_pready, w_se_pslverr, w_sm_pready, w_sm_pslverr;
    wire  [31:0]     w_se_prdata, w_sm_prdata;
    wire  [31:0]     w_sm_araddr;
    wire             w_sm_arvalid, w_sm_arready, w_sm_rvalid, w_sm_rready;
    wire  [63:0]     w_sm_rdata;
    wire  [1:0]      w_sm_rresp;
    wire             w_irq;
    logic            r_double;                  // The engine's CTRL bit 1, as written
    wire             w_ddr_ena, w_ddr_done, w_ddr_error, w_bus_fault;
    wire             w_ddr_line;
    wire  [127:0]    w_ddr_data;
    wire             w_ram_arvalid, w_ram_arready, w_ram_rlast, w_ram_rvalid, w_ram_rready;
    wire  [63:0]     w_ram_rdata;
    wire  [1:0]      w_ram_rresp;
    wire  [31:0]     w_araddr;
    wire  [3:0]      w_arlen;
    wire  [2:0]      w_arsize;
    wire  [1:0]      w_arburst;
    wire             w_arvalid, w_arready, w_rlast, w_rvalid, w_rready;
    wire  [63:0]     w_rdata;
    wire  [1:0]      w_rresp;
    wire             w_frame_go, w_line_go;
    wire  signed [10:0] w_line;
    wire             w_screen_go;               // The triangle engine's lines are the display's own
    wire  signed [10:0] w_screen_line;
    wire             w_bg_on, w_bg_valid;
    wire  [23:0]     w_bg_rgb;
    wire  [2:0]      w_bg_pri;
    wire             w_dot_valid, w_dot_ready, w_dot_last, w_bg_ready;
    wire  [23:0]     w_dot_rgb;
    wire             w_iack, w_txd, w_sck, w_sck_oe;
    wire  [3:0]      w_iack_lvl;
    wire             w_unused = &{1'b0, w_arsize, w_arburst, w_dot_last,
                                  w_iack, w_iack_lvl, w_txd, w_sck, w_sck_oe, w_sm_rready,
                                  w_te_arlen, w_te_arsize, w_te_arburst, w_te_rready};

    always_ff @(posedge i_clk) begin : ENABLE
        if (!i_rst_n) begin
            r_ce  <= 1'b0;
            r_div <= 3'd0;
            r_irl <= 4'd0;
            r_sh2_rst_n <= 1'b0;
        end
        else begin
            r_ce  <= (r_div == 3'(CPU_DIV - 1));
            r_div <= (r_div == 3'(CPU_DIV - 1)) ? 3'd0 : r_div + 3'd1;
            if (r_ce) begin
                r_irl       <= w_irq ? 4'd8 : w_te_irq ? 4'd6 : 4'd0;
                r_sh2_rst_n <= 1'b1;
            end
        end
    end : ENABLE

    // The engine doesn't say whether it shows lines twice, so the write to its CTRL (0x20) is read here too
    always_ff @(posedge i_clk) begin : DOUBLE
        if (!i_rst_n) r_double <= 1'b0;
        else if (w_se_psel && w_penable && w_se_pready && w_cyc_we && (w_cyc_adr[11:2] == 10'h008) && w_cyc_be[0])
            r_double <= w_cyc_wdat[1];
    end : DOUBLE

    assign o_fault = w_bus_fault || w_ddr_error;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    hit_sh2 #( .MASTER ( 1'b1 ), .FAST ( 1'b1 ), .PAIR ( 1'b1 ), .DMAC ( 1'b0 ), .DSHIFT ( 1'b1 ) ) u_sh2 (
        .i_clk        ( i_clk       ), .i_ce         ( r_ce        ), .i_rst_n      ( r_sh2_rst_n),
        .o_bus_req    ( w_req       ), .o_bus_adr    ( w_adr       ), .o_bus_we     ( w_we       ),
        .o_bus_be     ( w_be        ), .o_bus_wdat   ( w_wdat      ), .o_bus_burst  ( w_burst    ),
        .i_bus_ready  ( w_ready     ), .i_bus_rdat   ( w_rdat      ), .i_bus_rdat_mate ( w_rdat_mate ),
        .i_irl        ( r_irl       ), .o_iack       ( w_iack      ), .o_iack_lvl   ( w_iack_lvl ),
        .i_ivec_ready ( 1'b1        ), .i_ivec       ( 8'd0        ),   // The SH-2's own vectors
        .i_nmi        ( 1'b1        ), .i_fti        ( 1'b1        ), .i_dreq       ( 2'b00      ),
        .i_rxd        ( 1'b1        ), .i_sck        ( 1'b1        ),
        .o_txd        ( w_txd       ), .o_sck        ( w_sck       ), .o_sck_oe     ( w_sck_oe   ),
        .o_pc         ( o_pc        ), .o_retire     ( o_retire    ));

    greek_bus #( .HEX_FILE ( HEX_FILE ) ) u_bus (
        .i_clk        ( i_clk       ), .i_ce         ( r_ce        ), .i_rst_n      ( i_rst_n    ),
        .i_req        ( w_req       ), .i_adr        ( w_adr       ), .i_we         ( w_we       ),
        .i_be         ( w_be        ), .i_wdat       ( w_wdat      ), .i_burst      ( w_burst    ),
        .o_ready      ( w_ready     ), .o_rdat       ( w_rdat      ), .o_rdat_mate ( w_rdat_mate ),
        .o_adr        ( w_cyc_adr   ), .o_we         ( w_cyc_we    ), .o_be         ( w_cyc_be   ),
        .o_wdat       ( w_cyc_wdat  ),
        .o_ram_ena    ( w_ram_ena   ), .o_ram_adr    ( w_ram_adr  ), .o_ram_wdat   ( w_ram_wdat  ), .i_ram_rdat   ( w_ram_rdat  ),
        .o_ram_pair   ( w_ram_pair  ), .i_ram_rdat_mate ( w_ram_rdat_mate ),
        .o_ddr_ena    ( w_ddr_ena   ), .i_ddr_done   ( w_ddr_done  ), .i_ddr_line   ( w_ddr_data ), .o_ddr_line   ( w_ddr_line ),
        .o_psel       ( w_psel      ), .o_tri_psel   ( w_te_psel   ), .o_penable    ( w_penable   ),
        .i_pready     ( w_te_psel ? w_te_pready  : w_cyc_adr[12] ? w_sm_pready  : w_se_pready  ),
        .i_prdata     ( w_te_psel ? w_te_prdata  : w_cyc_adr[12] ? w_sm_prdata  : w_se_prdata  ),
        .i_pslverr    ( w_te_psel ? w_te_pslverr : w_cyc_adr[12] ? w_sm_pslverr : w_se_pslverr ),
        .i_pads       ( i_pads      ), .i_sticks ( i_sticks ), .o_fault      ( w_bus_fault ));

    greek_ddr #( .DDR_BASE ( DDR_BASE ) ) u_ddr (
        .i_clk         ( i_clk         ), .i_rst_n       ( i_rst_n       ),
        .i_ena         ( w_ddr_ena     ), .i_we          ( w_cyc_we      ), .i_adr         ( w_cyc_adr[25:2] ),
        .i_be          ( w_cyc_be      ), .i_wdat        ( w_cyc_wdat    ),
        .o_done        ( w_ddr_done    ), .i_line        ( w_ddr_line    ), .o_line        ( w_ddr_data    ), .o_error       ( w_ddr_error   ),
        .i_se_araddr   ( w_araddr      ), .i_se_arlen    ( w_arlen       ), .i_se_arvalid  ( w_arvalid     ),
        .o_se_arready  ( w_arready     ), .o_se_rdata    ( w_rdata       ), .o_se_rresp    ( w_rresp       ),
        .o_se_rlast    ( w_rlast       ), .o_se_rvalid   ( w_rvalid      ), .i_se_rready   ( w_rready      ),
        .i_sm_araddr   ( w_sm_araddr   ), .i_sm_arvalid  ( w_sm_arvalid  ), .o_sm_arready  ( w_sm_arready  ),
        .o_sm_rdata    ( w_sm_rdata    ), .o_sm_rresp    ( w_sm_rresp    ), .o_sm_rvalid   ( w_sm_rvalid   ),
        .i_te_araddr   ( w_te_araddr   ), .i_te_arvalid  ( w_te_arvalid  ), .o_te_arready  ( w_te_arready  ),
        .o_te_rdata    ( w_te_rdata    ), .o_te_rresp    ( w_te_rresp    ), .o_te_rlast    ( w_te_rlast    ),
        .o_te_rvalid   ( w_te_rvalid   ),
        .o_ram_arvalid ( w_ram_arvalid ), .i_ram_arready ( w_ram_arready ), .i_ram_rdata   ( w_ram_rdata   ),
        .i_ram_rresp   ( w_ram_rresp   ), .i_ram_rlast   ( w_ram_rlast   ), .i_ram_rvalid  ( w_ram_rvalid  ),
        .o_ram_rready  ( w_ram_rready  ),
        .o_araddr, .o_arid, .o_arlen, .o_arvalid, .i_arready,
        .i_rdata, .i_rid, .i_rresp, .i_rlast, .i_rvalid, .o_rready,
        .o_awaddr, .o_awvalid, .i_awready, .o_wdata, .o_wstrb, .o_wvalid, .i_wready,
        .i_bresp, .i_bvalid, .o_bready );

    greek_ram u_ram (
        .i_clk        ( i_clk       ), .i_rst_n      ( i_rst_n     ),
        .i_ena        ( w_ram_ena   ), .i_we         ( w_cyc_we    ), .i_adr        ( w_ram_adr   ),
        .i_be         ( w_cyc_be    ), .i_wdat       ( w_ram_wdat  ), .o_rdat       ( w_ram_rdat ),
        .i_pair       ( w_ram_pair  ), .o_rdat_mate  ( w_ram_rdat_mate ),
        .i_araddr     ( w_araddr    ), .i_arlen      ( w_arlen     ), .i_arvalid    ( w_ram_arvalid ),
        .o_arready    ( w_ram_arready ), .o_rdata    ( w_ram_rdata ), .o_rresp      ( w_ram_rresp ),
        .o_rlast      ( w_ram_rlast ), .o_rvalid     ( w_ram_rvalid ), .i_rready    ( w_ram_rready ));

    // Behind the sprites, when it is on; otherwise their own backdrop is
    sprite_engine #( .BG_IN ( 1'b1 ) ) u_sprites (
        .i_clk        ( i_clk       ), .i_rst_n      ( i_rst_n     ),
        .i_psel       ( w_se_psel   ), .i_penable    ( w_penable   ), .i_pwrite     ( w_cyc_we   ),
        .i_paddr      ( w_cyc_adr[11:0] ), .i_pwdata ( w_cyc_wdat  ), .i_pstrb      ( w_cyc_be   ),
        .o_pready     ( w_se_pready ), .o_prdata     ( w_se_prdata ), .o_pslverr    ( w_se_pslverr ),
        .o_irq        ( w_irq       ),
        .o_araddr     ( w_araddr    ), .o_arlen      ( w_arlen     ), .o_arsize     ( w_arsize   ),
        .o_arburst    ( w_arburst   ), .o_arvalid    ( w_arvalid   ), .i_arready    ( w_arready  ),
        .i_rdata      ( w_rdata     ), .i_rresp      ( w_rresp     ), .i_rlast      ( w_rlast    ),
        .i_rvalid     ( w_rvalid    ), .o_rready     ( w_rready    ),
        .i_frame_go   ( w_frame_go  ), .i_line_go    ( w_line_go   ), .i_line       ( w_line     ),
        .i_bg_on      ( w_bg_on     ), .i_bg_valid   ( w_bg_valid  ), .o_bg_ready   ( w_bg_ready  ),
        .i_bg_rgb     ( w_bg_rgb    ), .i_bg_pri     ( w_bg_pri    ),
        .o_pix_valid  ( w_dot_valid ), .i_pix_ready  ( w_dot_ready ),
        .o_pix_rgb    ( w_dot_rgb   ), .o_pix_last   ( w_dot_last  ));

    triangle_engine u_triangles (
        .i_clk        ( i_clk       ), .i_rst_n      ( i_rst_n     ),
        .i_psel       ( w_te_psel   ), .i_penable    ( w_penable   ), .i_pwrite     ( w_cyc_we   ),
        .i_paddr      ( w_cyc_adr[15:0] ), .i_pwdata ( w_cyc_wdat  ), .i_pstrb      ( w_cyc_be   ),
        .o_pready     ( w_te_pready ), .o_prdata     ( w_te_prdata ), .o_pslverr    ( w_te_pslverr ),
        .o_irq        ( w_te_irq    ),
        .o_araddr     ( w_te_araddr ), .o_arlen      ( w_te_arlen  ), .o_arsize     ( w_te_arsize  ),
        .o_arburst    ( w_te_arburst ), .o_arvalid   ( w_te_arvalid ), .i_arready   ( w_te_arready ),
        .i_rdata      ( w_te_rdata  ), .i_rresp      ( w_te_rresp  ), .i_rlast      ( w_te_rlast   ),
        .i_rvalid     ( w_te_rvalid ), .o_rready     ( w_te_rready ),
        .i_frame_go   ( w_frame_go  ), .i_line_go    ( w_screen_go ), .i_line       ( w_screen_line ),
        .o_bg_on      ( w_bg_on     ), .o_bg_valid   ( w_bg_valid  ), .i_bg_ready   ( w_bg_ready ),
        .o_bg_rgb     ( w_bg_rgb    ), .o_bg_pri     ( w_bg_pri    ));

    sample_engine u_samples (
        .i_clk        ( i_clk       ), .i_rst_n      ( i_rst_n     ),
        .i_psel       ( w_sm_psel   ), .i_penable    ( w_penable   ), .i_pwrite     ( w_cyc_we   ),
        .i_paddr      ( w_cyc_adr[11:0] ), .i_pwdata ( w_cyc_wdat  ), .i_pstrb      ( w_cyc_be   ),
        .o_pready     ( w_sm_pready ), .o_prdata     ( w_sm_prdata ), .o_pslverr    ( w_sm_pslverr ),
        .o_araddr     ( w_sm_araddr ), .o_arvalid    ( w_sm_arvalid ), .i_arready   ( w_sm_arready ),
        .i_rdata      ( w_sm_rdata  ), .i_rresp      ( w_sm_rresp  ), .i_rvalid     ( w_sm_rvalid ), .o_rready ( w_sm_rready ),
        .o_left       ( o_left      ), .o_right      ( o_right     ), .o_valid      ( o_sound    ));

    greek_video u_video (
        .i_double     ( r_double    ),
        .i_clk        ( i_clk       ), .i_rst_n      ( i_rst_n     ),
        .o_frame_go   ( w_frame_go  ), .o_line_go    ( w_line_go   ), .o_line       ( w_line     ),
        .o_screen_go  ( w_screen_go ), .o_screen_line ( w_screen_line ),
        .i_pix_valid  ( w_dot_valid ), .o_pix_ready  ( w_dot_ready ), .i_pix_rgb    ( w_dot_rgb  ),
        .o_pix_ce     ( o_pix_ce    ), .o_hs_n       ( o_hs_n      ), .o_vs_n       ( o_vs_n     ),
        .o_de         ( o_de        ), .o_rgb        ( o_rgb       ), .o_underflow  ( o_underflow ));

endmodule : greek
`default_nettype wire
