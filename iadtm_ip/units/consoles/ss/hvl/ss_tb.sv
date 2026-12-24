// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Smoke testbench for the ss top level: it elaborates the whole board (two hit_sh2,
//  the C-bus, the SCU and its DSP, the SMPC, the CD block, the SCSP with mot_68000,
//  VDP1 and VDP2) with every clock enable running. The BIOS window answers from a
//  13-longword program: the master SH-2 (Gate 1 core) loads two constants, stores
//  0x12345678 to WRAM-H offset 0, then branches to itself.
//  Named checks:
//    master_boot  after 20,000 clocks: exactly one C-bus memory write (WRAM-H,
//                 offset 0, all byte enables, 0x12345678); the master's last retired
//                 PC is in the branch loop (the BRA at 0x26 or its delay slot at
//                 0x28); the slave is still in reset (no retired PC)
//    top_idle     every clock: no cartridge, sound, CD or sector request, no VDP1 write
//                 (VDP1 reads the framebuffer on display for VDP2's sprite layer from
//                 Gate 6 step 6, the display off or not), the sound samples silent
//                 (from Gate 7 step 3 the SCSP gives one every 44.1 kHz, silent when no
//                 slot plays), the C-bus with the master (owner 1)
//    top_video    the display is off: a pixel for every dot clock (within the 13
//                 clocks of the picture's pipeline), every one black
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_tb;
`include "ss_defs.svh"

    // BIOS: vectors (PC 0x20, SP 0x060FFFF0), then at 0x20
    //   D102 mov.l @(2,pc),r1   r1 = 0x06000000   (literal at 0x2C)
    //   D203 mov.l @(3,pc),r2   r2 = 0x12345678   (literal at 0x30)
    //   2122 mov.l r2,@r1
    //   AFFE bra   0x26         (itself)
    //   0009 nop                (delay slot)
    localparam logic [31:0] BIOS [13] = '{
        32'h0000_0020, 32'h060F_FFF0, 32'h0, 32'h0, 32'h0, 32'h0, 32'h0, 32'h0,
        32'hD102_D203, 32'h2122_AFFE, 32'h0009_0009, 32'h0600_0000, 32'h1234_5678};

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // Clock enables: system every 2, dot every 2, SCSP every 2, 68000 every 4, SMPC 16.
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce_sys = n[0], ce_dot = n[0], ce_scsp = n[0], ce_68k = n[0];
    wire ce_smpc = (n[3:0] == 4'd15);

    logic        v1_req, v1_we, v1_gnt, v1_rvalid, v1_rlast;
    logic [19:3] v1_adr;
    logic [3:0]  v1_len;
    logic [63:0] v1_wdat, v1_rdat;
    logic [7:0]  v1_wstrb;
    logic        clk352, cmem_req, cmem_we, cart_req, cart_we;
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

    wire [31:0] bios_rdat = (cmem_rgn == SS_RGN_BIOS && cmem_ofs[18:2] < 17'd13)
                          ? BIOS[cmem_ofs[5:2]] : 32'h0;

    ss dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat), .o_cmem_burst(),
        .i_cmem_ready(cmem_req), .i_cmem_rdat(bios_rdat),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(32'hFFFF_FFFF),
        .o_v1mem_req(v1_req), .o_v1mem_we(v1_we), .o_v1mem_adr(v1_adr),
        .o_v1mem_len(v1_len), .o_v1mem_wdat(v1_wdat), .o_v1mem_wstrb(v1_wstrb),
        .i_v1mem_gnt(v1_gnt), .i_v1mem_rvalid(v1_rvalid), .i_v1mem_rlast(v1_rlast),
        .i_v1mem_rdat(v1_rdat),
        .o_smem_req(s_req), .o_smem_adr(s_adr), .o_smem_we(s_we), .o_smem_be(s_be),
        .o_smem_wdat(s_wdat), .i_smem_ready(s_req), .i_smem_rdat(16'h0),
        .o_cdmem_req(cd_req), .o_cdmem_adr(cd_adr), .o_cdmem_we(cd_we),
        .o_cdmem_be(cd_be), .o_cdmem_wdat(cd_wdat), .i_cdmem_ready(cd_req),
        .i_cdmem_rdat(16'h0),
        .o_sec_req(sec_req), .o_sec_lba(sec_lba), .i_sec_ack(1'b0), .i_sec_valid(1'b0),
        .i_sec_dat(8'h0), .i_sec_done(1'b0), .i_disc_present(1'b0),
        .o_pix_ce(pix_ce), .o_r(r), .o_g(g), .o_b(b), .o_hs(hs), .o_vs(vs), .o_de(de),
        .o_smp_ce(smp_ce), .o_snd_l(snd_l), .o_snd_r(snd_r),
        .i_pad1(16'h0), .i_pad2(16'h0), .i_reset_btn(1'b0),
        .o_m_pc(m_pc), .o_s_pc(s_pc), .o_bus_owner(owner));

    ss_v1mem_model u_v1mem (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(v1_req), .i_we(v1_we), .i_adr(v1_adr),
        .i_len(v1_len), .i_wdat(v1_wdat), .i_wstrb(v1_wstrb), .o_gnt(v1_gnt),
        .o_rvalid(v1_rvalid), .o_rlast(v1_rlast), .o_rdat(v1_rdat));

    int errors = 0, clocks = 0, writes = 0, pixels = 0, samples = 0;

    // C-bus memory writes (ready is req, so each clock with req and we is one write)
    always @(posedge clk) begin
        if (rst_n && cmem_req && cmem_we) begin
            writes <= writes + 1;
            if (cmem_rgn != SS_RGN_WRAMH || cmem_ofs != 20'h0 || cmem_be != 4'hF ||
                cmem_wdat != 32'h1234_5678) begin
                errors <= errors + 1;
                $display("FAIL master_boot: write rgn %0d ofs %05x be %x data %08x",
                         cmem_rgn, cmem_ofs, cmem_be, cmem_wdat);
            end
        end
    end

    initial begin
        repeat (8) @(posedge clk);
        // Nonblocking: a blocking release at the edge raced the DUT's flops, so Verilator
        // saw reset end a clock earlier than Questa (VER-061). Before Gate 3 step 1 the
        // C-bus did not wait for the SH-2's clock enable, so that clock decided whether the
        // master ever booted (BUG-088).
        rst_n <= 1'b1;
        repeat (20000) begin
            @(posedge clk);
            #1;
            clocks++;
            if (cart_req || (v1_req && v1_we) || s_req || cd_req || sec_req ||
                (smp_ce && (snd_l != 16'd0 || snd_r != 16'd0)) || owner != 2'd1 || clk352) begin
                errors++;
                if (errors <= 10) $display("FAIL top_idle at clock %0d: cart %b v1 write %b snd %b cd %b sec %b sample %b %04x %04x owner %0d clk352 %b", clocks, cart_req, v1_req && v1_we, s_req, cd_req, sec_req, smp_ce, snd_l, snd_r, owner, clk352);
            end
            if (smp_ce) samples++;
            if (pix_ce) begin
                pixels++;
                if ({r, g, b} !== 24'd0) begin
                    errors++;
                    if (errors <= 10) $display("FAIL top_video at clock %0d: %02x%02x%02x", clocks, r, g, b);
                end
            end
        end
        $display("check top_idle: %0d clocks, %0d silent samples", clocks, samples);
        $display("check top_video: %0d pixels", pixels);
        if (pixels < clocks / 2 - 13 || pixels > clocks / 2 + 1) begin
            errors++;
            $display("FAIL top_video: %0d pixels in %0d clocks", pixels, clocks);
        end
        $display("check master_boot: %0d write(s), master pc %08x, slave pc %08x",
                 writes, m_pc, s_pc);
        if (writes != 1 || (m_pc != 32'h26 && m_pc != 32'h28) || s_pc != 32'h0) begin
            errors++;
            $display("FAIL master_boot");
        end
        if (errors != 0) $fatal(1, "ss_tb: %0d failures", errors);
        $display("ss_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
