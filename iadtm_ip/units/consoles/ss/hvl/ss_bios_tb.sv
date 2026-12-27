//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_bios_tb.sv
//  Module:      ss_bios_tb
//  Description:
//      Saturn Gate 3 step 5 (doc/SS_GATE3.md): the whole ss top running a real BIOS.
//      +BIOS=<file> is the user's dump (512 KB, raw, big-endian as dumped); it is read
//      from where it is and never kept. The C-bus memories are ss_ddr and
//      ss_axi_ddr_model (the PS DDR through HP0, +DDR_RLAT etc. as in ss_dual_tb), and the
//      clock enables run at the ZedBoard's rates (ss_zed_core's, until 2026-12-27): one fabric clock of
//      57.23 MHz, i_ce_sys at 26.8465 MHz (28.6364 MHz once the BIOS selects the 352
//      mode), the dot clock a quarter of it, the SCSP at 22.5792 MHz, the SMPC at 4 MHz.
//      VDP1's VRAM and framebuffers are behind ss_v1_axi in a DDR model of their own (the
//      ZedBoard's HP1 port). Sound RAM is in the same DDR model as the C-bus's, through
//      ss_ddr_arb, as on the board (ss_qk7_core). No disc, no cartridge.
//
//      The pad (Gate 9 step 2, doc/SS_GATE9.md): +PAD1=1 connects a standard pad on port 1
//      (none by default). +PRESS0= to +PRESS7=<V-blank>:<hex> set its buttons from that
//      V-blank start on, in ss.sv's i_pad order without bit 0 (H'2000 Down, H'0800 Start,
//      H'0400 A, H'0100 B; 0 releases). The INTBACKs' peripheral side is counted (PEN,
//      continue, break, time over, the peripheral parts) and the first few are logged.
//
//      The log: each SMPC command (with IREG0 and IREG1), each CD block command (CR1-CR4 when CR4
//      is written), and the first access to each device window (which CPU, its PC).
//      Every +PROGRESS clocks (default 2,000,000) the two PCs. If the run times out
//      (+TIMEOUT clocks, default 200,000,000) the last 32 C-bus cycles are printed: where
//      it stopped. +DUMP=<file> writes WRAM-H (1 MB, raw) to a file at the end.
//      +SCULOG=1 prints every SCU register access (who, its PC, the offset, the data).
//      +VDP2_VB=<n> (Gate 5 step 6) runs on past V-blank n and saves the frame VDP2 shows
//      after it, vdp2_frame.rgb (R, G, B bytes), and VDP2's state at that frame's end,
//      vdp2_state.bin, in vdp2_ref.py's form. The state is kept from the B-bus writes, not
//      read from VDP2's memories, so that a lost write shows in the comparison.
//      With it come VDP1's framebuffer on display, vdp1_fb.bin, and its TVM, vdp1_tvm.txt,
//      for the sprite layer (Gate 6 step 6), and VDP1's state when it began to draw that
//      buffer, vdp1_state.bin, in vdp1_ref.py's form: the registers and VRAM kept from the
//      B-bus writes as VDP2's are, with no clipping set and an empty framebuffer (step 7).
//
//      Named checks:
//        bios_vdp2   the master writes a VDP2 register
//        bios_menu   after that, the master takes +FRAMES (default 30) V-blank-in
//                    interrupts (vector H'40) and sends as many INTBACKs: the BIOS's
//                    menu loop, running (with no disc the BIOS starts no slave)
//        bios_slave  the SMPC starts the slave (SSHON) and the slave then fetches;
//                    required only with +SLAVE=1 (a disc boot)
//        bios_ddr    the bridge saw no AXI error, the model no protocol error or
//                    address out of range
//        bios_vdp2_frame  the frame and the state were saved (+VDP2_VB)
//        bios_snd    sound RAM cycles reached the DDR, and the model's sound RAM
//                    holds what the BIOS's test wrote (not all zero)
//        bios_68k    (a log, not a check; Gate 7 step 1) the 68000's bus cycles, its
//                    reads and writes of the registers, and the eight program
//                    addresses it fetched most: where the BIOS's sound driver waits
//      The run passes when bios_vdp2 and bios_menu (and bios_slave with +SLAVE=1) have
//      happened, and bios_ddr holds.
//  Date:        2026-12-23 (Gate 9 step 2: the pad; Gate 7 step 1: the 68000's log)
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_bios_tb;
`include "ss_defs.svh"

    logic clk = 1'b0, rst_n = 1'b0;
    always #8.737 clk = ~clk;                   // 57.23 MHz

    int unsigned timeout = 200_000_000, progress = 2_000_000, trace = 0;
    int unsigned frames = 30, need_slave = 0, vdp2_vb = 0;
    logic vs_saved = 1'b0;                      // +VDP2_VB: the frame and state are written
    string bios_file = "", dump_file = "";

    //-----------------------------------------------------------------------------------
    // Clock enables, as ss_zed_core made them
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] INC_SYS320 = 32'd2014666976;    // 26.8465 MHz / FAB x 2^32
    localparam logic [31:0] INC_SCSP   = 32'd1694431996;    // 22.5792 MHz
    localparam logic [31:0] INC_SMPC   = 32'd300175736;     // 4 MHz
    logic        clk352;
    logic [31:0] acc_sys = '0, acc_scsp = '0, acc_smpc = '0;
    logic        ce_sys = 1'b0, ce_dot = 1'b0, ce_scsp = 1'b0, ce_68k = 1'b0;
    logic        ce_smpc = 1'b0;
    logic [1:0]  ph_dot = '0;
    wire  [32:0] w_sys  = {1'b0, acc_sys}  + {1'b0, INC_SYS320};
    wire  [32:0] w_scsp = {1'b0, acc_scsp} + {1'b0, INC_SCSP};
    wire  [32:0] w_smpc = {1'b0, acc_smpc} + {1'b0, INC_SMPC};
    wire         w_sys_ce = !ce_sys && (clk352 || w_sys[32]);
    always @(posedge clk) begin
        acc_sys  <= w_sys[31:0];
        acc_scsp <= w_scsp[31:0];
        acc_smpc <= w_smpc[31:0];
        ce_sys   <= w_sys_ce;
        ce_dot   <= w_sys_ce && ph_dot == 2'd3;
        if (w_sys_ce) ph_dot <= ph_dot + 2'd1;
        ce_scsp  <= w_scsp[32];
        ce_68k   <= w_scsp[32];             // a 68000 bus state: 11.2896 MHz CPU
        ce_smpc  <= w_smpc[32];
    end

    //-----------------------------------------------------------------------------------
    // The Saturn, the bridge and the DDR model
    //-----------------------------------------------------------------------------------
    logic        v1_req, v1_we, v1_gnt, v1_rvalid, v1_rlast;
    logic [19:3] v1_adr;
    logic [3:0]  v1_len;
    logic [63:0] v1_wdat, v1_rdat;
    logic [7:0]  v1_wstrb;
    logic [31:0] h1_araddr;
    logic [5:0]  h1_arid;
    logic [3:0]  h1_arlen;
    logic [1:0]  h1_arsize;
    logic [1:0]  h1_arburst;
    logic        h1_arvalid;
    logic        h1_arready;
    logic [63:0] h1_rdata;
    logic [5:0]  h1_rid;
    logic [1:0]  h1_rresp;
    logic        h1_rlast;
    logic        h1_rvalid;
    logic        h1_rready;
    logic [31:0] h1_awaddr;
    logic [5:0]  h1_awid;
    logic [3:0]  h1_awlen;
    logic [1:0]  h1_awsize;
    logic [1:0]  h1_awburst;
    logic        h1_awvalid;
    logic        h1_awready;
    logic [63:0] h1_wdata;
    logic [5:0]  h1_wid;
    logic [7:0]  h1_wstrb;
    logic        h1_wlast;
    logic        h1_wvalid;
    logic        h1_wready;
    logic [5:0]  h1_bid;
    logic [1:0]  h1_bresp;
    logic        h1_bvalid;
    logic        h1_bready;
    logic        cmem_req, cmem_we, cart_req, cart_we;
    logic        s_req, s_we, cd_req, cd_we, sec_req, pix_ce, hs, vs, de, smp_ce;
    logic [4:0]  cmem_rgn, cart_rgn;
    logic [19:0] cmem_ofs;
    logic [24:0] cart_ofs;
    logic [3:0]  cmem_be, cart_be;
    logic [31:0] cmem_wdat, cart_wdat, sec_lba, m_pc, s_pc;
    logic [18:0] s_adr, cd_adr;
    logic [1:0]  s_be, cd_be, owner;
    logic [15:0] s_wdat, cd_wdat, snd_l, snd_r;
    logic [7:0]  r, g, b;
    logic        cmem_burst, cmem_ready, d_err, v1_err;
    logic [31:0] cmem_rdat;
    logic        s_ready;
    logic [15:0] s_rdat;
    // ss_ddr's port, from ss_ddr_arb
    logic        d_req, d_we, d_burst, d_ready;
    logic [4:0]  d_rgn;
    logic [19:0] d_ofs;
    logic [3:0]  d_be;
    logic [31:0] d_wdat, d_rdat;

    ss dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat),
        .o_cmem_burst(cmem_burst), .i_cmem_ready(cmem_ready), .i_cmem_rdat(cmem_rdat),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(32'hFFFF_FFFF),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_ready), .i_smem_rdat(s_rdat),
        .o_cdmem_req(cd_req), .o_cdmem_adr(cd_adr), .o_cdmem_we(cd_we),
        .o_cdmem_be(cd_be), .o_cdmem_wdat(cd_wdat), .i_cdmem_ready(cd_req),
        .i_cdmem_rdat(16'h0),
        .o_sec_req(sec_req), .o_sec_lba(sec_lba), .i_sec_ack(1'b0), .i_sec_valid(1'b0),
        .i_sec_dat(8'h0), .i_sec_done(1'b0), .i_disc_present(1'b0),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de),
        .o_smp_ce(smp_ce), .o_snd_l(snd_l), .o_snd_r(snd_r),
        .i_pad1(pad1), .i_pad2(16'h0), .i_reset_btn(1'b0),
        .o_m_pc(m_pc), .o_s_pc(s_pc), .o_bus_owner(owner));

    localparam logic [31:0] DDR_BASE = 32'h0200_0000;
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;

    ss_ddr_arb u_arb (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_c_req(cmem_req), .i_c_rgn(cmem_rgn), .i_c_ofs(cmem_ofs), .i_c_we(cmem_we),
        .i_c_be(cmem_be), .i_c_wdat(cmem_wdat), .i_c_burst(cmem_burst),
        .o_c_ready(cmem_ready), .o_c_rdat(cmem_rdat),
        .i_s_req(s_req), .i_s_adr(s_adr), .i_s_we(s_we), .i_s_be(s_be),
        .i_s_wdat(s_wdat), .o_s_ready(s_ready), .o_s_rdat(s_rdat),
        .i_v_req(1'b0), .i_v_adr('0), .i_v_we(1'b0), .i_v_be('0), .i_v_wdat('0),    // on HP1
        .o_v_ready(), .o_v_rdat(),
        .o_req(d_req), .o_rgn(d_rgn), .o_ofs(d_ofs), .o_we(d_we), .o_be(d_be),
        .o_wdat(d_wdat), .o_burst(d_burst), .i_ready(d_ready), .i_rdat(d_rdat));

    ss_ddr #(.BIOS_BASE(DDR_BASE), .WRAML_BASE(DDR_BASE + 32'h10_0000),
             .WRAMH_BASE(DDR_BASE + 32'h20_0000), .BACKUP_BASE(DDR_BASE + 32'h30_0000),
             .SND_BASE(DDR_BASE + 32'h40_0000), .VDP1_BASE(DDR_BASE + 32'h50_0000)) u_ddr (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(d_err),
        .i_req(d_req), .i_rgn(d_rgn), .i_ofs(d_ofs), .i_we(d_we),
        .i_be(d_be), .i_wdat(d_wdat), .i_burst(d_burst), .o_ready(d_ready),
        .o_rdat(d_rdat),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    ss_v1_axi #(.BASE(DDR_BASE + 32'h50_0000)) u_v1_axi (
        .i_clk(clk), .i_rst_n(rst_n), .o_err(v1_err),
        .i_req(v1_req), .i_we(v1_we), .i_adr(v1_adr), .i_len(v1_len), .i_wdat(v1_wdat),
        .i_wstrb(v1_wstrb), .o_gnt(v1_gnt), .o_rvalid(v1_rvalid), .o_rlast(v1_rlast),
        .o_rdat(v1_rdat),
        .o_araddr(h1_araddr), .o_arid(h1_arid), .o_arlen(h1_arlen), .o_arsize(h1_arsize),
        .o_arburst(h1_arburst), .o_arvalid(h1_arvalid), .i_arready(h1_arready), .i_rdata(h1_rdata),
        .i_rid(h1_rid), .i_rresp(h1_rresp), .i_rlast(h1_rlast), .i_rvalid(h1_rvalid),
        .o_rready(h1_rready), .o_awaddr(h1_awaddr), .o_awid(h1_awid), .o_awlen(h1_awlen),
        .o_awsize(h1_awsize), .o_awburst(h1_awburst), .o_awvalid(h1_awvalid), .i_awready(h1_awready),
        .o_wdata(h1_wdata), .o_wid(h1_wid), .o_wstrb(h1_wstrb), .o_wlast(h1_wlast),
        .o_wvalid(h1_wvalid), .i_wready(h1_wready), .i_bid(h1_bid), .i_bresp(h1_bresp),
        .i_bvalid(h1_bvalid), .o_bready(h1_bready));

    ss_axi_hp_model #(.BASE(DDR_BASE + 32'h50_0000)) u_v1mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(h1_araddr), .i_arid(h1_arid), .i_arlen(h1_arlen), .i_arsize(h1_arsize),
        .i_arburst(h1_arburst), .i_arvalid(h1_arvalid), .o_arready(h1_arready), .o_rdata(h1_rdata),
        .o_rid(h1_rid), .o_rresp(h1_rresp), .o_rlast(h1_rlast), .o_rvalid(h1_rvalid),
        .i_rready(h1_rready), .i_awaddr(h1_awaddr), .i_awid(h1_awid), .i_awlen(h1_awlen),
        .i_awsize(h1_awsize), .i_awburst(h1_awburst), .i_awvalid(h1_awvalid), .o_awready(h1_awready),
        .i_wdata(h1_wdata), .i_wid(h1_wid), .i_wstrb(h1_wstrb), .i_wlast(h1_wlast),
        .i_wvalid(h1_wvalid), .o_wready(h1_wready), .o_bid(h1_bid), .o_bresp(h1_bresp),
        .o_bvalid(h1_bvalid), .i_bready(h1_bready));

    ss_axi_ddr_model #(.BASE(DDR_BASE), .BYTES(6 << 20)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp), .o_rlast(rlast),
        .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid), .o_wready(wready),
        .o_bid(bid), .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready));

    //-----------------------------------------------------------------------------------
    // The log
    //-----------------------------------------------------------------------------------
    function automatic string rgn_name(input logic [4:0] rg);
        case (rg)
            SS_RGN_NONE:      return "unmapped";
            SS_RGN_BIOS:      return "BIOS";
            SS_RGN_SMPC:      return "SMPC";
            SS_RGN_BACKUP:    return "backup RAM";
            SS_RGN_WRAML:     return "WRAM-L";
            SS_RGN_MINIT:     return "MINIT";
            SS_RGN_SINIT:     return "SINIT";
            SS_RGN_CS0:       return "A-bus CS0";
            SS_RGN_CS1:       return "A-bus CS1";
            SS_RGN_DUMMY:     return "A-bus dummy";
            SS_RGN_CS2:       return "A-bus CS2 (CD block)";
            SS_RGN_SNDRAM:    return "sound RAM";
            SS_RGN_SCSP:      return "SCSP";
            SS_RGN_VDP1_VRAM: return "VDP1 VRAM";
            SS_RGN_VDP1_FB:   return "VDP1 framebuffer";
            SS_RGN_VDP1_REG:  return "VDP1 registers";
            SS_RGN_VDP2_VRAM: return "VDP2 VRAM";
            SS_RGN_VDP2_CRAM: return "VDP2 colour RAM";
            SS_RGN_VDP2_REG:  return "VDP2 registers";
            SS_RGN_SCU:       return "SCU";
            SS_RGN_WRAMH:     return "WRAM-H";
            default:          return "?";
        endcase
    endfunction

    function automatic string smpc_name(input logic [7:0] c);
        case (c)
            8'h00: return "MSHON";   8'h02: return "SSHON";   8'h03: return "SSHOFF";
            8'h06: return "SNDON";   8'h07: return "SNDOFF";  8'h08: return "CDON";
            8'h09: return "CDOFF";   8'h0D: return "SYSRES";  8'h0E: return "CKCHG352";
            8'h0F: return "CKCHG320"; 8'h10: return "INTBACK"; 8'h16: return "SETTIME";
            8'h17: return "SETSMEM"; 8'h18: return "NMIREQ";  8'h19: return "RESENAB";
            8'h1A: return "RESDISA";
            default: return "?";
        endcase
    endfunction

    function automatic string who(input logic [1:0] o);
        case (o)
            2'd1: return "master";
            2'd2: return "slave";
            default: return "SCU DMA";
        endcase
    endfunction

    int unsigned clocks = 0;
    always @(posedge clk) clocks <= clocks + 1;

    // The C-bus cycle as it completes
    wire        c_done = dut.w_c_req && dut.w_c_ready;
    wire [26:0] c_adr  = dut.w_c_adr;
    wire [15:0] c_hw   = c_adr[1] ? dut.w_c_wdat[15:0] : dut.w_c_wdat[31:16];
    wire [31:0] c_pc   = (owner == 2'd2) ? s_pc : m_pc;

    bit          seen [32];
    logic [15:0] cr [4];
    int          n_smpc = 0, n_cd = 0, n_intback = 0, n_vbi = 0;
    int          n_snd = 0, n_v1 = 0, n_snd_nz = 0;    // 16-bit cycles through ss_ddr_arb
    always @(posedge clk) begin
        if (s_ready)  n_snd++;
        if (v1_req && v1_gnt) n_v1++;
    end
    logic        ivr_q = 1'b0;
    logic [26:0] ring_adr [32];
    logic [31:0] ring_dat [32], ring_pc [32];
    logic [1:0]  ring_own [32];
    logic        ring_we  [32];
    logic [4:0]  ring_i = '0;

    logic vdp2_done = 1'b0, slave_on = 1'b0, slave_ran = 1'b0, slave_on_q = 1'b0;

    // +SCULOG=1: every SCU register access, as it completes
    int sculog = 0;
    always @(posedge clk)
        if (rst_n && sculog != 0 && c_done && dut.w_rgn == SS_RGN_SCU)
            $display("[%0d] SCU %s %s H'%02x %08x be %b pc %08x", clocks, who(owner),
                     dut.w_c_we ? "W" : "R", dut.w_ofs[7:0],
                     dut.w_c_we ? dut.w_c_wdat : dut.w_c_rdat, dut.w_c_be, c_pc);

    always @(posedge clk) if (rst_n) begin
        if (c_done) begin
            ring_adr[ring_i] <= c_adr;  ring_we[ring_i] <= dut.w_c_we;
            ring_dat[ring_i] <= dut.w_c_we ? dut.w_c_wdat : dut.w_c_rdat;
            ring_pc[ring_i]  <= c_pc;   ring_own[ring_i] <= owner;
            ring_i <= ring_i + 5'd1;
            if (!seen[dut.w_rgn]) begin
                seen[dut.w_rgn] = 1'b1;
                $display("[%0d] first access to %s: %s %07x by the %s, PC %08x",
                         clocks, rgn_name(dut.w_rgn), dut.w_c_we ? "write" : "read",
                         c_adr, who(owner), c_pc);
            end
            if (trace)
                $display("[%0d] %s %-8s %07x %s %08x PC %08x", clocks, who(owner),
                         rgn_name(dut.w_rgn), c_adr, dut.w_c_we ? "W" : "R",
                         dut.w_c_we ? dut.w_c_wdat : dut.w_c_rdat, c_pc);
            // The CD block's CR1-CR4 (A-bus H'589_0018-H'589_0024)
            if (dut.w_rgn == SS_RGN_CS2 && dut.w_c_we && c_adr[19:0] >= 20'h9_0018 &&
                c_adr[19:0] <= 20'h9_0027) begin
                cr[(c_adr[19:0] - 20'h9_0018) >> 2] = c_hw;
                if (c_adr[19:2] == 18'(20'h9_0024 >> 2)) begin
                    n_cd++;
                    $display("[%0d] CD block command %02x: CR1-4 %04x %04x %04x %04x (%s, PC %08x)",
                             clocks, cr[0][15:8], cr[0], cr[1], cr[2], cr[3], who(owner),
                             c_pc);
                end
            end
            if (dut.w_rgn == SS_RGN_VDP2_REG && dut.w_c_we && owner == 2'd1 && !vdp2_done) begin
                vdp2_done <= 1'b1;
                $display("[%0d] check bios_vdp2: the master writes VDP2 %07x = %04x, PC %08x",
                         clocks, c_adr, c_hw, m_pc);
            end
        end
        ivr_q <= dut.w_ivec_ready;
        if (dut.w_ivec_ready && !ivr_q && dut.w_ivec == 8'h40 && vdp2_done) n_vbi++;
        if (dut.u_smpc.w_go) begin
            n_smpc++;
            if (dut.u_smpc.i_wdat == 8'h10 && vdp2_done) n_intback++;
            $display("[%0d] SMPC command %02x %s (IREG0 %02x IREG1 %02x, by the %s, PC %08x)", clocks,
                     dut.u_smpc.i_wdat, smpc_name(dut.u_smpc.i_wdat), dut.u_smpc.r_ireg[0],
                     dut.u_smpc.r_ireg[1], who(owner), c_pc);
        end
        slave_on_q <= dut.w_slave_on;
        if (dut.w_slave_on && !slave_on_q) begin
            slave_on <= 1'b1;
            $display("[%0d] the SMPC lets the slave out of reset", clocks);
        end
        if (slave_on && dut.r_s_rst_n && dut.w_m_req[2] && !slave_ran) begin
            slave_ran <= 1'b1;
            $display("[%0d] check bios_slave: the slave's first fetch, %07x", clocks,
                     dut.u_cbus.i_m_adr[2]);
        end
        if (progress != 0 && clocks % progress == 0)
            $display("[%0d] PC master %08x slave %08x, %s mode, %0d SMPC and %0d CD commands",
                     clocks, m_pc, s_pc, clk352 ? "352" : "320", n_smpc, n_cd);
    end

    //-----------------------------------------------------------------------------------
    // The run
    //-----------------------------------------------------------------------------------
    task automatic load(input string file);
        int fd, c, n = 0;
        fd = $fopen(file, "rb");
        if (fd == 0) $fatal(1, "ss_bios_tb: cannot open %s", file);
        c = $fgetc(fd);
        while (c >= 0 && n < 32'h8_0000) begin
            u_mem.mem[n] = 8'(c);
            n++;
            c = $fgetc(fd);
        end
        $fclose(fd);
        if (n != 32'h8_0000) $fatal(1, "ss_bios_tb: %s has %0d bytes, not 524288", file, n);
        $display("ss_bios_tb: BIOS %s, reset PC %02x%02x%02x%02x, SP %02x%02x%02x%02x", file,
                 u_mem.mem[0], u_mem.mem[1], u_mem.mem[2], u_mem.mem[3],
                 u_mem.mem[4], u_mem.mem[5], u_mem.mem[6], u_mem.mem[7]);
    endtask

    //-----------------------------------------------------------------------------------
    // The pad on port 1 (Gate 9 step 2) and INTBACK's peripheral side
    //-----------------------------------------------------------------------------------
    logic [15:0] pad1 = '0;
    int unsigned pad_on = 0, n_vbin = 0, n_press = 0;
    int unsigned press_vb [8];
    logic [15:0] press_btn [8];
    int unsigned n_pen = 0, n_cont = 0, n_brk = 0, n_tover = 0, n_peri = 0;
    logic [31:0] peri_q = '0;                   // the last data logged
    initial begin
        string s;
        void'($value$plusargs("PAD1=%d", pad_on));
        for (int k = 0; k < 8; k++)
            if ($value$plusargs($sformatf("PRESS%0d=%%s", k), s)) begin
                if ($sscanf(s, "%d:%h", press_vb[n_press], press_btn[n_press]) != 2)
                    $fatal(1, "ss_bios_tb: +PRESS%0d=%s is not <V-blank>:<hex>", k, s);
                n_press++;
            end
        pad1 = {15'd0, pad_on != 0};
        if (pad_on != 0) $display("ss_bios_tb: a pad on port 1, %0d presses", n_press);
    end
    always @(posedge clk) if (rst_n) begin
        if (dut.w_vblank_in) begin
            n_vbin <= n_vbin + 1;
            for (int k = 0; k < int'(n_press); k++)
                if (n_vbin + 1 == press_vb[k]) begin
                    pad1 <= {press_btn[k][15:1], pad_on != 0};
                    $display("[%0d] pad 1: %04x from V-blank %0d", clocks, press_btn[k], n_vbin + 1);
                end
        end
        if (dut.u_smpc.r_wait && dut.u_smpc.w_wr && dut.u_smpc.w_idx == 6'd0) begin
            if (dut.u_smpc.i_wdat[6]) begin
                n_brk++;
                if (n_brk <= 3) $display("[%0d] SMPC INTBACK break (IREG0 %02x, PC %08x)", clocks, dut.u_smpc.i_wdat, c_pc);
            end else if (dut.u_smpc.i_wdat[7] != dut.u_smpc.r_cont) begin
                n_cont++;
                if (n_cont <= 3) $display("[%0d] SMPC INTBACK continue (IREG0 %02x, PC %08x)", clocks, dut.u_smpc.i_wdat, c_pc);
            end
        end
        if (dut.u_smpc.r_wait && dut.w_vblank_in &&
            !(dut.u_smpc.w_wr && dut.u_smpc.w_idx == 6'd0)) n_tover++;
        if (dut.u_smpc.w_end && dut.u_smpc.r_peri) begin
            n_peri++;
            peri_q <= {dut.u_smpc.w_pb[0], dut.u_smpc.w_pb[1], dut.u_smpc.w_pb[2], dut.u_smpc.w_pb[3]};
            if (n_peri <= 3 || {dut.u_smpc.w_pb[0], dut.u_smpc.w_pb[1], dut.u_smpc.w_pb[2], dut.u_smpc.w_pb[3]} != peri_q)
                $display("[%0d] SMPC peripheral data: OREG0-7 %02x %02x %02x %02x %02x %02x %02x %02x", clocks,
                                      dut.u_smpc.w_pb[0], dut.u_smpc.w_pb[1], dut.u_smpc.w_pb[2], dut.u_smpc.w_pb[3],
                                      dut.u_smpc.w_pb[4], dut.u_smpc.w_pb[5], dut.u_smpc.w_pb[6], dut.u_smpc.w_pb[7]);
        end
        if (dut.u_smpc.w_go && dut.u_smpc.i_wdat == 8'h10 && dut.u_smpc.r_ireg[1][3]) n_pen++;
    end

    // The 68000 (Gate 7 step 1): its cycles and where it fetches.
    int unsigned k_cycles = 0, k_reg_rd = 0, k_reg_wr = 0;
    int unsigned k_fetch[int];
    logic        k_as_q = 1'b1;
    always @(posedge clk) begin
        if (!dut.u_scsp.w_as_n && k_as_q) begin
            k_cycles++;
            if (dut.u_scsp.w_fc[1:0] == 2'b10) k_fetch[{dut.u_scsp.w_adr[19:1], 1'b0}]++;
            else if (dut.u_scsp.w_adr[20]) begin
                if (dut.u_scsp.w_rd_wr_n) k_reg_rd++; else k_reg_wr++;
            end
        end
        k_as_q <= dut.u_scsp.w_as_n;
    end
    task automatic log_68k();
        int unsigned left[int];
        string s = "";
        left = k_fetch;
        for (int k = 0; k < 8 && left.size() > 0; k++) begin
            int best = 0, best_n = -1;
            foreach (left[a]) if (int'(left[a]) > best_n) begin best = a; best_n = left[a]; end
            s = {s, $sformatf(" %05x(%0d)", best, best_n)};
            left.delete(best);
        end
        $display("check bios_68k: %0d bus cycles, registers read %0d and written %0d, %0d program addresses; most fetched:%s",
                 k_cycles, k_reg_rd, k_reg_wr, k_fetch.size(), s);
    endtask

    int errors = 0;
    initial begin
        void'($value$plusargs("BIOS=%s", bios_file));
        void'($value$plusargs("TIMEOUT=%d", timeout));
        void'($value$plusargs("PROGRESS=%d", progress));
        void'($value$plusargs("TRACE=%d", trace));
        void'($value$plusargs("DUMP=%s", dump_file));
        void'($value$plusargs("FRAMES=%d", frames));
        void'($value$plusargs("SLAVE=%d", need_slave));
        void'($value$plusargs("SCULOG=%d", sculog));
        void'($value$plusargs("VDP2_VB=%d", vdp2_vb));
        if (bios_file == "") $fatal(1, "ss_bios_tb: +BIOS=<file> is needed");
        for (int k = 0; k < 32; k++) seen[k] = 1'b0;
        for (int k = 0; k < 4; k++) cr[k] = '0;
        load(bios_file);
        $display("ss_bios_tb: DDR latency: first beat %0d, between beats %0d, write %0d, jitter %0d",
                 u_mem.rlat, u_mem.rgap, u_mem.wlat, u_mem.jitter);
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        while (!(vdp2_done && n_vbi >= frames && n_intback >= frames &&
                 (slave_ran || need_slave == 0) && (vdp2_vb == 0 || vs_saved)) &&
               clocks < timeout) @(posedge clk);
        $display("check bios_menu: %0d V-blank-in interrupts and %0d INTBACKs after the VDP2 write (%0d wanted)",
                 n_vbi, n_intback, frames);
        $display("check bios_pad: %0d INTBACKs with PEN, %0d continues, %0d breaks, %0d time overs, %0d peripheral parts",
                 n_pen, n_cont, n_brk, n_tover, n_peri);
        $display("check bios_slave: %s", slave_ran ? "started and fetched" :
                 slave_on ? "started but never fetched" : "never started");
        $display("ss_bios_tb: %0d clocks (%0.1f ms), PC master %08x slave %08x, %0d SMPC and %0d CD commands",
                 clocks, real'(clocks) / 57233.0, m_pc, s_pc, n_smpc, n_cd);
        $display("check bios_ddr: %0d AXI reads, %0d writes, %0d protocol, %0d out of range, err %0d",
                 u_mem.n_reads, u_mem.n_writes, u_mem.n_proto, u_mem.n_bad, d_err);
        if (dump_file != "") begin            // WRAM-H, raw, for disassembly
            automatic int fd = $fopen(dump_file, "wb");
            for (int k = 0; k < 32'h10_0000; k++) $fwrite(fd, "%c", u_mem.mem[32'h20_0000 + k]);
            $fclose(fd);
            $display("ss_bios_tb: WRAM-H written to %s", dump_file);
        end
        for (int k = 0; k < 512 * 1024; k++) if (u_mem.mem[32'h40_0000 + k] != 8'h00) n_snd_nz++;
        $display("check bios_snd: %0d sound RAM and %0d VDP1 cycles through the DDR, %0d sound RAM bytes not 0",
                 n_snd, n_v1, n_snd_nz);
        if (n_snd == 0 || n_snd_nz == 0) begin errors++; $display("FAIL bios_snd"); end
        log_68k();
        if (u_mem.n_proto != 0 || u_mem.n_bad != 0 || d_err) begin
            errors++; $display("FAIL bios_ddr");
        end
        if (vdp2_vb != 0 && !vs_saved) begin errors++; $display("FAIL bios_vdp2_frame"); end
        if (!vdp2_done) begin errors++; $display("FAIL bios_vdp2: no VDP2 register write by the master"); end
        if (n_vbi < frames || n_intback < frames) begin
            errors++; $display("FAIL bios_menu");
        end
        if (!slave_ran && need_slave != 0) begin
            errors++;
            $display("FAIL bios_slave: %s", slave_on ? "started but never fetched" : "never started");
        end
        if (errors != 0) begin
            $display("ss_bios_tb: where it stopped, the last 32 C-bus cycles:");
            for (int k = 0; k < 32; k++) begin
                automatic logic [4:0] j = ring_i + 5'(k);
                $display("  %-7s %07x %s %08x PC %08x", who(ring_own[j]), ring_adr[j],
                         ring_we[j] ? "W" : "R", ring_dat[j], ring_pc[j]);
            end
            $fatal(1, "ss_bios_tb: %0d failures", errors);
        end
        $display("ss_bios_tb: PASS");
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // +VDP2_VB: VDP2's state from its B-bus writes, and one frame
    //-----------------------------------------------------------------------------------
    logic [7:0] vs_mem [512 + 4096 + 524288];   // the registers, colour RAM, VRAM
    int   vs_n = 0, vs_file = 0, vs_dots = 0;
    logic vs_wait = 1'b0;
    initial foreach (vs_mem[k]) vs_mem[k] = 8'h00;

    function automatic int vs_index(input logic [1:0] sel, input logic [18:0] a);
        case (sel)
            2'd0:    return 4608 + int'(a);
            2'd1:    return 512 + int'(a[11:0]);
            default: return int'(a[8:0]);
        endcase
    endfunction

    // VDP1's registers (32 bytes, mirrored every 32) and VRAM from the B-bus writes; a copy
    // at the frame change that starts the draw of the buffer shown after V-blank n, the one
    // at the end of V-blank n - 1
    logic [7:0] v1s_mem [32 + 524288];
    logic v1s_wait = 1'b0;
    initial foreach (v1s_mem[k]) v1s_mem[k] = 8'h00;

    task automatic v1s_save;
        int fd = $fopen("vdp1_state.bin", "wb");
        for (int k = 0; k < 32; k++) $fwrite(fd, "%c", v1s_mem[k]);
        for (int k = 0; k < 16; k++) $fwrite(fd, "%c", 8'h00);
        for (int k = 32; k < 32 + 524288; k++) $fwrite(fd, "%c", v1s_mem[k]);
        for (int k = 0; k < 262144; k++) $fwrite(fd, "%c", 8'h00);
        $fclose(fd);
        $display("check bios_vdp1_state: saved at the frame change after V-blank %0d", vs_n);
    endtask

    always @(posedge clk) if (vdp2_vb != 0 && rst_n) begin
        v1s_wait <= dut.u_vdp1.i_b_req && !dut.u_vdp1.o_b_ready;
        if (dut.u_vdp1.i_b_req && !v1s_wait && dut.u_vdp1.i_b_we &&
            dut.u_vdp1.i_b_sel != 2'd1)
            for (int k = 0; k < 4; k++)
                if (dut.u_vdp1.i_b_be[3 - k])
                    v1s_mem[dut.u_vdp1.i_b_sel == 2'd0 ?
                            32 + int'({dut.u_vdp1.i_b_ofs[18:2], 2'(k)}) :
                            int'({dut.u_vdp1.i_b_ofs[4:2], 2'(k)})]
                        = dut.u_vdp1.i_b_wdat[31 - 8*k -: 8];
        if (dut.u_vdp1.i_change && vs_n == int'(vdp2_vb) - 1) v1s_save();
    end

    task automatic vs_save;
        int fd = $fopen("vdp2_state.bin", "wb");
        foreach (vs_mem[k]) $fwrite(fd, "%c", vs_mem[k]);
        $fclose(fd);
        // VDP1's framebuffer on display (Gate 6 step 6) and its TVM, for the sprite layer:
        // the buffers change at the end of V-blank and the erase starts a line into it
        fd = $fopen("vdp1_fb.bin", "wb");
        for (int k = 0; k < 262144; k++)
            $fwrite(fd, "%c", u_v1mem.mem[{1'b1, !dut.u_vdp1.r_dbuf, 18'(k)}]);
        $fclose(fd);
        fd = $fopen("vdp1_tvm.txt", "w");
        $fwrite(fd, "%0d\n", dut.u_vdp1.r_tvmr[2:0]);
        $fclose(fd);
        $display("check bios_vdp2_frame: V-blank %0d, %0d dots saved", vdp2_vb, vs_dots);
    endtask

    always @(posedge clk) if (vdp2_vb != 0 && rst_n) begin
        // A request is held until VDP2 answers: count its first clock only.
        vs_wait <= dut.u_vdp2.i_b_req && !dut.u_vdp2.o_b_ready;
        if (dut.u_vdp2.i_b_req && !vs_wait && dut.u_vdp2.i_b_we)
            for (int k = 0; k < 4; k++)
                if (dut.u_vdp2.i_b_be[3 - k])
                    vs_mem[vs_index(dut.u_vdp2.i_b_sel, {dut.u_vdp2.i_b_ofs[18:2], 2'(k)})]
                        = dut.u_vdp2.i_b_wdat[31 - 8*k -: 8];
        if (vs_file != 0 && dut.u_vdp2.o_pix_ce && dut.u_vdp2.o_de) begin
            $fwrite(vs_file, "%c%c%c", dut.u_vdp2.o_r, dut.u_vdp2.o_g, dut.u_vdp2.o_b);
            vs_dots++;
        end
        if (dut.u_vdp2.o_vblank_in) begin
            vs_n++;
            if (vs_n == int'(vdp2_vb)) vs_file = $fopen("vdp2_frame.rgb", "wb");
            if (vs_n == int'(vdp2_vb) + 1) begin
                // The last dot has left VDP2: H-blank is longer than its pipeline.
                $fclose(vs_file);
                vs_file = 0;
                vs_save();
                vs_saved = 1'b1;
            end
        end
    end
endmodule
`default_nettype wire
