// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_r2_tb.sv
// Module:  mips32_1_r2_tb
// Directed check of the MIPS32 Release 2 control instructions (FEAT-051 step 2) that
// the UVM bench cannot drive. One program, run from an AHB-Lite ROM at 0xBFC0_0000:
//   T1  Config.AR = 1 (Release 2)
//   T2  EI and DI return Status in rt and set Status.IE to 1 and 0
//   T3  WAIT holds the core with o_sleep high and nothing retiring until an enabled
//       interrupt arrives; the interrupt is taken at the next instruction (EPC = the
//       word after WAIT), and ERET resumes there
//   T4  EHB: an MTC0 that sets Status.CU1, then EHB, then MFC1 takes no Coprocessor
//       Unusable (the CP0 hazard is one instruction)
//   T5  JR.HB drops the fetch line buffer: a word rewritten after its line was
//       buffered is fetched afresh at the jump's target
//   T6  a plain JR to the same place in another line runs the buffered copy (the
//       buffer is kept without the hazard barrier)
// The ROM is rewritten by the bench in T5/T6, standing in for another master changing
// code; the core sees the new word only by fetching it again.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_r2_tb #(parameter bit FULL = 1'b0,         // every 4KEc option built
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
    logic        sleep;
    logic [5:0]  irq = 6'b0;

    logic [31:0] rom [0:ROM_WORDS-1];

    // Register numbers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, T4 = 12, T5 = 13, T6 = 14, T7 = 15;
    localparam int S0 = 16, S2 = 18, S5 = 21, S6 = 22, S7 = 23, T8 = 24, T9 = 25, K0 = 26, K1 = 27;

    // Code offsets (byte offsets from 0xBFC0_0000)
    localparam int WAIT_AT = 12'h030;
    localparam int HB_LINE = 12'h060;   // JR.HB at +0, delay slot +4, target +8
    localparam int JR_LINE = 12'h080;   // JR    at +0, delay slot +4, target +8
    localparam int DONE_AT = 12'h090;

    // Instruction ROM, no wait states
    logic        dph = 1'b0;
    logic [31:0] dph_addr = '0;
    assign i_HREADY = 1'b1;
    assign i_HRDATA = dph ? rom[((dph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        dph      <= i_HSEL && i_HTRANS[1];
        dph_addr <= i_HADDR;
    end

    // T5/T6: once the target word has been read into the line buffer, rewrite it
    bit hb_rewritten = 1'b0, jr_rewritten = 1'b0;
    always @(posedge clk) begin
        if (dph && (dph_addr == ROM_BASE + HB_LINE + 8) && !hb_rewritten) begin
            rom[(HB_LINE + 8) / 4] <= addiu(S5, ZERO, 16'd2);
            hb_rewritten <= 1'b1;
        end
        if (dph && (dph_addr == ROM_BASE + JR_LINE + 8) && !jr_rewritten) begin
            rom[(JR_LINE + 8) / 4] <= addiu(S6, ZERO, 16'd2);
            jr_rewritten <= 1'b1;
        end
    end

    // No data accesses in this program
    wire [31:0] d_HRDATA = 32'h0;

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE),
               .EJTAG(FULL), .MIPS16(FULL), .SMALL_PAGES(FULL), .SHADOW_SETS(FULL ? 4 : 1), .N(FULL ? 32 : 16)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(irq), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(),
        .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(),
        .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(sleep),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-------------------------------------------------------------------------
    // Encoders
    //-------------------------------------------------------------------------
    function automatic logic [31:0] addiu(input int rt, rs, input logic [15:0] imm);
        return {6'h09, rs[4:0], rt[4:0], imm};
    endfunction
    function automatic logic [31:0] ori(input int rt, rs, input logic [15:0] imm);
        return {6'h0D, rs[4:0], rt[4:0], imm};
    endfunction
    function automatic logic [31:0] andi(input int rt, rs, input logic [15:0] imm);
        return {6'h0C, rs[4:0], rt[4:0], imm};
    endfunction
    function automatic logic [31:0] lui(input int rt, input logic [15:0] imm);
        return {6'h0F, 5'd0, rt[4:0], imm};
    endfunction
    function automatic logic [31:0] or_(input int rd, rs, rt);
        return {6'h00, rs[4:0], rt[4:0], rd[4:0], 5'd0, 6'h25};
    endfunction
    function automatic logic [31:0] mtc0(input int rt, rd);
        return {6'h10, 5'h04, rt[4:0], rd[4:0], 11'd0};
    endfunction
    function automatic logic [31:0] mfc0(input int rt, rd, input logic [2:0] sel = 3'd0);
        return {6'h10, 5'h00, rt[4:0], rd[4:0], 8'd0, sel};
    endfunction
    function automatic logic [31:0] mfc1(input int rt, fs);
        return {6'h11, 5'h00, rt[4:0], fs[4:0], 11'd0};
    endfunction
    function automatic logic [31:0] di_ei(input int rt, input logic sc);
        return {6'h10, 5'h0B, rt[4:0], 5'd12, 5'd0, sc, 5'd0};
    endfunction
    function automatic logic [31:0] jr(input int rs, input logic hb);
        return {6'h00, rs[4:0], 5'd0, 5'd0, hb, 4'd0, 6'h08};
    endfunction
    function automatic logic [31:0] beq(input int rs, rt, input logic [15:0] off);
        return {6'h04, rs[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] jmp(input int to);
        return 32'h0800_0000 | (((32'hBFC0_0000 + 32'(to)) >> 2) & 32'h03FF_FFFF);
    endfunction
    localparam logic [31:0] NOP  = 32'h0000_0000;
    localparam logic [31:0] EHB  = 32'h0000_00C0;
    localparam logic [31:0] WAIT = 32'h4200_0020;
    localparam logic [31:0] ERET = 32'h4200_0018;

    task automatic put(input int at, input logic [31:0] w);
        rom[at / 4] = w;
    endtask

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

    //-------------------------------------------------------------------------
    // T3: raise IP2 once WAIT has slept for a while; drop it when it is taken
    //-------------------------------------------------------------------------
    int  sleep_cycles = 0, sleep_max_run = 0, sleep_run = 0;
    int  retired_while_asleep = 0;
    bit  irq_done = 1'b0;
    always @(posedge clk) begin
        if (rst_n) begin
            if (sleep) begin
                sleep_cycles <= sleep_cycles + 1;
                sleep_run    <= sleep_run + 1;
                if (sleep_run + 1 > sleep_max_run) sleep_max_run <= sleep_run + 1;
                if (gpr(S2) != 32'h0) retired_while_asleep <= retired_while_asleep + 1;
            end else
                sleep_run <= 0;
            if (sleep && (sleep_run == 30) && !irq_done) irq <= 6'b000001;
            if (u_dut.exception_req && u_dut.exc_int) begin
                irq      <= 6'b0;
                irq_done <= 1'b1;
            end
        end
    end

    initial begin
        foreach (rom[i]) rom[i] = NOP;
        // Status = BEV (ERL cleared, so ERET returns to EPC)
        put(12'h000, lui(T0, 16'h0040));
        put(12'h004, mtc0(T0, 12));
        // T1
        put(12'h00C, mfc0(S0, 16));                 // Config
        // T2: Status = BEV | IM2, IE = 0
        put(12'h010, ori(T0, T0, 16'h0400));
        put(12'h014, mtc0(T0, 12));
        put(12'h01C, di_ei(T1, 1'b1));              // EI t1
        put(12'h020, di_ei(T2, 1'b0));              // DI t2
        put(12'h024, mfc0(T3, 12));                 // Status
        // T3
        put(12'h028, di_ei(ZERO, 1'b1));            // EI
        put(WAIT_AT,     WAIT);
        put(WAIT_AT + 4, addiu(S2, ZERO, 16'd1));   // the interrupt is taken here
        put(WAIT_AT + 8, di_ei(ZERO, 1'b0));        // DI
        // T4: CU1 | BEV, EHB, MFC1
        put(12'h03C, lui(T0, 16'h2040));
        put(12'h040, mtc0(T0, 12));
        put(12'h044, EHB);
        put(12'h048, mfc1(T4, 0));
        // T5: JR.HB to HB_LINE + 8
        put(12'h050, lui(T5, 16'hBFC0));
        put(12'h054, ori(T5, T5, 16'(HB_LINE + 8)));
        put(HB_LINE,     jr(T5, 1'b1));
        put(HB_LINE + 8, addiu(S5, ZERO, 16'd1));   // rewritten to 2 once buffered
        // T6: plain JR to JR_LINE + 8
        put(12'h070, lui(T6, 16'hBFC0));
        put(12'h074, ori(T6, T6, 16'(JR_LINE + 8)));
        put(JR_LINE,     jr(T6, 1'b0));
        put(JR_LINE + 8, addiu(S6, ZERO, 16'd1));   // rewritten to 2 once buffered
        put(DONE_AT - 4, addiu(T7, ZERO, 16'h0055)); // end marker
        put(DONE_AT, jmp(DONE_AT));                 // done: j done
        // General exception vector (BEV = 1, Cause.IV = 0): count, record EPC and Cause;
        // return to EPC for an interrupt, to the next word for anything else.
        put(12'h380, mfc0(K1, 13));
        put(12'h384, mfc0(K0, 14));
        put(12'h388, addiu(S7, S7, 16'd1));
        put(12'h38C, or_(T8, K0, ZERO));
        put(12'h390, or_(T9, K1, ZERO));
        put(12'h394, andi(K1, K1, 16'h007C));
        put(12'h398, beq(K1, ZERO, 16'd3));         // to 0x3A8
        put(12'h3A0, addiu(K0, K0, 16'd4));
        put(12'h3A4, mtc0(K0, 14));
        put(12'h3AC, ERET);

        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (1500) @(posedge clk);

        // T1
        check(gpr(S0)[12:10] == 3'd1, $sformatf("T1 Config.AR = 1 (Config = %08h)", gpr(S0)));
        // T2
        check(gpr(T1) == 32'h0040_0400, $sformatf("T2 EI returns Status with IE = 0 (%08h)", gpr(T1)));
        check(gpr(T2) == 32'h0040_0401, $sformatf("T2 DI returns Status with IE = 1 (%08h)", gpr(T2)));
        check(gpr(T3) == 32'h0040_0400, $sformatf("T2 Status.IE = 0 after DI (%08h)", gpr(T3)));
        // T3
        check(sleep_max_run >= 30, $sformatf("T3 WAIT held o_sleep for %0d cycles", sleep_max_run));
        check(retired_while_asleep == 0, "T3 the word after WAIT did not run while asleep");
        check(irq_done, "T3 the interrupt was taken");
        check(gpr(T8) == 32'hBFC0_0000 + WAIT_AT + 4,
              $sformatf("T3 EPC = the word after WAIT (%08h)", gpr(T8)));
        check(gpr(T9)[6:2] == 5'd0, $sformatf("T3 Cause.ExcCode = Int (Cause = %08h)", gpr(T9)));
        check(gpr(S2) == 32'd1, "T3 execution resumed after WAIT");
        check(!sleep, "T3 o_sleep low after the wake-up");
        // T4
        check(gpr(S7) == 32'd1, $sformatf("T4 MFC1 after MTC0 Status + EHB took no exception (%0d taken)", gpr(S7)));
        // T5, T6
        check(hb_rewritten && gpr(S5) == 32'd2,
              $sformatf("T5 JR.HB fetched the rewritten target (s5 = %0d)", gpr(S5)));
        check(jr_rewritten && gpr(S6) == 32'd1,
              $sformatf("T6 plain JR ran the buffered target (s6 = %0d)", gpr(S6)));
        check(gpr(T7) == 32'h55, "program reached its end");

        $display("[mips32_1_r2_tb] %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0) $display("[mips32_1_r2_tb] SIMULATION PASS");
        else                 $display("[mips32_1_r2_tb] SIMULATION FAIL");
        $finish;
    end
endmodule : mips32_1_r2_tb
`default_nettype wire
