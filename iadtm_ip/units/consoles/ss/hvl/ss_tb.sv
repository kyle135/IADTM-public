//---------------------------------------------------------------------------------------
//  Gate 0 smoke testbench for the ss top level: it elaborates the whole board (two
//  hit_sh2, the C-bus, the SCU and its DSP, the SMPC, the CD block, the SCSP with
//  mot_68000, VDP1 and VDP2) with every clock enable running, and checks that with the
//  Gate 0 stubs the board stays idle.
//  Named checks:
//    top_idle   for 20,000 clocks after reset: no memory, cartridge or sector request,
//               no sound sample, no pixel, the C-bus with its reset owner
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_tb;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // Clock enables: system every 2, dot every 2, SCSP every 2, 68000 every 4, SMPC 16.
    int unsigned n = 0;
    always @(posedge clk) n <= n + 1;
    wire ce_sys = n[0], ce_dot = n[0], ce_scsp = n[0], ce_68k = (n[1:0] == 2'd3);
    wire ce_smpc = (n[3:0] == 4'd15);

    logic        clk352, cmem_req, cmem_we, cart_req, cart_we, v1_req, v1_we;
    logic        s_req, s_we, cd_req, cd_we, sec_req, pix_ce, hs, vs, de, smp_ce;
    logic [4:0]  cmem_rgn, cart_rgn;
    logic [19:0] cmem_ofs, v1_adr;
    logic [24:0] cart_ofs;
    logic [3:0]  cmem_be, cart_be;
    logic [31:0] cmem_wdat, cart_wdat, sec_lba, m_pc, s_pc;
    logic [18:0] s_adr, cd_adr;
    logic [1:0]  v1_be, s_be, cd_be, owner;
    logic [15:0] v1_wdat, s_wdat, cd_wdat, snd_l, snd_r;
    logic [7:0]  r, g, b;

    ss dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce_sys(ce_sys), .i_ce_dot(ce_dot),
        .i_ce_scsp(ce_scsp), .i_ce_68k(ce_68k), .i_ce_smpc(ce_smpc), .o_clk352(clk352),
        .o_cmem_req(cmem_req), .o_cmem_rgn(cmem_rgn), .o_cmem_ofs(cmem_ofs),
        .o_cmem_we(cmem_we), .o_cmem_be(cmem_be), .o_cmem_wdat(cmem_wdat),
        .i_cmem_ready(cmem_req), .i_cmem_rdat(32'h0),
        .o_cart_req(cart_req), .o_cart_rgn(cart_rgn), .o_cart_ofs(cart_ofs),
        .o_cart_we(cart_we), .o_cart_be(cart_be), .o_cart_wdat(cart_wdat),
        .i_cart_ready(cart_req), .i_cart_rdat(32'hFFFF_FFFF),
        .o_v1mem_req(v1_req), .o_v1mem_adr(v1_adr), .o_v1mem_we(v1_we),
        .o_v1mem_be(v1_be), .o_v1mem_wdat(v1_wdat), .i_v1mem_ready(v1_req),
        .i_v1mem_rdat(16'h0),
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

    int errors = 0, clocks = 0;

    initial begin
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (20000) begin
            @(posedge clk);
            #1;
            clocks++;
            if (cmem_req || cart_req || v1_req || s_req || cd_req || sec_req || pix_ce ||
                smp_ce || owner != 2'd1 || clk352) begin
                errors++;
                if (errors <= 10) $display("FAIL top_idle at clock %0d", clocks);
            end
        end
        $display("check top_idle: %0d clocks", clocks);
        if (errors != 0) $fatal(1, "ss_tb: %0d failures", errors);
        $display("ss_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
