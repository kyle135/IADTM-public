// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_branch_tb.sv
// Module:  mips32_1_refill_tb
// Directed check of taken branches and jumps whose target is already in, or sits in the
// same 16-byte line as, instruction_memory's line buffer (BUG-032). Three cores run a
// program of small cases from an AHB-Lite ROM with 0, 1 and 3 wait states: a counted
// backward bne in one line, a beq loop exit with a j back, a j to a word two ahead in the
// same line, and a j from mid-line into a mid-line target. Each case leaves counters
// whose values show how many times every instruction executed, including delay slots.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_branch_env #(parameter int W = 0, parameter bit FULL = 1'b0, parameter bit ADDRESS_PIPE = 1'b0) (
    output logic done,
    output int   pass_count,
    output int   fail_count
);
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam int          ROM_WORDS = 1024;      // nops past the program: no branch needed

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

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

    // AHB-Lite slave: a data phase follows each accepted NONSEQ/SEQ address phase and
    // lasts W + 1 cycles
    logic        dph = 1'b0;
    logic [31:0] dph_addr = '0;
    int          wcnt = 0;
    assign i_HREADY = !dph || (wcnt == 0);
    assign i_HRDATA = dph ? rom[((dph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        if (i_HREADY) begin
            dph      <= i_HSEL && i_HTRANS[1];
            dph_addr <= i_HADDR;
            wcnt     <= W;
        end else
            wcnt <= wcnt - 1;
    end

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE),
               .EJTAG(FULL), .MIPS16(FULL), .SMALL_PAGES(FULL), .SHADOW_SETS(FULL ? 4 : 1), .N(FULL ? 32 : 16)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'h0), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'b0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .i_iline_hit(1'b0), .i_iline_data('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] W=%0d %s", W, name);
        end else begin
            fail_count++;
            $display("[FAIL] W=%0d %s", W, name);
        end
    endtask

    function automatic logic [31:0] gpr(input int r);
        return u_dut.u_registers.gpr[r];
    endfunction

    function automatic logic [31:0] addiu(input int rt, input int rs, input int imm);
        return 32'h2400_0000 | (32'(rs) << 21) | (32'(rt) << 16) | (32'(imm) & 32'hFFFF);
    endfunction

    // Branch at byte offset `at` to byte offset `to`
    function automatic logic [31:0] br(input bit ne, input int rs, input int at, input int to);
        return (ne ? 32'h1400_0000 : 32'h1000_0000) | (32'(rs) << 21) |
               (32'((to - (at + 4)) >> 2) & 32'hFFFF);
    endfunction

    function automatic logic [31:0] jmp(input int to);
        return 32'h0800_0000 | (((32'hBFC0_0000 + 32'(to)) >> 2) & 32'h03FF_FFFF);
    endfunction

    task automatic put(input int at, input logic [31:0] w);
        rom[at / 4] = w;
    endtask

    initial begin
        done = 0; pass_count = 0; fail_count = 0;
        foreach (rom[i]) rom[i] = 32'h0000_0000;          // nop
        // A: counted backward bne inside one line; t1 counts the body, t2 runs after it
        put(8'h20, addiu(8, 0, 3));            // t0 = 3
        put(8'h24, addiu(9, 9, 1));            // loop: t1++
        put(8'h28, addiu(8, 8, -1));           // t0--
        put(8'h2C, br(1, 8, 8'h2C, 8'h24));    // bne t0, zero, loop
        put(8'h30, 32'h0);                     //  nop
        put(8'h34, addiu(10, 10, 1));          // t2++
        // B: beq exit forward, j back to the beq; the j's delay slot counts passes in t4
        put(8'h40, addiu(11, 0, 2));           // t3 = 2
        put(8'h44, br(0, 11, 8'h44, 8'h58));   // loop: beq t3, zero, exit
        put(8'h48, 32'h0);                     //  nop
        put(8'h4C, addiu(11, 11, -1));         // t3--
        put(8'h50, jmp(8'h44));                // j loop
        put(8'h54, addiu(12, 12, 1));          //  t4++
        put(8'h58, addiu(13, 13, 1));          // exit: t5++
        // C: j on the first word of a line to a word later in the same line
        put(8'h60, jmp(8'h68 + 8'h4));         // j 0x6C
        put(8'h64, addiu(14, 14, 1));          //  t6++
        put(8'h68, addiu(15, 15, 100));        // skipped (t7)
        put(8'h6C, addiu(24, 24, 1));          // t8++
        // D: j from word 1 of a line to word 1 of another line
        put(8'h84, jmp(8'hA4));                // j 0xA4
        put(8'h88, addiu(16, 16, 1));          //  s0++
        put(8'h8C, addiu(17, 17, 100));        // skipped (s1)
        put(8'hA4, addiu(18, 18, 1));          // s2++
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (600) @(posedge clk);
        check(gpr(9)  == 32'd3,  $sformatf("A: loop body ran 3 times: t1 = 3 (%0d)", gpr(9)));
        check(gpr(8)  == 32'd0,  $sformatf("A: counter reached 0: t0 = 0 (%0d)", gpr(8)));
        check(gpr(10) == 32'd1,  $sformatf("A: fall-through ran once: t2 = 1 (%0d)", gpr(10)));
        check(gpr(11) == 32'd0,  $sformatf("B: t3 counted down to 0 (%0d)", gpr(11)));
        check(gpr(12) == 32'd2,  $sformatf("B: j delay slot ran twice: t4 = 2 (%0d)", gpr(12)));
        check(gpr(13) == 32'd1,  $sformatf("B: beq exit taken once: t5 = 1 (%0d)", gpr(13)));
        check(gpr(14) == 32'd1,  $sformatf("C: delay slot ran once: t6 = 1 (%0d)", gpr(14)));
        check(gpr(15) == 32'd0,  $sformatf("C: skipped word not run: t7 = 0 (%0d)", gpr(15)));
        check(gpr(24) == 32'd1,  $sformatf("C: target ran once: t8 = 1 (%0d)", gpr(24)));
        check(gpr(16) == 32'd1,  $sformatf("D: delay slot ran once: s0 = 1 (%0d)", gpr(16)));
        check(gpr(17) == 32'd0,  $sformatf("D: skipped word not run: s1 = 0 (%0d)", gpr(17)));
        check(gpr(18) == 32'd1,  $sformatf("D: target ran once: s2 = 1 (%0d)", gpr(18)));
        done = 1;
    end
endmodule

module mips32_1_branch_tb #(parameter bit FULL = 1'b0,         // every 4KEc option built
                            parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    logic done0, done1, done3;
    int   pass0, fail0, pass1, fail1, pass3, fail3;
    mips32_1_branch_env #(.W(0), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w0 (done0, pass0, fail0);
    mips32_1_branch_env #(.W(1), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w1 (done1, pass1, fail1);
    mips32_1_branch_env #(.W(3), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w3 (done3, pass3, fail3);

    initial begin
        wait (done0 && done1 && done3);
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass0 + pass1 + pass3, fail0 + fail1 + fail3);
        if ((fail0 + fail1 + fail3) == 0) $display("[TEST] PASSED");
        else $fatal(1, "mips32_1_branch_tb: checks failed");
        $finish;
    end
endmodule
`default_nettype wire
