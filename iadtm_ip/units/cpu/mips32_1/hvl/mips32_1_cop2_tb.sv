// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_cop2_tb.sv
// Module:  mips32_1_cop2_tb
// Directed check of the CP2 port (COP2_ENABLE = 1). A small coprocessor model holds 32
// data and 32 control registers; a command keeps it busy for six cycles, then writes
// data register 31 = command field + data register 1; its condition codes are control
// register 0 bits 7:0. One program, run from an AHB-Lite ROM at 0xBFC0_0000, checks:
//   T1  MTC2 with Status.CU2 clear raises Coprocessor Unusable, CE = 2, and writes nothing
//   T2  MTC2/MFC2 and CTC2/CFC2 round trips
//   T3  LWC2 (memory -> CP2) and SWC2 (CP2 -> memory)
//   T4  a command, then MFC2 of its result: the MFC2 waits in EX while CP2 is busy
//   T5  BC2T taken and BC2F not taken on condition code 0, delay slots included
//   T6  Config1.C2 = 1
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_cop2_tb #(parameter bit FULL = 1'b0,         // every 4KEc option built
                          parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam int          ROM_WORDS = 1024;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int pass_count = 0, fail_count = 0;

    logic        i_HSEL, i_HWRITE, i_HREADY;
    logic [1:0]  i_HTRANS;
    logic [2:0]  i_HSIZE;
    logic [3:0]  i_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, i_HRDATA;
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA;

    logic [31:0] rom [0:ROM_WORDS-1];

    // Instruction ROM, no wait states
    logic        dph = 1'b0;
    logic [31:0] dph_addr = '0;
    assign i_HREADY = 1'b1;
    assign i_HRDATA = dph ? rom[((dph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        dph      <= i_HSEL && i_HTRANS[1];
        dph_addr <= i_HADDR;
    end

    // Data memory: 64 words at physical 0x100 (kseg1 0xA000_0100)
    localparam logic [31:0] DMEM_BASE = 32'h0000_0100;
    logic [31:0] dmem [0:63];
    logic        ddph = 1'b0, ddwr = 1'b0;
    logic [31:0] ddadr = '0;
    logic [2:0]  ddsz = '0;
    wire  [5:0]  ddidx = 6'((ddadr - DMEM_BASE) >> 2);
    wire  [31:0] d_HRDATA = ddph ? dmem[ddidx] : 32'h0;
    always @(posedge clk) begin
        ddph  <= d_HSEL && d_HTRANS[1];
        ddwr  <= d_HWRITE;
        ddadr <= d_HADDR;
        ddsz  <= d_HSIZE;
        if (ddph && ddwr)
            for (int l = 0; l < 4; l++)
                if ((ddsz == 3'd2) || (ddsz == 3'd1 && (l >> 1) == ddadr[1]) ||
                    (ddsz == 3'd0 && l == ddadr[1:0]))
                    dmem[ddidx][8*l +: 8] <= d_HWDATA[8*l +: 8];
    end

    // Coprocessor 2 model
    logic [ 4:0] cop2_adr;
    logic        cop2_cn, cop2_wr, cop2_rd, cop2_cmd_valid;
    logic [31:0] cop2_wdat;
    logic [24:0] cop2_cmd;
    logic [31:0] cd [0:31];
    logic [31:0] cc [0:31];
    int          busy_cnt = 0;
    logic [24:0] pend_cmd = '0;
    int          wr_count = 0, cmd_count = 0, hold_cycles = 0;
    wire  [31:0] cop2_rdat = cop2_cn ? cc[cop2_adr] : cd[cop2_adr];
    wire         cop2_busy = (busy_cnt != 0);
    wire  [ 7:0] cop2_cond = cc[0][7:0];
    always @(posedge clk) begin
        if (rst_n) begin
            if (cop2_wr) begin
                if (cop2_cn) cc[cop2_adr] <= cop2_wdat;
                else         cd[cop2_adr] <= cop2_wdat;
                wr_count <= wr_count + 1;
            end
            if (cop2_cmd_valid) begin
                busy_cnt  <= 6;
                pend_cmd  <= cop2_cmd;
                cmd_count <= cmd_count + 1;
            end else if (busy_cnt != 0) begin
                busy_cnt <= busy_cnt - 1;
                if (busy_cnt == 1) cd[31] <= 32'(pend_cmd) + cd[1];
            end
            if (u_dut.cop2_hold) hold_cycles <= hold_cycles + 1;
        end
    end

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE), .COP2_ENABLE(1'b1),
               .EJTAG(FULL), .MIPS16(FULL), .SMALL_PAGES(FULL), .SHADOW_SETS(FULL ? 4 : 1), .N(FULL ? 32 : 16)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(),
        .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(cop2_adr), .o_cop2_cn(cop2_cn), .o_cop2_wr(cop2_wr),
        .o_cop2_rd(cop2_rd), .o_cop2_wdat(cop2_wdat), .i_cop2_rdat(cop2_rdat),
        .o_cop2_cmd(cop2_cmd), .o_cop2_cmd_valid(cop2_cmd_valid),
        .i_cop2_busy(cop2_busy), .i_cop2_cond(cop2_cond),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] %s", name);
        end else begin
            fail_count++;
            $display("[FAIL] %s", name);
        end
    endtask

    function automatic logic [31:0] gpr(input int r);
        return u_dut.u_registers.gpr[r];
    endfunction

    function automatic logic [31:0] jmp(input int to);
        return 32'h0800_0000 | (((32'hBFC0_0000 + 32'(to)) >> 2) & 32'h03FF_FFFF);
    endfunction

    task automatic put(input int at, input logic [31:0] w);
        rom[at / 4] = w;
    endtask

    initial begin
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        foreach (dmem[i]) dmem[i] = 32'h0;
        foreach (cd[i]) cd[i] = 32'h0;
        foreach (cc[i]) cc[i] = 32'h0;
        // Status = BEV only (ERL cleared, so ERET returns to EPC)
        put(12'h000, 32'h3C08_0040);   // lui   t0, 0x0040
        put(12'h004, 32'h4088_6000);   // mtc0  t0, Status
        // T1: CU2 clear
        put(12'h010, 32'h4889_2800);   // mtc2  t1, $5        -> CpU, CE = 2
        put(12'h018, 32'h0320_8825);   // or    s1, t9, zero  (Cause from the handler)
        // CU2 set
        put(12'h01C, 32'h3C08_4040);   // lui   t0, 0x4040
        put(12'h020, 32'h4088_6000);   // mtc0  t0, Status
        // T2
        put(12'h02C, 32'h2409_1234);   // addiu t1, zero, 0x1234
        put(12'h030, 32'h4889_2800);   // mtc2  t1, $5
        put(12'h034, 32'h480A_2800);   // mfc2  t2, $5
        put(12'h038, 32'h240B_0055);   // addiu t3, zero, 0x55
        put(12'h03C, 32'h48CB_3800);   // ctc2  t3, $7
        put(12'h040, 32'h484C_3800);   // cfc2  t4, $7
        // T3
        put(12'h044, 32'h3C10_A000);   // lui   s0, 0xA000
        put(12'h048, 32'h3610_0100);   // ori   s0, s0, 0x100
        put(12'h04C, 32'h240D_0077);   // addiu t5, zero, 0x77
        put(12'h050, 32'hAE0D_0000);   // sw    t5, 0(s0)
        put(12'h054, 32'hCA06_0000);   // lwc2  $6, 0(s0)
        put(12'h058, 32'h480E_3000);   // mfc2  t6, $6
        put(12'h05C, 32'hEA05_0004);   // swc2  $5, 4(s0)
        put(12'h060, 32'h8E0F_0004);   // lw    t7, 4(s0)
        // T4
        put(12'h068, 32'h2409_0010);   // addiu t1, zero, 0x10
        put(12'h06C, 32'h4889_0800);   // mtc2  t1, $1
        put(12'h070, 32'h4A00_00AB);   // cop2  0xAB
        put(12'h074, 32'h4812_F800);   // mfc2  s2, $31       (waits while busy)
        // T5
        put(12'h078, 32'h2409_0001);   // addiu t1, zero, 1
        put(12'h07C, 32'h48C9_0000);   // ctc2  t1, $0        (condition code 0 = 1)
        put(12'h084, 32'h4901_0003);   // bc2t  0x094         taken
        put(12'h088, 32'h2673_0001);   //  addiu s3, s3, 1    (delay slot)
        put(12'h08C, 32'h2694_0001);   // addiu s4, s4, 1     (skipped)
        put(12'h090, 32'h2694_0001);   // addiu s4, s4, 1     (skipped)
        put(12'h094, 32'h26B5_0001);   // addiu s5, s5, 1     (target)
        put(12'h098, 32'h4900_0002);   // bc2f  0x0A4         not taken
        put(12'h09C, 32'h26D6_0001);   //  addiu s6, s6, 1    (delay slot)
        put(12'h0A0, 32'h26F7_0001);   // addiu s7, s7, 1     (fall-through)
        // T6
        put(12'h0A4, 32'h4018_8001);   // mfc0  t8, Config1
        put(12'h0B0, jmp(12'h0B0));    // done: j done
        // General exception vector (BEV = 1): record Cause, skip the faulting instruction
        put(12'h380, 32'h401B_6800);   // mfc0  k1, Cause
        put(12'h384, 32'h401A_7000);   // mfc0  k0, EPC
        put(12'h390, 32'h275A_0004);   // addiu k0, k0, 4
        put(12'h394, 32'h409A_7000);   // mtc0  k0, EPC
        put(12'h398, 32'h0360_C825);   // or    t9, k1, zero
        put(12'h3A0, 32'h4200_0018);   // eret

        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (800) @(posedge clk);

        check(((gpr(17) >> 2) & 32'h1F) == 32'd11, $sformatf("T1: MTC2 with CU2 clear: ExcCode = CpU (Cause %08h)", gpr(17)));
        check(((gpr(17) >> 28) & 32'h3) == 32'd2,  $sformatf("T1: Cause.CE = 2 (Cause %08h)", gpr(17)));
        check(wr_count == 5,                        $sformatf("T1-T5: five CP2 writes, none from the unusable MTC2 (%0d)", wr_count));
        check(gpr(10) == 32'h1234,                  $sformatf("T2: MTC2/MFC2: t2 = 0x1234 (%08h)", gpr(10)));
        check(cc[7] == 32'h55 && gpr(12) == 32'h55, $sformatf("T2: CTC2/CFC2: t4 = 0x55 (%08h)", gpr(12)));
        check(cd[6] == 32'h77 && gpr(14) == 32'h77, $sformatf("T3: LWC2 then MFC2: t6 = 0x77 (%08h)", gpr(14)));
        check(dmem[1] == 32'h1234 && gpr(15) == 32'h1234, $sformatf("T3: SWC2 stored data reg 5: t7 = 0x1234 (%08h)", gpr(15)));
        check(cmd_count == 1,                       $sformatf("T4: one command issued (%0d)", cmd_count));
        check(gpr(18) == 32'hBB,                    $sformatf("T4: MFC2 after the command: s2 = 0xBB (%08h)", gpr(18)));
        check(hold_cycles >= 5,                     $sformatf("T4: the MFC2 waited in EX while busy (%0d cycles)", hold_cycles));
        check(gpr(19) == 32'd1,                     $sformatf("T5: BC2T delay slot ran once: s3 = 1 (%0d)", gpr(19)));
        check(gpr(20) == 32'd0,                     $sformatf("T5: BC2T skipped words not run: s4 = 0 (%0d)", gpr(20)));
        check(gpr(21) == 32'd1,                     $sformatf("T5: BC2T target ran once: s5 = 1 (%0d)", gpr(21)));
        check(gpr(22) == 32'd1,                     $sformatf("T5: BC2F delay slot ran once: s6 = 1 (%0d)", gpr(22)));
        check(gpr(23) == 32'd1,                     $sformatf("T5: BC2F not taken, fall-through ran: s7 = 1 (%0d)", gpr(23)));
        check(gpr(24)[6] == 1'b1,                   $sformatf("T6: Config1.C2 = 1 (Config1 %08h)", gpr(24)));

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else $fatal(1, "mips32_1_cop2_tb: checks failed");
        $finish;
    end
endmodule
`default_nettype wire
