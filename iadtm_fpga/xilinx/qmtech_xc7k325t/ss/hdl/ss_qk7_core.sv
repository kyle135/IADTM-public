//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_core.sv
//  Module:      ss_qk7_core
//  Description:
//      The Saturn inside its board's clock and memory port (Saturn Gate 3 step 4,
//      iadtm_ip/units/consoles/ss/doc/SS_GATE3.md; on the ZedBoard until 2026-12-27, as
//      ss_zed_core): the ss top, its C-bus memories in the DDR3 through ss_ddr (an AXI3
//      master for the memory port's port 0), and the clock enables, all
//      on one fabric clock of FAB_HZ (57.23 MHz on the board; decision D7).
//
//      Clock enables, from phase accumulators (32 bits; a carry is one enable), but
//      i_ce_scsp:
//        i_ce_sys   the SH-2s, SCU and VDP1. With o_clk352 every other fabric clock
//                   (28.62 MHz for the console's 28.6364, -0.07 %); without it 427
//                   in every 910 clocks, 26.855 MHz (26.8465, +0.03 %), so that a line
//                   is 3,640 clocks in both: 1,820 of 352 dots' four enables, 1,708 of
//                   320's. DVI needs a steady line. Never on two clocks in a row, also across a CKCHG, as
//                   D7's two-clock paths need.
//        i_ce_dot   every fourth i_ce_sys: the VDP2's dot clock (6.71 or 7.16 MHz)
//        i_ce_scsp  512 in every SCSP_FRAME (1298) clocks, evenly: 22.574 MHz for the
//                   console's 22.5792 (-0.016 %), a sample (44.093 kHz) every 1298 clocks,
//                   the I2S frame (Gate 7 step 6); i_ce_68k with it (a bus state
//                   each, two a 68000 clock)
//        i_ce_smpc  4 MHz
//
//      The DDR (BASE, then as ss_ddr lays it out): BIOS at BASE, WRAM-L +1 MB, WRAM-H
//      +2 MB, backup RAM +3 MB, sound RAM +4 MB (512 KB), VDP1's VRAM and framebuffers
//      +5 MB (1 MB). ss_ddr has the C-bus (through ss_ddr_arb); VDP1 has an AXI master
//      of its own, ss_v1_axi (o_h1_*, for port 1; Gate 6 step 2), and so has sound
//      RAM, ss_smem_axi with its cache (o_h2_*, for port 2; Gate 7 step 6). The
//      cartridge is ss_cart (Gate 12), its RAM at +6 MB (4 MB); the CD block's processor and sector
//      buffer are outside (o_cdb_*, i_cdb_*). The SCSP's samples leave as o_snd_l / o_snd_r
//      (the top sends them to the DAC).
//
//      The picture leaves line-doubled through ss_vga_doubler. o_crc is the CRC-32 (as zlib's)
//      of every dot of the last whole frame, red, green, blue, 8 bits each, left to
//      right and top to bottom: the same number as that of the reference model's picture.
//      o_frames counts the frames.
//
//      The pads (Saturn Gate 9 step 3, doc/SS_GATE9.md): two USB controllers in
//      zedboard_usb_pad's order (i_usb_p1, i_usb_p2: {Start, Select, R, L, X, Y, A, B,
//      Right, Left, Down, Up}, pressed = 1) become two Saturn pads on ports 1 and 2, laid
//      out as on the Mega Drive (decision 1): Y = A, B = B, A = C, L = X, X = Y, R = Z,
//      Start = Start; with Select held, L and R are the Saturn's L and R instead of X and
//      Z. i_usb_on says which ports have a controller.
//  Date:        2026-12-27 (the XC7K325T board: steady lines, 8 bits a colour)
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_core
#(  parameter logic [31:0] BASE        = 32'h0200_0000,
    parameter int          SYS320_NUM  = 427,              // i_ce_sys in the 320 mode: this
    parameter int          SYS320_DEN  = 910,              // many in this many clocks
    parameter int          SCSP_FRAME  = 1298,             // Clocks a sample: 512 i_ce_scsp
    parameter logic [31:0] INC_SMPC    = 32'd300175736,    // 4 MHz / FAB_HZ x 2^32
    parameter int          SMPC_LONG_CLOCKS = 400_000,
    parameter int          CD_PERIOD        = 66_667,
    parameter int          CD_CMD_CLOCKS    = 200,
    parameter bit          CD_FIRMWARE      = 1'b0         // The CD block is ss_qk7_cdcpu; else
                                                           // ss_cdblock's drive without a disc
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock (FAB_HZ = 57.2327 MHz)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Controls and status                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [11:0]   i_usb_p1,             // Player 1's controller (zedboard_usb_pad)
    input  wire  [11:0]   i_usb_p2,             // Player 2's
    input  wire  [3:0]    i_area,               // The console's area: 1 Japan, 2 Asia NTSC, 4 North America
    input  wire  [1:0]    i_cart_kind,          // The cartridge: 0 none, 1 RAM 1 MB, 2 RAM 4 MB
    input  wire  [1:0]    i_usb_on,             // A controller for port 1, port 2
    input  wire           i_reset_btn,          // The console's reset button
    output logic          o_ddr_err,            // Either AXI master: error or timeout
    output logic          o_clk352,             // The system clock's mode
    output logic [31:0]   o_m_pc,               // Master SH-2's last retired PC
    output logic [31:0]   o_s_pc,               // Slave SH-2's last retired PC
    output logic [1:0]    o_bus_owner,          // C-bus owner (0 DMA, 1 master, 2 slave)
    output logic [31:0]   o_ce_count,           // i_ce_sys since reset (for a rate check)
    output logic [31:0]   o_crc,                // The last frame's CRC-32
    output logic [31:0]   o_frames,             // Frames since reset
    //------------------------------------------//---------------------------------------
    // Backup RAM's second port (ss_backup)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [13:0]   i_bk_adr,             // Word address
    input  wire           i_bk_we,              // Write
    input  wire  [15:0]   i_bk_wdat,            // Write data
    output logic [15:0]   o_bk_rdat,            // Read data, one clock after i_bk_adr
    output logic          o_bk_dirty,           // The console wrote it
    input  wire           i_bk_clean,           // Clear o_bk_dirty
    //------------------------------------------//---------------------------------------
    // VGA                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [23:0]   o_vga_rgb,            // {R, G, B}
    output logic          o_vga_de,             // The picture's dots, four clocks each, or
    output logic          o_vga_wide,           // two: 640 or 704 dots
    output logic          o_vga_hs,             // Active low
    output logic          o_vga_vs,             // Active low
    //------------------------------------------//---------------------------------------
    // Sound                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]   o_snd_l,              // The SCSP's samples, one each SCSP_FRAME
    output logic [15:0]   o_snd_r,              // clocks
    output logic          o_smp_ce,             // One each sample
    input  wire           i_cdda_ce,            // CD audio: one sample (ss_qk7_cdcpu)
    input  wire  [15:0]   i_cdda_l,
    input  wire  [15:0]   i_cdda_r,
    //------------------------------------------//---------------------------------------
    // The CD block's firmware (ss_cdblock)     // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_cdb_on,             // 0: reset
    output wire           o_cdb_cmd,
    output wire  [63:0]   o_cdb_cr,
    input  wire           i_cdb_set,
    input  wire           i_cdb_resp,
    input  wire           i_cdb_peri,
    input  wire  [63:0]   i_cdb_cr,
    input  wire  [15:0]   i_cdb_hirq,
    input  wire           i_cdb_rd_more,
    input  wire           i_cdb_rd_valid,
    input  wire  [15:0]   i_cdb_rd_data,
    output wire           o_cdb_rd_take,
    output wire           o_cdb_wr_valid,
    output wire  [15:0]   o_cdb_wr_data,
    input  wire           i_cdb_wr_ready,
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits (to port 0)         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arsize,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output logic [1:0]    o_awsize,
    output logic [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready,
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits, VDP1's (to port 1)
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_h1_araddr,
    output logic [5:0]    o_h1_arid,
    output logic [3:0]    o_h1_arlen,
    output logic [1:0]    o_h1_arsize,
    output logic [1:0]    o_h1_arburst,
    output logic          o_h1_arvalid,
    input  wire           i_h1_arready,
    input  wire  [63:0]   i_h1_rdata,
    input  wire  [5:0]    i_h1_rid,
    input  wire  [1:0]    i_h1_rresp,
    input  wire           i_h1_rlast,
    input  wire           i_h1_rvalid,
    output logic          o_h1_rready,
    output logic [31:0]   o_h1_awaddr,
    output logic [5:0]    o_h1_awid,
    output logic [3:0]    o_h1_awlen,
    output logic [1:0]    o_h1_awsize,
    output logic [1:0]    o_h1_awburst,
    output logic          o_h1_awvalid,
    input  wire           i_h1_awready,
    output logic [63:0]   o_h1_wdata,
    output logic [5:0]    o_h1_wid,
    output logic [7:0]    o_h1_wstrb,
    output logic          o_h1_wlast,
    output logic          o_h1_wvalid,
    input  wire           i_h1_wready,
    input  wire  [5:0]    i_h1_bid,
    input  wire  [1:0]    i_h1_bresp,
    input  wire           i_h1_bvalid,
    output logic          o_h1_bready,
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits, sound RAM's (to port 2)
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_h2_araddr,
    output logic [5:0]    o_h2_arid,
    output logic [3:0]    o_h2_arlen,
    output logic [1:0]    o_h2_arsize,
    output logic [1:0]    o_h2_arburst,
    output logic          o_h2_arvalid,
    input  wire           i_h2_arready,
    input  wire  [63:0]   i_h2_rdata,
    input  wire  [5:0]    i_h2_rid,
    input  wire  [1:0]    i_h2_rresp,
    input  wire           i_h2_rlast,
    input  wire           i_h2_rvalid,
    output logic          o_h2_rready,
    output logic [31:0]   o_h2_awaddr,
    output logic [5:0]    o_h2_awid,
    output logic [3:0]    o_h2_awlen,
    output logic [1:0]    o_h2_awsize,
    output logic [1:0]    o_h2_awburst,
    output logic          o_h2_awvalid,
    input  wire           i_h2_awready,
    output logic [63:0]   o_h2_wdata,
    output logic [5:0]    o_h2_wid,
    output logic [7:0]    o_h2_wstrb,
    output logic          o_h2_wlast,
    output logic          o_h2_wvalid,
    input  wire           i_h2_wready,
    input  wire  [5:0]    i_h2_bid,
    input  wire  [1:0]    i_h2_bresp,
    input  wire           i_h2_bvalid,
    output logic          o_h2_bready
);
    //-----------------------------------------------------------------------------------
    // Clock enables
    //-----------------------------------------------------------------------------------
    localparam int YAW = $clog2(SYS320_DEN), YAW1 = YAW + 1;
    logic [YAW-1:0] r_acc_sys;
    logic [31:0] r_acc_smpc;
    localparam int SAW = $clog2(SCSP_FRAME), SAW1 = SAW + 1;
    logic [SAW-1:0] r_acc_scsp;
    logic        r_ce_sys, r_ce_dot, r_ce_scsp, r_ce_68k, r_ce_smpc;
    logic [1:0]  r_dot_ph;

    wire  [YAW:0] w_sys = {1'b0, r_acc_sys} + YAW1'(SYS320_NUM);
    wire         w_sys_320 = w_sys >= YAW1'(SYS320_DEN);
    // i_ce_scsp: 512 in every SCSP_FRAME clocks, evenly (the codec's frame, so the two
    // keep step and no sample is dropped or repeated)
    wire  [SAW:0] w_scsp = {1'b0, r_acc_scsp} + SAW1'(512);
    wire         w_scsp_ce = w_scsp >= SAW1'(SCSP_FRAME);
    wire  [32:0] w_smpc = {1'b0, r_acc_smpc} + {1'b0, INC_SMPC};
    wire         w_sys_ce = !r_ce_sys && (o_clk352 || w_sys_320);   // 352: every other clock

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_acc_sys <= '0; r_acc_scsp <= '0; r_acc_smpc <= '0;
            r_ce_sys <= 1'b0; r_ce_dot <= 1'b0; r_ce_scsp <= 1'b0; r_ce_68k <= 1'b0;
            r_ce_smpc <= 1'b0; r_dot_ph <= '0; o_ce_count <= '0;
        end else begin
            r_acc_sys  <= w_sys_320 ? YAW'(w_sys - YAW1'(SYS320_DEN)) : YAW'(w_sys);
            r_acc_scsp <= w_scsp_ce ? SAW'(w_scsp - SAW1'(SCSP_FRAME)) : SAW'(w_scsp);
            r_acc_smpc <= w_smpc[31:0];
            r_ce_sys   <= w_sys_ce;
            r_ce_dot   <= w_sys_ce && r_dot_ph == 2'd3;
            if (w_sys_ce) r_dot_ph <= r_dot_ph + 2'd1;
            if (r_ce_sys) o_ce_count <= o_ce_count + 32'd1;
            r_ce_scsp  <= w_scsp_ce;
            r_ce_68k   <= w_scsp_ce;          // one bus state; the CPU clock is two
            r_ce_smpc  <= w_smpc[32];
        end
    end

    //-----------------------------------------------------------------------------------
    // The Saturn
    //-----------------------------------------------------------------------------------
    logic        v1_req, v1_we, v1_gnt, v1_rvalid, v1_rlast;
    logic [19:3] v1_adr;
    logic [3:0]  v1_len;
    logic [63:0] v1_wdat, v1_rdat;
    logic [7:0]  v1_wstrb;
    logic        cmem_req, cmem_we, cmem_burst, cmem_ready;
    logic [4:0]  cmem_rgn;
    logic [19:0] cmem_ofs;
    logic [3:0]  cmem_be;
    logic [31:0] cmem_wdat, cmem_rdat;
    logic        cart_req, cart_we, s_req, s_we;
    logic        pix_ce, hs, vs, de;
    logic [4:0]  cart_rgn;
    logic [24:0] cart_ofs;
    logic [3:0]  cart_be;
    logic [31:0] cart_wdat, cart_rdat;
    logic        cart_ready;
    logic        m_req, m_we;                   // ss_cart's RAM, in the DDR
    logic [4:0]  m_rgn;
    logic [19:0] m_ofs;
    logic [3:0]  m_be;
    logic [31:0] m_wdat;
    logic [18:0] s_adr;
    logic [1:0]  s_be;
    logic [15:0] s_wdat;
    logic        s_ready, v1_err, ddr_err, s_err;
    logic [15:0] s_rdat;
    // ss_ddr's port, from ss_ddr_arb
    logic        d_req, d_we, d_burst, d_ready;
    logic [4:0]  d_rgn;
    logic [19:0] d_ofs;
    logic [3:0]  d_be;
    logic [31:0] d_wdat, d_rdat;
    logic [7:0]  r, g, b;

    //-----------------------------------------------------------------------------------
    // The pads: a USB controller as a Saturn pad (ss.sv's i_pad order)
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] f_pad(input logic [11:0] u, input logic on);
        logic sel;
        sel = u[10];
        //      Right Left  Down  Up    Start  A     C     B
        f_pad = {u[3], u[2], u[1], u[0], u[11], u[6], u[5], u[4],
        //       R            X             Y     Z             L
                 sel && u[9], !sel && u[8], u[7], !sel && u[9], sel && u[8], 2'b00, on};
    endfunction
    logic [15:0] r_pad1, r_pad2;
    always_ff @(posedge i_clk) begin
        r_pad1 <= f_pad(i_usb_p1, i_usb_on[0]);
        r_pad2 <= f_pad(i_usb_p2, i_usb_on[1]);
    end

    ss #(.SMPC_LONG_CLOCKS(SMPC_LONG_CLOCKS), .CD_PERIOD(CD_PERIOD),
         .CD_CMD_CLOCKS(CD_CMD_CLOCKS), .CD_FIRMWARE(CD_FIRMWARE)) u_ss (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_ce_sys(r_ce_sys), .i_ce_dot(r_ce_dot),
        .i_ce_scsp(r_ce_scsp), .i_ce_68k(r_ce_68k), .i_ce_smpc(r_ce_smpc),
        .o_clk352(o_clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat),
        .o_cmem_burst(cmem_burst), .i_cmem_ready(cmem_ready), .i_cmem_rdat(cmem_rdat),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_ready), .i_cart_rdat(cart_rdat),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_ready), .i_smem_rdat(s_rdat),
        .i_cdda_ce(i_cdda_ce), .i_cdda_l(i_cdda_l), .i_cdda_r(i_cdda_r),
        .o_cdb_on(o_cdb_on), .o_cdb_cmd(o_cdb_cmd), .o_cdb_cr(o_cdb_cr), .i_cdb_set(i_cdb_set),
        .i_cdb_resp(i_cdb_resp), .i_cdb_peri(i_cdb_peri), .i_cdb_cr(i_cdb_cr), .i_cdb_hirq(i_cdb_hirq),
        .i_cdb_rd_more(i_cdb_rd_more), .i_cdb_rd_valid(i_cdb_rd_valid), .i_cdb_rd_data(i_cdb_rd_data),
        .o_cdb_rd_take(o_cdb_rd_take), .o_cdb_wr_valid(o_cdb_wr_valid), .o_cdb_wr_data(o_cdb_wr_data),
        .i_cdb_wr_ready(i_cdb_wr_ready),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de),
        .o_smp_ce(o_smp_ce), .o_snd_l(o_snd_l), .o_snd_r(o_snd_r),
        .i_pad1(r_pad1), .i_pad2(r_pad2), .i_reset_btn(i_reset_btn), .i_area(i_area),
        .o_m_pc(o_m_pc), .o_s_pc(o_s_pc), .o_bus_owner(o_bus_owner));

    //-----------------------------------------------------------------------------------
    // The picture: VGA, and each frame's CRC-32, a byte a clock
    //-----------------------------------------------------------------------------------
    ss_vga_doubler u_vga (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_pix_ce(pix_ce),
        .i_rgb({r, g, b}), .i_hs(hs), .i_vs(vs), .i_de(de),
        .o_rgb(o_vga_rgb), .o_de(o_vga_de), .o_wide(o_vga_wide), .o_hs(o_vga_hs), .o_vs(o_vga_vs));

    function automatic logic [31:0] crc8(input logic [31:0] c, input logic [7:0] d);
        crc8 = c ^ {24'd0, d};
        for (int k = 0; k < 8; k++)
            crc8 = {1'b0, crc8[31:1]} ^ (crc8[0] ? 32'hEDB8_8320 : 32'd0);
    endfunction

    logic [31:0] r_crc;
    logic [1:0]  r_crc_n;                       // bytes still to do
    logic [15:0] r_crc_gb;
    logic        r_vs;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_crc <= '1; r_crc_n <= '0; r_vs <= 1'b0; o_crc <= '0; o_frames <= '0;
        end else begin
            if (pix_ce && de) begin
                r_crc    <= crc8(r_crc, r);
                r_crc_gb <= {g, b};
                r_crc_n  <= 2'd2;
            end else if (r_crc_n != 2'd0) begin
                r_crc    <= crc8(r_crc, r_crc_gb[15:8]);
                r_crc_gb <= {r_crc_gb[7:0], 8'd0};
                r_crc_n  <= r_crc_n - 2'd1;
            end
            if (pix_ce) begin
                r_vs <= vs;
                if (vs && !r_vs) begin          // in V-blank, long after the last dot
                    o_crc    <= ~r_crc;
                    r_crc    <= '1;
                    o_frames <= o_frames + 32'd1;
                end
            end
        end
    end

    `include "ss_defs.svh"
    // Backup RAM is in block RAM, the C-bus's other memories in the DDR
    wire         w_bk = (cmem_rgn == SS_RGN_BACKUP);
    wire         w_bk_ready, w_ddr_ready;
    wire  [31:0] w_bk_rdat, w_ddr_rdat;
    assign cmem_ready = w_bk ? w_bk_ready : w_ddr_ready && !m_req;
    assign cmem_rdat  = w_bk ? w_bk_rdat  : w_ddr_rdat;
    ss_backup u_backup (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_req(cmem_req && w_bk), .i_ofs(cmem_ofs[15:2]),
        .i_we(cmem_we), .i_be(cmem_be), .i_wdat(cmem_wdat), .o_ready(w_bk_ready), .o_rdat(w_bk_rdat),
        .i_b_adr(i_bk_adr), .i_b_we(i_bk_we), .i_b_wdat(i_bk_wdat), .o_b_rdat(o_bk_rdat),
        .o_dirty(o_bk_dirty), .i_clean(i_bk_clean));

    // The cartridge: its cycles hold the C-bus, so its RAM takes the C-bus's turn on the DDR
    ss_cart u_cart (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_kind(i_cart_kind),
        .i_req(cart_req), .i_rgn(cart_rgn), .i_ofs(cart_ofs), .i_we(cart_we), .i_be(cart_be),
        .i_wdat(cart_wdat), .o_ready(cart_ready), .o_rdat(cart_rdat),
        .o_m_req(m_req), .o_m_rgn(m_rgn), .o_m_ofs(m_ofs), .o_m_we(m_we), .o_m_be(m_be),
        .o_m_wdat(m_wdat), .i_m_ready(w_ddr_ready), .i_m_rdat(w_ddr_rdat));

    ss_ddr_arb u_arb (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_c_req((cmem_req && !w_bk) || m_req), .i_c_rgn(m_req ? m_rgn : cmem_rgn),
        .i_c_ofs(m_req ? m_ofs : cmem_ofs), .i_c_we(m_req ? m_we : cmem_we),
        .i_c_be(m_req ? m_be : cmem_be), .i_c_wdat(m_req ? m_wdat : cmem_wdat), .i_c_burst(cmem_burst && !m_req),
        .o_c_ready(w_ddr_ready), .o_c_rdat(w_ddr_rdat),
        .i_s_req(1'b0), .i_s_adr('0), .i_s_we(1'b0), .i_s_be('0),       // on HP2
        .i_s_wdat('0), .o_s_ready(), .o_s_rdat(),
        .i_v_req(1'b0), .i_v_adr('0), .i_v_we(1'b0), .i_v_be('0), .i_v_wdat('0),    // on HP1
        .o_v_ready(), .o_v_rdat(),
        .o_req(d_req), .o_rgn(d_rgn), .o_ofs(d_ofs), .o_we(d_we), .o_be(d_be),
        .o_wdat(d_wdat), .o_burst(d_burst), .i_ready(d_ready), .i_rdat(d_rdat));

    ss_ddr #(.BIOS_BASE(BASE), .WRAML_BASE(BASE + 32'h10_0000),
             .WRAMH_BASE(BASE + 32'h20_0000), .BACKUP_BASE(BASE + 32'h30_0000),
             .SND_BASE(BASE + 32'h40_0000), .VDP1_BASE(BASE + 32'h50_0000), .CART_BASE(BASE + 32'h60_0000)) u_ddr (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(ddr_err),
        .i_req(d_req), .i_rgn(d_rgn), .i_ofs(d_ofs), .i_we(d_we),
        .i_be(d_be), .i_wdat(d_wdat), .i_burst(d_burst), .o_ready(d_ready),
        .o_rdat(d_rdat),
        .o_araddr(o_araddr), .o_arid(o_arid), .o_arlen(o_arlen), .o_arsize(o_arsize),
        .o_arburst(o_arburst), .o_arvalid(o_arvalid), .i_arready(i_arready),
        .i_rdata(i_rdata), .i_rid(i_rid), .i_rresp(i_rresp), .i_rlast(i_rlast),
        .i_rvalid(i_rvalid), .o_rready(o_rready), .o_awaddr(o_awaddr), .o_awid(o_awid),
        .o_awlen(o_awlen), .o_awsize(o_awsize), .o_awburst(o_awburst),
        .o_awvalid(o_awvalid), .i_awready(i_awready), .o_wdata(o_wdata), .o_wid(o_wid),
        .o_wstrb(o_wstrb), .o_wlast(o_wlast), .o_wvalid(o_wvalid), .i_wready(i_wready),
        .i_bid(i_bid), .i_bresp(i_bresp), .i_bvalid(i_bvalid), .o_bready(o_bready));

    // VDP1's VRAM and framebuffers, on the DDR's second port
    ss_v1_axi #(.BASE(BASE + 32'h50_0000)) u_v1_axi (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(v1_err),
        .i_req(v1_req), .i_we(v1_we), .i_adr(v1_adr), .i_len(v1_len), .i_wdat(v1_wdat),
        .i_wstrb(v1_wstrb), .o_gnt(v1_gnt), .o_rvalid(v1_rvalid), .o_rlast(v1_rlast),
        .o_rdat(v1_rdat),
        .o_araddr(o_h1_araddr), .o_arid(o_h1_arid), .o_arlen(o_h1_arlen), .o_arsize(o_h1_arsize),
        .o_arburst(o_h1_arburst), .o_arvalid(o_h1_arvalid), .i_arready(i_h1_arready), .i_rdata(i_h1_rdata),
        .i_rid(i_h1_rid), .i_rresp(i_h1_rresp), .i_rlast(i_h1_rlast), .i_rvalid(i_h1_rvalid),
        .o_rready(o_h1_rready), .o_awaddr(o_h1_awaddr), .o_awid(o_h1_awid), .o_awlen(o_h1_awlen),
        .o_awsize(o_h1_awsize), .o_awburst(o_h1_awburst), .o_awvalid(o_h1_awvalid), .i_awready(i_h1_awready),
        .o_wdata(o_h1_wdata), .o_wid(o_h1_wid), .o_wstrb(o_h1_wstrb), .o_wlast(o_h1_wlast),
        .o_wvalid(o_h1_wvalid), .i_wready(i_h1_wready), .i_bid(i_h1_bid), .i_bresp(i_h1_bresp),
        .i_bvalid(i_h1_bvalid), .o_bready(o_h1_bready));

    // Sound RAM, through a cache, on the DDR's third port (Gate 7 step 6)
    ss_smem_axi #(.BASE(BASE + 32'h40_0000)) u_smem (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .o_err(s_err),
        .i_req(s_req), .i_adr(s_adr), .i_we(s_we), .i_be(s_be), .i_wdat(s_wdat),
        .o_ready(s_ready), .o_rdat(s_rdat),
        .o_araddr(o_h2_araddr), .o_arid(o_h2_arid), .o_arlen(o_h2_arlen), .o_arsize(o_h2_arsize),
        .o_arburst(o_h2_arburst), .o_arvalid(o_h2_arvalid), .i_arready(i_h2_arready), .i_rdata(i_h2_rdata),
        .i_rid(i_h2_rid), .i_rresp(i_h2_rresp), .i_rlast(i_h2_rlast), .i_rvalid(i_h2_rvalid),
        .o_rready(o_h2_rready), .o_awaddr(o_h2_awaddr), .o_awid(o_h2_awid), .o_awlen(o_h2_awlen),
        .o_awsize(o_h2_awsize), .o_awburst(o_h2_awburst), .o_awvalid(o_h2_awvalid), .i_awready(i_h2_awready),
        .o_wdata(o_h2_wdata), .o_wid(o_h2_wid), .o_wstrb(o_h2_wstrb), .o_wlast(o_h2_wlast),
        .o_wvalid(o_h2_wvalid), .i_wready(i_h2_wready), .i_bid(i_h2_bid), .i_bresp(i_h2_bresp),
        .i_bvalid(i_h2_bvalid), .o_bready(o_h2_bready));

    assign o_ddr_err = ddr_err || v1_err || s_err;

endmodule
`default_nettype wire
