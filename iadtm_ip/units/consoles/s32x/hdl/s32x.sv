//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x.sv
//  Module:      s32x
//  Description:
//      The Sega 32X with its Mega Drive (doc/S32X_SCOPE.md). As of Gate 5:
//
//        u_md      md            the Mega Drive, with the 32X on its cartridge and
//                                expansion ports
//        u_map     s32x_md_map   the 32X as the Mega Drive sees it
//        u_sys     s32x_sys      system registers, communication, interrupts, FIFO, PWM
//        u_raster  s32x_raster   the 32X's line and frame counters
//        u_vdp     s32x_vdp      the VDP: registers, palette, frame buffers, picture
//        u_mix     s32x_mix      the Mega Drive's picture and the 32X's in one
//        u_snd     s32x_snd      its sound and the PWM's in one
//        u_sh2     s32x_sh2      both SH-2s, their bus and boot ROMs
//        u_sdram   s32x_sdram    256 KB of SDRAM in an external DDR
//        u_cart    s32x_cart     the cartridge, shared
//
//      Resets: i_rst_n is power-on. i_reset_btn is the Mega Drive's reset button (high =
//      pressed, synchronous, no bounce): it restarts the Mega Drive and gives both SH-2s
//      the VRES interrupt; the 32X keeps its state, so a 68000 restarted with ADEN = 1
//      takes its start address from the vector ROM. i_ddr_rst_n belongs to the DDR port
//      (s32x_sdram) and may stay high through the others.
//
//      The cartridge: i_cart_ready must mean that i_cart_dat is the word at o_cart_adr
//      (s32x_cart), or be tied high if the word always comes within two clocks.
//
//      i_rom_wr loads dumps of the three original boot ROMs over ours, a word at a time,
//      while i_rst_n is high and before the cartridge starts (hold i_reset_btn):
//        i_rom_adr $000-$7FE  master SH-2, $800-$BFE  slave SH-2, $C00-$CFE  68000
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      MASTER_HZ  = 53693175, // Master clock in Hz (NTSC)
    parameter logic [7:0]  VERSION    = 8'hA0,  // Mega Drive version register
    parameter logic [31:0] SDRAM_BASE = 32'h0180_0000 // The SDRAM in the DDR
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, 53.693175 MHz (NTSC)
    input  wire           i_rst_n,              // Active-low synchronous reset: power-on
    input  wire           i_reset_btn,          // The reset button, high = pressed
    //------------------------------------------//---------------------------------------
    // Boot ROM loading                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rom_wr,             // Write a word
    input  wire  [11:1]   i_rom_adr,
    input  wire  [15:0]   i_rom_dat,
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cart_n,             // High: no cartridge
    output logic          o_cart_rd,            // Read (level)
    output logic          o_cart_wr,            // Write pulse
    output logic [21:1]   o_cart_adr,           // Word address
    output logic [ 1:0]   o_cart_be,            // Byte enables {even, odd}
    output logic [15:0]   o_cart_dat,           // Write data
    input  wire  [15:0]   i_cart_dat,           // Read data
    input  wire           i_cart_ready,         // It is the word at o_cart_adr
    output logic          o_time_wr,            // Write pulse to $A13000-$A130FF...
    output logic [ 7:1]   o_time_adr,           // ...at this word address
    output logic [ 1:0]   o_time_be,
    output logic [15:0]   o_time_dat,
    //------------------------------------------//---------------------------------------
    // SDRAM: AXI3 master, 64 bits (ID 0,       // Descriptions
    // INCR, 8-byte beats, one at a time)       //
    //------------------------------------------//---------------------------------------
    input  wire           i_ddr_rst_n,          // The DDR port's reset
    output logic          o_ddr_err,            // AXI error or timeout (sticky)
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [ 3:0]   o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [ 1:0]   i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [ 7:0]   o_wstrb,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [ 1:0]   i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready,
    //------------------------------------------//---------------------------------------
    // Video and sound, both machines mixed     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Last clock of a pixel
    output logic          o_hsync_n,            // Horizontal sync
    output logic          o_vsync_n,            // Vertical sync
    output logic          o_de,                 // Picture area
    output logic          o_h40,                // 1: 320 pixels in this line, 0: 256
    output logic [ 4:0]   o_r,                  // Pixel colour, 0 outside the picture
    output logic [ 4:0]   o_g,
    output logic [ 4:0]   o_b,
    output logic          o_snd_tick,           // Pulse: a new sample
    output logic signed [15:0] o_snd_l,
    output logic signed [15:0] o_snd_r,
    //------------------------------------------//---------------------------------------
    // Controllers (md's)                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_pad1_type,          // 0 none, 1 3-button, 2 6-button
    input  wire  [11:0]   i_pad1,
    input  wire  [ 1:0]   i_pad2_type,
    input  wire  [11:0]   i_pad2,
    input  wire  [ 2:0]   i_th,                 // TH driven by a device (1 = idle)
    //------------------------------------------//---------------------------------------
    // Monitor                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_aden,               // The 32X is on
    output logic [ 1:0]   o_sh2_retire,         // SH-2 instructions {slave, master}
    output logic [31:0]   o_sh2_pc [2],         // SH-2 PCs: master, slave
    output logic          o_halted,             // The 68000 halted (double bus fault)
    output logic [127:0]  o_dbg                 // The FIFO's debug counters (s32x_dreq)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // The Mega Drive's side
    logic         r_md_rst_n;                   // md's reset: power-on and the button
    logic         c_cart_rd, c_cart_wr, c_cart_ready;
    logic [15:0]  c_cart_dat, c_time_dat;
    logic         c_exp_mem_en, c_exp_reg_en, c_exp_rd, c_exp_wr, c_exp_ready;
    logic [23:1]  c_exp_adr;
    logic [15:0]  c_exp_dat;
    logic [ 4:0]  c_dev_sel;
    logic         c_dev_wr;
    logic [ 1:0]  c_md_be;
    logic [15:0]  c_md_dat;

    logic         c_rom_rd, c_rom_wr, c_rom_ready;
    logic [21:1]  c_rom_adr;
    logic [15:0]  c_rom_dat;
    logic         c_m_sys, c_m_vdp, c_m_pal, c_m_fb, c_m_over, c_m_rd, c_m_wr;
    logic [16:1]  c_m_adr;
    logic [15:0]  c_m_dat, c_m_vdp_dat;
    logic         c_m_vdp_ready;

    // Settings and events
    logic         c_res_n, c_rv, c_fm;
    logic [ 1:0]  c_bank;
    logic [11:0]  c_h;
    logic [ 8:0]  c_v;
    logic         c_hblk, c_vblk;
    logic         c_dreq1;
    logic         c_md_pix, c_md_hs_n, c_md_vs_n, c_md_de, c_md_h40, c_md_bd, c_md_tick;
    logic [11:0]  c_md_rgb;
    logic signed [15:0] c_md_l, c_md_r, c_pwm_l, c_pwm_r;
    logic         c_on, c_pri;
    logic [15:0]  c_dot;
    logic         r_btn;
    logic [ 3:0]  c_irl [2];

    // The SH-2s' side
    logic         c_ce;
    logic         c_ram_req, c_ram_we, c_ram_burst, c_ram_ready;
    logic [17:2]  c_ram_adr;
    logic [ 3:0]  c_ram_be;
    logic [31:0]  c_ram_wdat, c_ram_rdat;
    logic         c_s_cpu, c_s_sys, c_s_wr, c_s_rd_end;
    logic         c_s_vdp, c_s_pal, c_s_fb, c_s_over, c_s_rd;
    logic         c_s_full, c_s_empty;
    logic         c_dreq0;
    logic [21:1]  c_s_adr;
    logic [ 1:0]  c_s_be;
    logic [15:0]  c_s_wdat, c_s_dat, c_s_vdp_dat;
    logic         c_s_vdp_ready;
    logic         c_s_cart, c_s_cart_we, c_s_cart_ready;
    logic [15:0]  c_s_cart_dat;

    //-----------------------------------------------------------------------------------
    // The Mega Drive
    //-----------------------------------------------------------------------------------
    // A register: the 68000's reset is asynchronous.
    always_ff @(posedge i_clk) begin : MD_RESET
        r_md_rst_n <= i_rst_n && !i_reset_btn;
    end : MD_RESET

    /* verilator lint_off PINCONNECTEMPTY */
    md #( .MASTER_HZ ( MASTER_HZ ), .VERSION ( VERSION ) ) u_md (
        .i_clk         ( i_clk        ), .i_rst_n       ( r_md_rst_n   ),
        .o_ce_68k      (              ), .o_ce_fm       (              ),
        .o_ce_z80      (              ), .o_ce_psg      (              ),
        .o_cart_rd     ( c_cart_rd    ), .o_cart_wr     ( c_cart_wr    ),
        .o_cart_adr    (              ), .i_cart_dat    ( c_cart_dat   ),
        .i_cart_ready  ( c_cart_ready ),
        .o_dev_sel     ( c_dev_sel    ), .o_dev_rd      (              ),
        .o_dev_wr      ( c_dev_wr     ), .o_dev_adr     (              ),
        .o_dev_be      ( c_md_be      ), .o_dev_dat     ( c_md_dat     ),
        .i_dev_ready   ( 1'b1         ), .i_time_dat    ( c_time_dat   ),
        .i_exp_mem_en  ( c_exp_mem_en ), .i_exp_reg_en  ( c_exp_reg_en ),
        .o_exp_rd      ( c_exp_rd     ), .o_exp_wr      ( c_exp_wr     ),
        .o_exp_adr     ( c_exp_adr    ), .i_exp_dat     ( c_exp_dat    ),
        .i_exp_ready   ( c_exp_ready  ),
        .o_pix_ce      ( c_md_pix     ), .o_hsync_n     ( c_md_hs_n    ),
        .o_vsync_n     ( c_md_vs_n    ), .o_de          ( c_md_de      ),
        .o_h40         ( c_md_h40     ),
        .o_r           ( c_md_rgb[11:8] ), .o_g         ( c_md_rgb[7:4] ), .o_b ( c_md_rgb[3:0] ),
        .o_bd          ( c_md_bd      ),
        .o_psg_wr      (              ), .o_psg_dat     (              ),
        .o_snd_tick    ( c_md_tick    ), .o_snd_l       ( c_md_l       ), .o_snd_r ( c_md_r ),
        .i_pad1_type   ( i_pad1_type  ), .i_pad1        ( i_pad1       ),
        .i_pad2_type   ( i_pad2_type  ), .i_pad2        ( i_pad2       ), .i_th ( i_th ),
        .o_mon_as_n    (              ), .o_mon_rd_wr_n (              ),
        .o_mon_uds_n   (              ), .o_mon_lds_n   (              ),
        .o_mon_adr     (              ), .o_mon_fc      (              ), .o_mon_dat ( ),
        .o_mon_dtack_n (              ), .o_mon_region  (              ), .o_mon_ipl_n ( ),
        .o_halted      ( o_halted     )
    );

    s32x_md_map u_map (
        .i_clk        ( i_clk        ), .i_rst_n      ( i_rst_n      ),
        .i_aden       ( o_aden       ), .i_rv         ( c_rv         ), .i_bank ( c_bank ),
        .i_vec_wr     ( i_rom_wr && (i_rom_adr[11:8] == 4'hC) ),
        .i_vec_adr    ( i_rom_adr[7:1] ), .i_vec_dat  ( i_rom_dat    ),
        .i_adr        ( c_exp_adr    ), .i_be         ( c_md_be      ), .i_dat  ( c_md_dat ),
        .i_cart_rd    ( c_cart_rd    ), .i_cart_wr    ( c_cart_wr    ),
        .o_cart_dat   ( c_cart_dat   ), .o_cart_ready ( c_cart_ready ), .o_time_dat ( c_time_dat ),
        .o_exp_mem_en ( c_exp_mem_en ), .o_exp_reg_en ( c_exp_reg_en ),
        .i_exp_rd     ( c_exp_rd     ), .i_exp_wr     ( c_exp_wr     ),
        .o_exp_dat    ( c_exp_dat    ), .o_exp_ready  ( c_exp_ready  ),
        .o_rom_rd     ( c_rom_rd     ), .o_rom_wr     ( c_rom_wr     ), .o_rom_adr ( c_rom_adr ),
        .i_rom_dat    ( c_rom_dat    ), .i_rom_ready  ( c_rom_ready  ),
        .o_sys_sel    ( c_m_sys      ), .o_vdp_sel    ( c_m_vdp      ), .o_pal_sel ( c_m_pal  ),
        .o_fb_sel     ( c_m_fb       ), .o_fb_over    ( c_m_over     ),
        .o_dev_rd     ( c_m_rd       ), .o_dev_wr     ( c_m_wr       ), .o_dev_adr ( c_m_adr  ),
        .i_dev_dat    ( c_m_sys ? c_m_dat : c_m_vdp_dat ), .i_dev_ready ( c_m_sys || c_m_vdp_ready )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign o_time_wr  = c_dev_wr && c_dev_sel[3];
    assign o_time_adr = c_exp_adr[7:1];
    assign o_time_be  = c_md_be;
    assign o_time_dat = c_md_dat;

    //-----------------------------------------------------------------------------------
    // Registers and interrupts
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BUTTON
        if (!i_rst_n) r_btn <= 1'b1;            // Held through power-on: no VRES
        else          r_btn <= i_reset_btn;
    end : BUTTON

    s32x_raster u_raster (
        .i_clk  ( i_clk  ), .i_rst_n ( i_rst_n ), .i_de ( c_md_de ), .i_vsync_n ( c_md_vs_n ),
        .o_h    ( c_h    ), .o_v     ( c_v     ),
        .o_hblk ( c_hblk ), .o_vblk  ( c_vblk  )
    );

    s32x_sys u_sys (
        .i_clk   ( i_clk   ), .i_ce    ( c_ce                ), .i_rst_n ( i_rst_n  ),
        .i_m_wr  ( c_m_wr && c_m_sys ), .i_m_adr ( c_m_adr[6:1] ),
        .i_m_be  ( c_md_be ), .i_m_dat ( c_md_dat            ), .o_m_dat ( c_m_dat  ),
        .i_s_cpu ( c_s_cpu ), .i_s_wr  ( c_s_wr && c_s_sys   ),
        .i_s_rd  ( c_s_rd_end && c_s_sys ), .o_dreq0 ( c_dreq0 ), .o_dreq1 ( c_dreq1 ), .i_s_adr ( c_s_adr[7:1] ),
        .i_s_be  ( c_s_be  ), .i_s_dat ( c_s_wdat            ), .o_s_dat ( c_s_dat  ),
        .i_hblk  ( c_hblk  ), .i_vblk  ( c_vblk              ),
        .i_vres  ( i_reset_btn && !r_btn ), .i_cart_n ( i_cart_n ),
        .i_fb_full ( c_s_full ), .i_fb_empty ( c_s_empty ),
        .o_pwm_l ( c_pwm_l ), .o_pwm_r ( c_pwm_r             ),
        .o_aden  ( o_aden  ), .o_res_n ( c_res_n             ), .o_fm    ( c_fm     ),
        .o_rv    ( c_rv    ), .o_bank  ( c_bank              ), .o_irl   ( c_irl    ),
        .o_dbg   ( o_dbg   )
    );

    //-----------------------------------------------------------------------------------
    // The VDP
    //-----------------------------------------------------------------------------------
    s32x_vdp u_vdp (
        .i_clk    ( i_clk   ), .i_ce    ( c_ce    ), .i_rst_n ( i_rst_n  ), .i_fm   ( c_fm   ),
        .i_h      ( c_h     ), .i_v     ( c_v     ), .i_hblk  ( c_hblk   ), .i_vblk ( c_vblk ),
        .i_m_sel  ( {c_m_fb, c_m_pal, c_m_vdp} ), .i_m_over ( c_m_over   ),
        .i_m_rd   ( c_m_rd  ), .i_m_wr  ( c_m_wr  ), .i_m_adr ( c_m_adr  ),
        .i_m_be   ( c_md_be ), .i_m_dat ( c_md_dat ),
        .o_m_dat  ( c_m_vdp_dat ), .o_m_ready ( c_m_vdp_ready ),
        .i_s_sel  ( {c_s_fb, c_s_pal, c_s_vdp} ), .i_s_over ( c_s_over   ),
        .i_s_rd   ( c_s_rd  ), .i_s_wr  ( c_s_wr  ), .i_s_adr ( c_s_adr[16:1] ),
        .i_s_be   ( c_s_be  ), .i_s_dat ( c_s_wdat ),
        .o_s_dat  ( c_s_vdp_dat ), .o_s_ready ( c_s_vdp_ready ),
        .o_s_full ( c_s_full ), .o_s_empty ( c_s_empty ),
        .o_on     ( c_on    ), .o_pri   ( c_pri   ), .o_dot   ( c_dot    )
    );

    //-----------------------------------------------------------------------------------
    // Both machines' picture and sound
    //-----------------------------------------------------------------------------------
    s32x_mix u_mix (
        .i_clk     ( i_clk     ), .i_rst_n   ( i_rst_n   ),
        .i_pix_ce  ( c_md_pix  ), .i_hsync_n ( c_md_hs_n ), .i_vsync_n ( c_md_vs_n ),
        .i_de      ( c_md_de   ), .i_h40     ( c_md_h40  ), .i_rgb     ( c_md_rgb  ), .i_bd ( c_md_bd ),
        .i_last    ( c_h[2:0] == 3'd0 ),
        .i_on      ( c_on      ), .i_pri     ( c_pri     ), .i_dot     ( c_dot     ),
        .o_pix_ce  ( o_pix_ce  ), .o_hsync_n ( o_hsync_n ), .o_vsync_n ( o_vsync_n ),
        .o_de      ( o_de      ), .o_h40     ( o_h40     ),
        .o_r       ( o_r       ), .o_g       ( o_g       ), .o_b       ( o_b       )
    );

    s32x_snd u_snd (
        .i_clk   ( i_clk      ), .i_rst_n ( i_rst_n ),
        .i_tick  ( c_md_tick  ), .i_md_l  ( c_md_l  ), .i_md_r  ( c_md_r  ),
        .i_pwm_l ( c_pwm_l    ), .i_pwm_r ( c_pwm_r ),
        .o_tick  ( o_snd_tick ), .o_l     ( o_snd_l ), .o_r     ( o_snd_r )
    );

    //-----------------------------------------------------------------------------------
    // The SH-2s
    //-----------------------------------------------------------------------------------
    s32x_sh2 u_sh2 (
        .i_clk       ( i_clk       ), .i_rst_n      ( i_rst_n        ),
        .i_res_n     ( c_res_n     ), .o_ce         ( c_ce           ),
        .i_irl       ( c_irl       ), .i_dreq       ( {c_dreq1, c_dreq0} ),
        .i_boot_wr   ( i_rom_wr && (i_rom_adr[11:10] != 2'b11) ),
        .i_boot_adr  ( i_rom_adr   ), .i_boot_dat   ( i_rom_dat      ),
        .o_ram_req   ( c_ram_req   ), .o_ram_adr    ( c_ram_adr      ),
        .o_ram_we    ( c_ram_we    ), .o_ram_be     ( c_ram_be       ),
        .o_ram_wdat  ( c_ram_wdat  ), .o_ram_burst  ( c_ram_burst    ),
        .i_ram_ready ( c_ram_ready ), .i_ram_rdat   ( c_ram_rdat     ),
        .o_cpu       ( c_s_cpu     ), .o_sys_sel    ( c_s_sys        ),
        .o_vdp_sel   ( c_s_vdp     ), .o_pal_sel    ( c_s_pal        ),
        .o_fb_sel    ( c_s_fb      ), .o_fb_over    ( c_s_over       ),
        .o_dev_rd    ( c_s_rd      ), .o_dev_rd_end ( c_s_rd_end     ), .o_dev_wr ( c_s_wr ),
        .o_dev_adr   ( c_s_adr     ), .o_dev_be     ( c_s_be         ),
        .o_dev_wdat  ( c_s_wdat    ),
        .i_dev_dat   ( c_s_sys ? c_s_dat : c_s_vdp_dat ), .i_dev_ready ( c_s_sys || c_s_vdp_ready ),
        .o_cart_req  ( c_s_cart    ), .o_cart_we    ( c_s_cart_we    ),
        .i_cart_dat  ( c_s_cart_dat ), .i_cart_ready ( c_s_cart_ready ),
        .o_pc        ( o_sh2_pc    ), .o_retire     ( o_sh2_retire   )
    );

    s32x_sdram #( .BASE ( SDRAM_BASE ) ) u_sdram (
        .i_clk     ( i_clk       ), .i_ce      ( c_ce        ), .i_rst_n   ( i_ddr_rst_n ),
        .i_req     ( c_ram_req   ), .i_adr     ( c_ram_adr   ), .i_we      ( c_ram_we    ),
        .i_be      ( c_ram_be    ), .i_wdat    ( c_ram_wdat  ), .i_burst   ( c_ram_burst ),
        .o_ready   ( c_ram_ready ), .o_rdat    ( c_ram_rdat  ), .o_err     ( o_ddr_err   ),
        .o_araddr  ( o_araddr    ), .o_arvalid ( o_arvalid   ), .i_arready ( i_arready   ),
        .o_arlen   ( o_arlen     ), .i_rdata   ( i_rdata     ), .i_rresp   ( i_rresp     ),
        .i_rlast   ( i_rlast     ), .i_rvalid  ( i_rvalid    ), .o_rready  ( o_rready    ),
        .o_awaddr  ( o_awaddr    ), .o_awvalid ( o_awvalid   ), .i_awready ( i_awready   ),
        .o_wdata   ( o_wdata     ), .o_wstrb   ( o_wstrb     ), .o_wvalid  ( o_wvalid    ),
        .i_wready  ( i_wready    ), .i_bresp   ( i_bresp     ), .i_bvalid  ( i_bvalid    ),
        .o_bready  ( o_bready    )
    );

    //-----------------------------------------------------------------------------------
    // The cartridge
    //-----------------------------------------------------------------------------------
    s32x_cart u_cart (
        .i_clk     ( i_clk          ), .i_rst_n ( i_rst_n     ), .i_rv    ( c_rv         ),
        .i_m_rd    ( c_rom_rd       ), .i_m_wr  ( c_rom_wr    ), .i_m_adr ( c_rom_adr    ),
        .i_m_be    ( c_md_be        ), .i_m_dat ( c_md_dat    ),
        .o_m_dat   ( c_rom_dat      ), .o_m_ready ( c_rom_ready ),
        .i_s_req   ( c_s_cart       ), .i_s_we  ( c_s_cart_we ), .i_s_adr ( c_s_adr      ),
        .i_s_be    ( c_s_be         ), .i_s_dat ( c_s_wdat    ),
        .o_s_dat   ( c_s_cart_dat   ), .o_s_ready ( c_s_cart_ready ),
        .o_rd      ( o_cart_rd      ), .o_wr    ( o_cart_wr   ), .o_adr   ( o_cart_adr   ),
        .o_be      ( o_cart_be      ), .o_dat   ( o_cart_dat  ),
        .i_dat     ( i_cart_dat     ), .i_ready ( i_cart_ready )
    );

    wire unused = &{1'b0, c_dev_sel};

endmodule : s32x
`default_nettype wire
