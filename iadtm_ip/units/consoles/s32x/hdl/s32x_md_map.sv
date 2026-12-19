//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_md_map.sv
//  Module:      s32x_md_map
//  Description:
//      The 32X's Mega Drive side (Gate 1): the address map the adapter gives the 68000,
//      the Z80's window and the Mega Drive VDP's DMA. It sits between md's cartridge,
//      /TIME and expansion ports on one side, and the cartridge, the registers and the
//      frame buffer on the other. The source is Sega's 32X Hardware Manual, sections
//      3.1 and 4.2, except where marked.
//
//        Range              i_aden = 0   i_aden = 1
//        $000000-$0000FF    cartridge    the vector ROM (below)
//        $000100-$3FFFFF    cartridge    i_rv = 1: cartridge; 0: nothing
//        $800000-$83FFFF    md's own     nothing
//        $840000-$85FFFF    md's own     frame buffer        o_fb_sel
//        $860000-$87FFFF    md's own     overwrite image     o_fb_sel, o_fb_over
//        $880000-$8FFFFF    md's own     i_rv = 0: cartridge $000000-$07FFFF; 1: nothing
//        $900000-$9FFFFF    md's own     i_rv = 0: cartridge bank i_bank, 1 MiB each;
//                                        1: nothing
//        $A130EC-$A130EF    "MARS"       "MARS"
//        $A15100-$A1517F    registers    registers           o_sys_sel
//        $A15180-$A151FF    nothing      VDP registers       o_vdp_sel
//        $A15200-$A153FF    nothing      palette             o_pal_sel
//
//      "Nothing" reads $FFFF, ignores writes and never waits. The manual does not say
//      what is read there. Nor does it say whether $A15180 up answers before ADEN is set;
//      here it does not. The rest of /TIME ($A130F1-$A130FF, the cartridge's own bank
//      registers) goes to the cartridge, whatever RV is; the manual asks programs to
//      set RV first.
//
//      Vector ROM: vector n (n = 1-63) is $880200 + 6(n - 1), the cartridge's jump table,
//      as the manual has it. Vector 0 reads 0, so a 68000 reset starts its stack at the
//      top of work RAM (our choice). The H-interrupt's vector, $70-$73, is also RAM, so a
//      program can point it at work RAM while RV hides the jump table: the manual does not
//      mention this, but MAME and PicoDrive both have it. Reset puts the table's entry back.
//
//      Ports: a read is a level (i_cart_rd or i_exp_rd) with i_adr, until o_cart_ready or
//      o_exp_ready; a write is a one-clock pulse, for the expansion port once o_exp_ready
//      is high. The selects and the cartridge's address follow i_adr alone, and are not
//      qualified by a cycle: o_dev_rd and o_dev_wr are. A cartridge write never waits.
//      The settings i_aden, i_rv and i_bank are register outputs, and a change takes
//      effect at once, so it must not come in the middle of another cycle; a 68000 write
//      does not.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_md_map
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Settings                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_aden,               // $A15100 D0: the 32X is mapped
    input  wire           i_rv,                 // $A15106 D0: ROM to VRAM DMA
    input  wire  [ 1:0]   i_bank,               // $A15104 D1-D0: bank at $900000
    //------------------------------------------//---------------------------------------
    // md: address and write data               // Descriptions
    //------------------------------------------//---------------------------------------
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [23:1]   i_adr,                // o_exp_adr: A23-A1 of any cycle (A22 unused)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [ 1:0]   i_be,                 // o_dev_be {even, odd}
    input  wire  [15:0]   i_dat,                // o_dev_dat
    //------------------------------------------//---------------------------------------
    // md: cartridge and /TIME ports            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cart_rd,            // Read, $000000-$3FFFFF
    input  wire           i_cart_wr,            // Write pulse
    output logic [15:0]   o_cart_dat,           // Read data
    output logic          o_cart_ready,         // It is valid
    output logic [15:0]   o_time_dat,           // $A13000-$A130FF read data
    //------------------------------------------//---------------------------------------
    // md: expansion port                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_exp_mem_en,         // Take $800000-$9FFFFF
    output logic          o_exp_reg_en,         // Take $A15100-$A153FF
    input  wire           i_exp_rd,             // Read
    input  wire           i_exp_wr,             // Write pulse
    output logic [15:0]   o_exp_dat,            // Read data
    output logic          o_exp_ready,          // It is valid, or the write can be taken
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rom_rd,             // Read
    output logic          o_rom_wr,             // Write pulse (i_be, i_dat)
    output logic [21:1]   o_rom_adr,            // Word address
    input  wire  [15:0]   i_rom_dat,            // Read data
    input  wire           i_rom_ready,          // It is valid
    //------------------------------------------//---------------------------------------
    // Registers, palette and frame buffer      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_sys_sel,            // System registers, A6-A1
    output logic          o_vdp_sel,            // VDP registers, A6-A1
    output logic          o_pal_sel,            // Palette, A8-A1
    output logic          o_fb_sel,             // Frame buffer, A16-A1
    output logic          o_fb_over,            // ... through the overwrite image
    output logic          o_dev_rd,             // Read of the selected one
    output logic          o_dev_wr,             // Write pulse to it (i_be, i_dat)
    output logic [16:1]   o_dev_adr,            // Word address, A16-A1
    input  wire  [15:0]   i_dev_dat,            // Its read data
    input  wire           i_dev_ready           // Data valid, or the write can be taken
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] NOTHING   = 16'hFFFF;
    localparam logic [31:0] JUMPS     = 32'h0088_0200; // The jump table: vector 1
    localparam logic [ 5:0] V_HINT    = 6'd28;  // Level 4 autovector, the H-interrupt's
    localparam logic [31:0] HINT_INIT = JUMPS + 32'd6 * (32'(V_HINT) - 32'd1);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [31:0]  r_hint;                       // The H-interrupt's vector

    // Combinational signals
    logic         c_vec;                        // In the vector ROM
    logic         c_low;                        // The cartridge shows at $000100 up
    logic         c_mem;                        // In $800000-$9FFFFF
    logic         c_fixed;                      // $880000-$8FFFFF
    logic         c_banked;                     // $900000-$9FFFFF
    logic         c_win;                        // A cartridge window, with RV = 0
    logic         c_dev;                        // One of the device selects
    logic [ 5:0]  c_vec_n;                      // Vector number
    logic [15:0]  c_vec_dat;                    // Vector ROM word

    //-----------------------------------------------------------------------------------
    // Address decode
    //-----------------------------------------------------------------------------------
    assign c_vec    = i_aden && (i_adr[21:8] == 14'd0);
    assign c_low    = !i_aden || (i_rv && !c_vec);
    assign c_mem    = i_aden && !i_adr[21];
    assign c_fixed  = c_mem && (i_adr[20:19] == 2'b01);
    assign c_banked = c_mem && i_adr[20];
    assign c_win    = (c_fixed || c_banked) && !i_rv;

    // A21 tells md's two expansion ranges apart ($800000-$9FFFFF, $A15100-$A153FF), and
    // md has decoded the rest.
    assign o_exp_mem_en = i_aden;
    assign o_exp_reg_en = 1'b1;
    assign o_fb_sel     = c_mem && (i_adr[20:18] == 3'b001);
    assign o_fb_over    = i_adr[17];
    assign o_sys_sel    = i_adr[21] && (i_adr[9:7] == 3'b010);
    assign o_vdp_sel    = i_adr[21] && (i_adr[9:7] == 3'b011) && i_aden;
    assign o_pal_sel    = i_adr[21] && i_adr[9] && i_aden;
    assign c_dev        = o_fb_sel || o_sys_sel || o_vdp_sel || o_pal_sel;

    //-----------------------------------------------------------------------------------
    // Cartridge: md's own cartridge port, or a window on the expansion port
    //-----------------------------------------------------------------------------------
    assign o_rom_rd  = (i_cart_rd && c_low) || (i_exp_rd && c_win);
    assign o_rom_wr  = (i_cart_wr && c_low) || (i_exp_wr && c_win);

    always_comb begin : ROM_ADDRESS
        o_rom_adr = i_adr[21:1];                // $000000-$3FFFFF
        if (i_adr[23])                          // A window
            o_rom_adr[21:19] = i_adr[20] ? {i_bank, i_adr[19]} : 3'b000;
    end : ROM_ADDRESS

    assign o_cart_dat   = c_vec ? c_vec_dat : (c_low ? i_rom_dat : NOTHING);
    assign o_cart_ready = !c_low || i_rom_ready;
    assign o_time_dat   = (i_adr[7:2] != 6'h3B) ? NOTHING : (i_adr[1] ? "RS" : "MA");

    //-----------------------------------------------------------------------------------
    // Expansion port
    //-----------------------------------------------------------------------------------
    assign o_dev_rd    = i_exp_rd && c_dev;
    assign o_dev_wr    = i_exp_wr && c_dev;
    assign o_dev_adr   = i_adr[16:1];
    assign o_exp_dat   = c_win ? i_rom_dat : (c_dev ? i_dev_dat : NOTHING);
    assign o_exp_ready = c_win ? (i_rom_ready || !i_exp_rd) : (!c_dev || i_dev_ready);

    //-----------------------------------------------------------------------------------
    // Vector ROM: 6(n - 1) is 4(n - 1) + 2(n - 1), at most $174, so only the low word of
    // an entry depends on n.
    //-----------------------------------------------------------------------------------
    assign c_vec_n = i_adr[7:2];

    always_comb begin : VECTORS
        logic [5:0] k;
        k = c_vec_n - 6'd1;
        if (c_vec_n == 6'd0)
            c_vec_dat = 16'h0000;
        else if (c_vec_n == V_HINT)
            c_vec_dat = i_adr[1] ? r_hint[15:0] : r_hint[31:16];
        else
            c_vec_dat = i_adr[1] ? (JUMPS[15:0] + {8'd0, k, 2'b00} + {9'd0, k, 1'b0}) : JUMPS[31:16];
    end : VECTORS

    always_ff @(posedge i_clk) begin : HINT_VECTOR
        if (!i_rst_n)
            r_hint <= HINT_INIT;
        else if (i_cart_wr && c_vec && (c_vec_n == V_HINT))
            case (i_adr[1])
                1'b0: begin
                    if (i_be[1]) r_hint[31:24] <= i_dat[15:8];
                    if (i_be[0]) r_hint[23:16] <= i_dat[7:0];
                end
                1'b1: begin
                    if (i_be[1]) r_hint[15:8] <= i_dat[15:8];
                    if (i_be[0]) r_hint[7:0]  <= i_dat[7:0];
                end
            endcase
    end : HINT_VECTOR

endmodule : s32x_md_map
`default_nettype wire
