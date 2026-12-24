// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_refill_tb.sv
// Module:  mips32_1_refill_tb
// Directed check of instruction-line refills (BUG-028). Three cores run the same
// branch-free program from an AHB-Lite instruction ROM with 0, 1 and 3 wait states
// per data phase (data port tied off). The program puts GPR writes on both sides of
// line boundaries: the lui/addiu pair of `la t0, ...` ending a line, a counter
// increment as the first word of the next line (the word the refill was started
// for), a read of t0 right after the refill, and a second pair across the next
// boundary. Each register must end with its value and the core must commit exactly
// one GPR write per instruction: a stale instruction re-executing while a line
// refills, or the refilled word executing twice, both add writes.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_refill_env #(parameter int W = 0, parameter bit FULL = 1'b0, parameter bit ADDRESS_PIPE = 1'b0) (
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

    // Committed GPR writes (register 0 excluded)
    int gpr_writes = 0, t0_writes = 0;
    always @(posedge clk) if (rst_n && u_dut.wb_c_val && u_dut.wb_c_adr != 5'd0) begin
        gpr_writes++;
        if (u_dut.wb_c_adr == 5'd8) t0_writes++;
    end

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

    initial begin
        done = 0; pass_count = 0; fail_count = 0;
        foreach (rom[i]) rom[i] = 32'h0000_0000;          // nop
        rom[0] = 32'h0000_0000;   // 0x00 nop
        rom[1] = 32'h0000_0000;   // 0x04 nop
        rom[2] = 32'h3C08_BFC0;   // 0x08 lui   t0, 0xBFC0         } la t0, 0xBFC00598
        rom[3] = 32'h2508_0598;   // 0x0C addiu t0, t0, 1432       }   (last word of line 0)
        rom[4] = 32'h2529_0001;   // 0x10 addiu t1, t1, 1           first word of line 1
        rom[5] = 32'h0100_5021;   // 0x14 addu  t2, t0, zero        t0 right after the refill
        rom[6] = 32'h0000_0000;   // 0x18 nop
        rom[7] = 32'h256B_0007;   // 0x1C addiu t3, t3, 7           last word of line 1
        rom[8] = 32'h016B_6021;   // 0x20 addu  t4, t3, t3          first word of line 2
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (400) @(posedge clk);
        check(gpr(8)  == 32'hBFC0_0598, $sformatf("t0 = la result BFC00598 (%08h)", gpr(8)));
        check(t0_writes == 2,           $sformatf("t0 written once by lui, once by addiu (%0d writes)", t0_writes));
        check(gpr(9)  == 32'd1,         $sformatf("refilled word executes once: t1 = 1 (%0d)", gpr(9)));
        check(gpr(10) == 32'hBFC0_0598, $sformatf("t0 read right after the refill: t2 = BFC00598 (%08h)", gpr(10)));
        check(gpr(11) == 32'd7 && gpr(12) == 32'd14,
              $sformatf("second boundary: t3 = 7, t4 = 14 (%0d, %0d)", gpr(11), gpr(12)));
        check(gpr_writes == 6,          $sformatf("one GPR write per instruction: 6 (%0d)", gpr_writes));
        done = 1;
    end
endmodule

module mips32_1_refill_tb #(parameter bit FULL = 1'b0,         // every 4KEc option built
                            parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    logic done0, done1, done3;
    int   pass0, fail0, pass1, fail1, pass3, fail3;
    mips32_1_refill_env #(.W(0), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w0 (done0, pass0, fail0);
    mips32_1_refill_env #(.W(1), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w1 (done1, pass1, fail1);
    mips32_1_refill_env #(.W(3), .FULL(FULL), .ADDRESS_PIPE(ADDRESS_PIPE)) u_env_w3 (done3, pass3, fail3);

    initial begin
        wait (done0 && done1 && done3);
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass0 + pass1 + pass3, fail0 + fail1 + fail3);
        if ((fail0 + fail1 + fail3) == 0) $display("[TEST] PASSED");
        else $fatal(1, "mips32_1_refill_tb: checks failed");
        $finish;
    end
endmodule
`default_nettype wire
