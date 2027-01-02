//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_sh2.sv
//  Module:      s32x_sh2
//  Description:
//      The 32X's SH-2 side: the two SH-2s (hit_sh2), their bus, their address map and
//      their boot ROMs. The source is Sega's 32X Hardware Manual, sections 3.1 and 7.
//
//        Address (A26-A0)     What                  Port         Clocks a word
//        0000000-0003FFF      boot ROM              here         3
//        0004000-00040FF      system registers      o_sys_sel    3
//        0004100-00041FF      VDP registers         o_vdp_sel    7
//        0004200-00043FF      palette               o_pal_sel    7
//        2000000-23FFFFF      cartridge             o_cart_req   8
//        4000000-401FFFF      frame buffer          o_fb_sel     7 read, 3 write
//        4020000-403FFFF      overwrite image       o_fb_sel, o_fb_over
//        6000000-603FFFF      SDRAM                 o_ram_req    see s32x_sdram
//        elsewhere            nothing: reads ones, ignores writes
//
//      The clocks are SH-2 clocks: two and the manual's lowest number of wait states.
//      They are the least a cycle takes; a device that is not ready makes it longer.
//      Everything but the SDRAM is 16 bits wide, so a longword is two cycles, the high
//      word first, and a line fill eight.
//
//      Clock enable: o_ce is high on 3 of every 7 master clocks, 2, 2 and 3 apart (decision
//      D4), which makes the SH-2s' 23.01 MHz. What goes into an SH-2 changes only after
//      such a clock, so those paths have two master clocks; so have the paths out of them
//      (s32x_bus).
//
//      Boot ROMs: each SH-2 finds its own at address 0, the master 2 KB and the slave
//      1 KB, repeating up to H'3FFF. They start with our own programs (sw/boot, built into
//      s32x_boot_rom.svh); the i_boot_wr port replaces them, for a dump of the originals.
//      Load while i_res_n is 0.
//
//      Word port: a read is a select with o_dev_rd held until i_dev_ready, a write one
//      clock of o_dev_wr when i_dev_ready is high. The cartridge has its own request with
//      the same address and data lines.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module s32x_sh2
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock, 53.693175 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_res_n,              // $A15100 D1: the SH-2s run
    output logic          o_ce,                 // SH-2 clock enable
    //------------------------------------------//---------------------------------------
    // Interrupts and DMA requests              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 3:0]   i_irl [2],            // Level for the master, the slave
    input  wire  [ 1:0]   i_dreq,               // DREQ1 (PWM), DREQ0 (FIFO): rising edges
    //------------------------------------------//---------------------------------------
    // Boot ROM loading                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_boot_wr,            // Write a word
    input  wire  [11:1]   i_boot_adr,           // A11: 0 the master's 2 KB, 1 the slave's 1 KB
    input  wire  [15:0]   i_boot_dat,
    //------------------------------------------//---------------------------------------
    // SDRAM (s32x_sdram)                       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_ram_req,
    output logic [17:2]   o_ram_adr,
    output logic          o_ram_we,
    output logic [ 3:0]   o_ram_be,
    output logic [31:0]   o_ram_wdat,
    output logic          o_ram_burst,
    input  wire           i_ram_ready,
    input  wire  [31:0]   i_ram_rdat,
    //------------------------------------------//---------------------------------------
    // Word port                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cpu,                // Whose cycle: 0 master, 1 slave
    output logic          o_sys_sel,            // System registers, A7-A1
    output logic          o_vdp_sel,            // VDP registers, A7-A1
    output logic          o_pal_sel,            // Palette, A8-A1
    output logic          o_fb_sel,             // Frame buffer, A16-A1
    output logic          o_fb_over,            // ... through the overwrite image
    output logic          o_dev_rd,             // Read of the selected one
    output logic          o_dev_rd_end,         // Pulse: that read ends (the FIFO takes it)
    output logic          o_dev_wr,             // Write pulse to it
    output logic [21:1]   o_dev_adr,            // Word address
    output logic [ 1:0]   o_dev_be,             // Byte enables {even, odd}
    output logic [15:0]   o_dev_wdat,           // Write data
    input  wire  [15:0]   i_dev_dat,            // Its read data
    input  wire           i_dev_ready,          // Data valid, or the write can be taken
    //------------------------------------------//---------------------------------------
    // Cartridge (s32x_cart)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_cart_req,           // Request, until i_cart_ready
    output logic          o_cart_we,            // Write
    input  wire  [15:0]   i_cart_dat,
    input  wire           i_cart_ready,
    //------------------------------------------//---------------------------------------
    // Monitor                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_pc [2],             // PC of the last instruction
    output logic [ 1:0]   o_retire              // One clock per instruction
);
    `include "s32x_boot_rom.svh"

    //-----------------------------------------------------------------------------------
    // Types
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { R_BOOT, R_SYS, R_VDP, R_PAL, R_CART, R_FB, R_NONE, R_RAM } region_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 2:0]  r_div;                        // Clock enable: 0-6
    logic         r_rst_n;                      // Reset and pins of the SH-2s: staged
    logic [ 3:0]  r_irl [2];
    logic [ 1:0]  r_dreq;
    logic         r_run;                        // A word-port cycle is in progress
    region_t      r_rgn;
    logic         r_we;
    logic         r_half;                       // 0 the high word, 1 the low
    logic [ 1:0]  r_left;                       // Longwords of a line fill after this one
    logic         r_fill;
    logic [26:2]  r_adr;
    logic [ 3:0]  r_be;
    logic [31:0]  r_wdat;
    logic [15:0]  r_high;                       // The high word read
    logic [ 4:0]  r_age;                        // SH-2 clocks since the request or the last word
    logic [ 4:0]  r_due;                        // r_age at which this word may end
    logic         r_cart_got;                   // The cartridge is done with this word
    logic [15:0]  r_cart_dat;
    logic         r_boot_rdy;                   // m_boot's output is this word
    logic [15:0]  r_boot_dat;

    // Combinational signals
    logic [ 1:0]  c_req, c_we, c_burst, c_ready;
    logic [26:0]  c_adr  [2];
    logic [ 3:0]  c_be   [2];
    logic [31:0]  c_wdat [2];
    logic [31:0]  c_m_rdat;
    logic [ 1:0]  c_m_req;
    logic         c_dreq, c_dwe, c_dburst, c_dready;
    logic [26:0]  c_dadr;
    logic [ 3:0]  c_dbe;
    logic [31:0]  c_dwdat, c_drdat;
    region_t      c_rgn;
    logic [ 3:0]  c_len;                        // Clocks a word
    logic         c_rdy;                        // The device is ready
    logic         c_end;                        // This word ends
    logic         c_lw;                         // ... and the longword with it
    logic [15:0]  c_dat;                        // The word read

    //-----------------------------------------------------------------------------------
    // Clock enable, and what enters the SH-2s
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ENABLE
        if (!i_rst_n) begin
            r_div <= 3'd0;
            o_ce  <= 1'b0;
        end
        else begin
            r_div <= (r_div == 3'd6) ? 3'd0 : r_div + 3'd1;
            o_ce  <= (r_div == 3'd0) || (r_div == 3'd2) || (r_div == 3'd4);
        end
    end : ENABLE

    always_ff @(posedge i_clk) begin : STAGE
        if (!i_rst_n) begin
            r_rst_n  <= 1'b0;
            r_irl[0] <= 4'd0;
            r_irl[1] <= 4'd0;
            r_dreq   <= 2'b00;
        end
        else if (o_ce) begin
            r_rst_n  <= i_res_n;
            r_irl[0] <= i_irl[0];
            r_irl[1] <= i_irl[1];
            r_dreq   <= i_dreq;
        end
    end : STAGE

    //-----------------------------------------------------------------------------------
    // The SH-2s and their bus
    //-----------------------------------------------------------------------------------
    // The serial link (Sega's manual, SH-2 conditions 3): each TxD to the other's RxD, and
    // SCK shared. SCK is the level of whichever side drives it; both: low wins (open
    // drain, our choice); neither: high (VERIFY: a pull-up is assumed)
    wire  [1:0]   w_txd, w_sck_o, w_sck_oe;
    wire          w_sck = &(w_sck_o | ~w_sck_oe);
    /* verilator lint_off PINCONNECTEMPTY */
    hit_sh2 #( .MASTER ( 1'b1 ), .SCI ( 1'b1 ) ) u_master (
        .i_clk        ( i_clk       ), .i_ce         ( o_ce        ), .i_rst_n      ( r_rst_n  ),
        .o_bus_req    ( c_req[0]    ), .o_bus_adr    ( c_adr[0]    ), .o_bus_we     ( c_we[0]  ),
        .o_bus_be     ( c_be[0]     ), .o_bus_wdat   ( c_wdat[0]   ), .o_bus_burst  ( c_burst[0] ),
        .i_bus_ready  ( c_ready[0]  ), .i_bus_rdat   ( c_m_rdat    ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( r_irl[0]    ), .o_iack       (             ), .o_iack_lvl   (          ),
        .i_ivec_ready ( 1'b1        ), .i_ivec       ( 8'd0        ),
        .i_nmi        ( 1'b1        ), .i_fti        ( 1'b1        ), .i_dreq       ( r_dreq   ),
        .i_rxd        ( w_txd[1]    ), .i_sck        ( w_sck       ),
        .o_txd        ( w_txd[0]    ), .o_sck        ( w_sck_o[0]  ), .o_sck_oe     ( w_sck_oe[0] ),
        .o_pc         ( o_pc[0]     ), .o_retire     ( o_retire[0] )
    );
    hit_sh2 #( .MASTER ( 1'b0 ), .SCI ( 1'b1 ) ) u_slave (
        .i_clk        ( i_clk       ), .i_ce         ( o_ce        ), .i_rst_n      ( r_rst_n  ),
        .o_bus_req    ( c_req[1]    ), .o_bus_adr    ( c_adr[1]    ), .o_bus_we     ( c_we[1]  ),
        .o_bus_be     ( c_be[1]     ), .o_bus_wdat   ( c_wdat[1]   ), .o_bus_burst  ( c_burst[1] ),
        .i_bus_ready  ( c_ready[1]  ), .i_bus_rdat   ( c_m_rdat    ), .i_bus_rdat_mate ( 32'd0 ),
        .i_irl        ( r_irl[1]    ), .o_iack       (             ), .o_iack_lvl   (          ),
        .i_ivec_ready ( 1'b1        ), .i_ivec       ( 8'd0        ),
        .i_nmi        ( 1'b1        ), .i_fti        ( 1'b1        ), .i_dreq       ( r_dreq   ),
        .i_rxd        ( w_txd[0]    ), .i_sck        ( w_sck       ),
        .o_txd        ( w_txd[1]    ), .o_sck        ( w_sck_o[1]  ), .o_sck_oe     ( w_sck_oe[1] ),
        .o_pc         ( o_pc[1]     ), .o_retire     ( o_retire[1] )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign c_m_req = c_req & {2{r_rst_n}};
    s32x_bus u_bus (
        .i_clk     ( i_clk    ), .i_ce     ( o_ce     ), .i_rst_n   ( i_rst_n  ),
        .i_m_req   ( c_m_req  ), .i_m_adr  ( c_adr    ), .i_m_we    ( c_we     ),
        .i_m_be    ( c_be     ), .i_m_wdat ( c_wdat   ), .i_m_burst ( c_burst  ),
        .o_m_ready ( c_ready  ), .o_m_rdat ( c_m_rdat ),
        .o_req     ( c_dreq   ), .o_owner  ( o_cpu    ), .o_adr     ( c_dadr   ),
        .o_we      ( c_dwe    ), .o_be     ( c_dbe    ), .o_wdat    ( c_dwdat  ),
        .o_burst   ( c_dburst ), .i_ready  ( c_dready ), .i_rdat    ( c_drdat  )
    );

    //-----------------------------------------------------------------------------------
    // Address map
    //-----------------------------------------------------------------------------------
    always_comb begin : DECODE
        c_rgn = R_NONE;
        c_len = 4'd3;
        case (c_dadr[26:25])
            2'b00: if (c_dadr[24:15] == 10'd0) begin
                if (!c_dadr[14])
                    c_rgn = R_BOOT;
                else if (c_dadr[13:10] == 4'd0)
                    case (c_dadr[9:8])
                        2'b00:   c_rgn = R_SYS;
                        2'b01:   begin c_rgn = R_VDP; c_len = 4'd7; end
                        default: begin c_rgn = R_PAL; c_len = 4'd7; end
                    endcase
            end
            2'b01: if (c_dadr[24:22] == 3'd0) begin
                c_rgn = R_CART;
                c_len = 4'd8;
            end
            2'b10: if (c_dadr[24:18] == 7'd0) begin
                c_rgn = R_FB;
                if (!c_dwe) c_len = 4'd7;
            end
            2'b11: if (c_dadr[24:18] == 7'd0) c_rgn = R_RAM;
        endcase
    end : DECODE

    assign o_ram_req   = c_dreq && (c_rgn == R_RAM);
    assign o_ram_adr   = c_dadr[17:2];
    assign o_ram_we    = c_dwe;
    assign o_ram_be    = c_dbe;
    assign o_ram_wdat  = c_dwdat;
    assign o_ram_burst = c_dburst;

    //-----------------------------------------------------------------------------------
    // Word port: each longword as one or two words, no word sooner than its clocks allow
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SEQUENCE
        logic [1:0] w;
        if (!i_rst_n) begin
            r_run <= 1'b0;
            r_age <= 5'd0;
        end
        else if (!c_dreq) begin
            r_run <= 1'b0;
            r_age <= 5'd0;
        end
        else begin
            if (o_ce && (r_age != 5'd31)) r_age <= r_age + 5'd1;
            if (!r_run && (c_rgn != R_RAM)) begin
                r_run  <= 1'b1;
                r_rgn  <= c_rgn;
                r_we   <= c_dwe;
                r_adr  <= c_dadr[26:2];
                r_be   <= c_dbe;
                r_wdat <= c_dwdat;
                r_fill <= c_dburst;
                r_left <= {2{c_dburst}};
                r_half <= (c_dbe[3:2] == 2'b00);
                r_due  <= {1'b0, c_len} - 5'd2;
            end
            else if (r_run && c_end) begin
                r_high <= c_dat;
                r_half <= !r_half;
                r_age  <= {4'd0, o_ce};
                r_due  <= {1'b0, c_len};
                if (c_lw) begin                 // The next of a fill, from its high word
                    w      = r_adr[3:2] + 2'd1;
                    r_adr  <= {r_adr[26:4], w};
                    r_left <= r_left - 2'd1;
                    r_half <= 1'b0;
                    if (!r_fill || (r_left == 2'd0)) r_run <= 1'b0;
                end
            end
        end
    end : SEQUENCE

    assign c_lw  = r_half || (r_be[1:0] == 2'b00);
    assign c_end = r_run && c_dreq && c_rdy && (r_age >= r_due);

    always_comb begin : READY
        case (r_rgn)
            R_BOOT:  begin c_rdy = r_boot_rdy;   c_dat = r_boot_dat; end
            R_CART:  begin c_rdy = r_cart_got;   c_dat = r_cart_dat; end
            R_NONE:  begin c_rdy = 1'b1;         c_dat = 16'hFFFF;   end
            default: begin c_rdy = i_dev_ready;  c_dat = i_dev_dat;  end
        endcase
    end : READY

    assign c_dready = (c_rgn == R_RAM) ? i_ram_ready : (c_end && c_lw);
    assign c_drdat  = (c_rgn == R_RAM) ? i_ram_rdat  : {r_half ? r_high : c_dat, c_dat};

    assign o_sys_sel  = r_run && (r_rgn == R_SYS);
    assign o_vdp_sel  = r_run && (r_rgn == R_VDP);
    assign o_pal_sel  = r_run && (r_rgn == R_PAL);
    assign o_fb_sel   = r_run && (r_rgn == R_FB);
    assign o_fb_over  = r_adr[17];
    assign o_dev_rd   = (o_sys_sel || o_vdp_sel || o_pal_sel || o_fb_sel) && !r_we;
    assign o_dev_rd_end = o_dev_rd && c_end;
    assign o_dev_wr   = (o_sys_sel || o_vdp_sel || o_pal_sel || o_fb_sel) && r_we && c_end;
    assign o_dev_adr  = {r_adr[21:2], r_half};
    assign o_dev_be   = r_half ? r_be[1:0] : r_be[3:2];
    assign o_dev_wdat = r_half ? r_wdat[15:0] : r_wdat[31:16];
    assign o_cart_req = r_run && c_dreq && (r_rgn == R_CART) && !r_cart_got;
    assign o_cart_we  = r_we;

    // The cartridge is asked at once and its answer kept, so that it is free again early.
    always_ff @(posedge i_clk) begin : CARTRIDGE
        if (!i_rst_n || !r_run || c_end)
            r_cart_got <= 1'b0;
        else if (o_cart_req && i_cart_ready)
            r_cart_got <= 1'b1;
        if (o_cart_req && i_cart_ready) r_cart_dat <= i_cart_dat;
    end : CARTRIDGE

    //-----------------------------------------------------------------------------------
    // Boot ROMs
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [15:0] m_boot [0:2047];
    logic [10:0]  c_boot_adr;                   // The slave's half repeats its 1 KB

    initial begin : BOOT_INIT
        for (int i = 0; i < 2048; i++) m_boot[i] = 16'h0000;
        for (int i = 0; i < BOOT_M_WORDS; i++) m_boot[i]        = BOOT_M[16*(BOOT_M_WORDS - 1 - i) +: 16];
        for (int i = 0; i < BOOT_S_WORDS; i++) m_boot[1024 + i] = BOOT_S[16*(BOOT_S_WORDS - 1 - i) +: 16];
    end : BOOT_INIT

    // The first word is read in the request's first clock, from the SH-2's own address.
    assign c_boot_adr = i_boot_wr ? i_boot_adr :
                        r_run     ? {o_cpu, r_adr[10] && !o_cpu, r_adr[9:2], r_half} :
                                    {o_cpu, c_dadr[10] && !o_cpu, c_dadr[9:2], c_dbe[3:2] == 2'b00};

    // Plain always: the initial block also writes the array. It is read only with c_dreq:
    // before that the SH-2's address may still settle, and a block RAM that reads at an
    // address that misses its setup time can lose its contents.
    always @(posedge i_clk) begin : BOOT
        if (i_boot_wr) m_boot[c_boot_adr] <= i_boot_dat;
        if (c_dreq || i_boot_wr) r_boot_dat <= m_boot[c_boot_adr];
        r_boot_rdy <= c_dreq && !c_end && !i_boot_wr;
    end : BOOT

    wire unused = &{1'b0, c_dadr[1:0], i_boot_adr};

endmodule : s32x_sh2
`default_nettype wire
