// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        watchdog_tb.sv
// Description: Directed, self-checking testbench for `watchdog`, with injected failures.
//
//   Part A: watchdog alone (CW 16, PS 0, RST_PULSE 4, TIMEOUT 100, BITE 50, reference
//           clock 20 ns): disabled, bark and bite timing, keep-alive servicing, service
//           during bark, wrong keys, window violation, debug freeze, status clearing,
//           lock.
//   Part B: a second watchdog with PS 2: timeouts count 4-cycle ticks.
//   Part C: the watchdog driving clock_reset_controller's i_wdt_rst_req: a hung
//           system (never serviced) is reset with cause WDT and the watchdog's status
//           survives; once the software services it, no further reset.

`timescale 1ns/1ps
`default_nettype none
/* verilator lint_off DECLFILENAME */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off PINCONNECTEMPTY */

// Simple APB master for the 8-bit-address, 32-bit-data slaves in this bench
module wdt_apb_bfm (
    input  wire        i_clk,
    output logic       o_psel,
    output logic       o_penable,
    output logic       o_pwrite,
    output logic [7:0] o_paddr,
    output logic [31:0] o_pwdata,
    input  wire [31:0] i_prdata,
    input  wire        i_pslverr
);
    initial begin o_psel = 0; o_penable = 0; o_pwrite = 0; o_paddr = 0; o_pwdata = 0; end

    task automatic write(input logic [7:0] adr, input logic [31:0] dat, output bit err);
        @(posedge i_clk); #1ns;
        o_psel = 1; o_penable = 0; o_pwrite = 1; o_paddr = adr; o_pwdata = dat;
        @(posedge i_clk); #1ns;
        o_penable = 1;
        #1ns err = i_pslverr;
        @(posedge i_clk); #1ns;                 // write takes effect on this edge
        o_psel = 0; o_penable = 0; o_pwrite = 0;
    endtask

    task automatic read(input logic [7:0] adr, output logic [31:0] dat, output bit err);
        @(posedge i_clk); #1ns;
        o_psel = 1; o_penable = 0; o_pwrite = 0; o_paddr = adr;
        @(posedge i_clk); #1ns;
        o_penable = 1;
        #1ns; dat = i_prdata; err = i_pslverr;
        @(posedge i_clk); #1ns;
        o_psel = 0; o_penable = 0;
    endtask
endmodule : wdt_apb_bfm

module watchdog_tb;

    localparam logic [7:0] A_ID = 8'h00, A_CTRL = 8'h04, A_TIMEOUT = 8'h08, A_BITE = 8'h0C,
                           A_WINDOW = 8'h10, A_SERVICE = 8'h14, A_COUNT = 8'h18,
                           A_STATUS = 8'h1C;
    localparam logic [31:0] EN = 32'h1, WIN = 32'h2, FREEZE = 32'h4, IRQEN = 32'h8,
                            LOCK = 32'h8000_0000;
    localparam int T_A = 100, B_A = 50, PULSE = 4;

    logic clk;
    initial clk = 1'b0;
    always #10ns clk = ~clk;

    int fail_count = 0;
    int pass_count = 0;

    task automatic check(input bit cond, input string label);
        if (!cond) begin $display("FAIL %s (t=%0t)", label, $time); fail_count++; end
        else       begin $display("PASS %s", label); pass_count++; end
    endtask

    //=================================================================================
    // Part A and B DUTs
    //=================================================================================
    logic        rst_n;
    logic        halt;
    wire         a_psel, a_pen, a_pwr, b_psel, b_pen, b_pwr;
    wire  [7:0]  a_padr, b_padr;
    wire  [31:0] a_pwd, a_prd, b_pwd, b_prd;
    wire         a_err, b_err, a_rdy, b_rdy;
    wire         a_irq, a_rst, b_irq, b_rst;

    watchdog #(.CW(16), .PS(0), .RST_PULSE(PULSE), .TIMEOUT_DEFAULT(T_A),
               .BITE_DEFAULT(B_A)) u_a (
        .i_clk(clk), .i_rst_n(rst_n), .i_dbg_halt(halt),
        .i_psel(a_psel), .i_penable(a_pen), .i_pwrite(a_pwr), .i_paddr(a_padr),
        .i_pwdata(a_pwd), .o_pready(a_rdy), .o_prdata(a_prd), .o_pslverr(a_err),
        .o_irq(a_irq), .o_rst_req(a_rst));
    wdt_apb_bfm bfm_a (clk, a_psel, a_pen, a_pwr, a_padr, a_pwd, a_prd, a_err);

    watchdog #(.CW(16), .PS(2), .RST_PULSE(PULSE), .TIMEOUT_DEFAULT(20),
               .BITE_DEFAULT(10)) u_b (
        .i_clk(clk), .i_rst_n(rst_n), .i_dbg_halt(1'b0),
        .i_psel(b_psel), .i_penable(b_pen), .i_pwrite(b_pwr), .i_paddr(b_padr),
        .i_pwdata(b_pwd), .o_pready(b_rdy), .o_prdata(b_prd), .o_pslverr(b_err),
        .o_irq(b_irq), .o_rst_req(b_rst));
    wdt_apb_bfm bfm_b (clk, b_psel, b_pen, b_pwr, b_padr, b_pwd, b_prd, b_err);

    // Reset-request pulse monitor for part A
    int a_rst_pulses;
    int a_rst_len;
    int a_rst_cur;
    initial begin a_rst_pulses = 0; a_rst_len = 0; a_rst_cur = 0; end
    always @(posedge clk) begin
        if (a_rst) a_rst_cur <= a_rst_cur + 1;
        else if (a_rst_cur != 0) begin
            a_rst_pulses <= a_rst_pulses + 1;
            a_rst_len    <= a_rst_cur;
            a_rst_cur    <= 0;
        end
    end

    //=================================================================================
    // Part C: watchdog + clock_reset_controller
    //=================================================================================
    logic        por_n;
    logic        src0;
    wire         c_ref_rst_n;
    wire         c_clk_sys, c_ready;
    wire  [2:0]  c_dom_rst_n;
    wire  [5:0]  c_cause;
    wire         c_wdt_rst;
    wire         w_psel, w_pen, w_pwr, r_psel, r_pen, r_pwr;
    wire  [7:0]  w_padr, r_padr;
    wire  [31:0] w_pwd, w_prd, r_pwd, r_prd;
    wire         w_err, r_err, w_rdy, r_rdy, w_irq;

    initial src0 = 1'b0;
    always #5ns src0 = ~src0;

    // The watchdog's reset comes from the power-on reset only, so its status and
    // configuration survive the reset it requests.
    reset_synchronizer #(.STAGES(3)) u_c_rst (
        .i_clk(clk), .i_async_rst_n(por_n), .o_rst_n(c_ref_rst_n));

    watchdog #(.CW(16), .PS(0), .RST_PULSE(PULSE), .EN_AT_RESET(1'b1),
               .TIMEOUT_DEFAULT(300), .BITE_DEFAULT(100)) u_c_wdt (
        .i_clk(clk), .i_rst_n(c_ref_rst_n), .i_dbg_halt(1'b0),
        .i_psel(w_psel), .i_penable(w_pen), .i_pwrite(w_pwr), .i_paddr(w_padr),
        .i_pwdata(w_pwd), .o_pready(w_rdy), .o_prdata(w_prd), .o_pslverr(w_err),
        .o_irq(w_irq), .o_rst_req(c_wdt_rst));
    wdt_apb_bfm bfm_w (clk, w_psel, w_pen, w_pwr, w_padr, w_pwd, w_prd, w_err);

    clock_reset_controller #(.NCLK(2), .NDOM(3), .POR_HOLD(8), .RST_HOLD(4),
                             .QTO_DEFAULT(64), .REL_TIMEOUT(64)) u_c_crc (
        .i_clk_ref(clk), .i_por_n(por_n),
        .i_src_clk({src0, src0}), .i_src_ok(2'b01), .o_clk_sys(c_clk_sys),
        .i_dom_clk({3{c_clk_sys}}), .o_dom_rst_n(c_dom_rst_n),
        .o_quiesce_req(), .i_quiesce_ack(3'b111),
        .i_ext_rst_n(1'b1), .i_wdt_rst_req(c_wdt_rst), .i_dbg_rst_req(1'b0),
        .i_psel(r_psel), .i_penable(r_pen), .i_pwrite(r_pwr), .i_paddr(r_padr),
        .i_pwdata(r_pwd), .o_pready(r_rdy), .o_prdata(r_prd), .o_pslverr(r_err),
        .o_rst_cause(c_cause), .o_ready(c_ready));
    wdt_apb_bfm bfm_r (clk, r_psel, r_pen, r_pwr, r_padr, r_pwd, r_prd, r_err);

    int c_sys_resets;
    initial c_sys_resets = 0;
    /* verilator lint_off BLKSEQ */
    always @(negedge c_dom_rst_n[0]) c_sys_resets++;
    /* verilator lint_on BLKSEQ */

    //=================================================================================
    // Helpers
    //=================================================================================
    task automatic a_wr(input logic [7:0] adr, input logic [31:0] dat);
        bit err;
        bfm_a.write(adr, dat, err);
        if (err) begin $display("FAIL A write 0x%02h: PSLVERR", adr); fail_count++; end
    endtask

    task automatic a_rd(input logic [7:0] adr, output logic [31:0] dat);
        bit err;
        bfm_a.read(adr, dat, err);
        if (err) begin $display("FAIL A read 0x%02h: PSLVERR", adr); fail_count++; end
    endtask

    task automatic a_service();
        a_wr(A_SERVICE, 32'hA5);
        a_wr(A_SERVICE, 32'h5A);
    endtask

    // Cycles until sig goes high (checked just after each rising edge)
    typedef enum int {SIG_A_IRQ, SIG_A_RST, SIG_B_IRQ} sig_t;
    function automatic bit sig_val(input sig_t which);
        case (which)
            SIG_A_IRQ: return a_irq;
            SIG_A_RST: return a_rst;
            default:   return b_irq;
        endcase
    endfunction

    task automatic cycles_until(input sig_t which, input int limit, output int n);
        n = 0;
        while (!sig_val(which) && n < limit) begin @(posedge clk); #1ns; n++; end
    endtask

    //=================================================================================
    // Test sequence
    //=================================================================================
    initial begin : TEST_SEQUENCE
        logic [31:0] dat;
        bit          err;
        int          n, p0;

        rst_n = 1'b0; halt = 1'b0; por_n = 1'b0;
        repeat (4) @(posedge clk);
        #1ns rst_n = 1'b1;

        //------------------------------------------------------------------ A1
        a_rd(A_ID, dat);
        check(dat == 32'h5744_0010, $sformatf("ID = 0x%08h", dat));
        a_rd(A_TIMEOUT, dat); check(dat == T_A, "TIMEOUT default");
        a_rd(A_BITE, dat);    check(dat == B_A, "BITE default");
        a_rd(A_CTRL, dat);    check(dat == 0, "disabled out of reset (EN_AT_RESET 0)");
        repeat (300) @(posedge clk);
        a_rd(A_COUNT, dat);
        check(dat == 0 && !a_irq && a_rst_pulses == 0, "disabled: no count, no bark, no bite");

        //------------------------------------------------------------------ A2
        a_wr(A_CTRL, EN | IRQEN);
        a_service();                            // defines the start of the period
        cycles_until(SIG_A_IRQ, 1000, n);
        check(n >= T_A - 1 && n <= T_A + 1, $sformatf("bark after %0d cycles (TIMEOUT %0d)",
                                                    n, T_A));
        a_rd(A_STATUS, dat);
        check(dat[0] && dat[4], $sformatf("STATUS: bark pending, stage 2 (0x%08h)", dat));
        cycles_until(SIG_A_RST, 1000, n);
        check(n >= B_A - 8 && n <= B_A + 1, $sformatf("bite %0d cycles after the bark read",
                                                    n));
        repeat (PULSE + 3) @(posedge clk);
        check(a_rst_pulses == 1 && a_rst_len == PULSE,
              $sformatf("one reset request, %0d cycles long", a_rst_len));
        a_rd(A_STATUS, dat);
        check(dat[3:0] == 4'b0010 && dat[15:8] == 1,
              $sformatf("STATUS: bit on timeout, 1 bite, bark cleared (0x%08h)", dat));
        check(!a_irq, "interrupt cleared by the bite");

        //------------------------------------------------------------------ A3
        p0 = a_rst_pulses;
        repeat (15) begin
            a_service();
            repeat (60) @(posedge clk);
        end
        check(a_rst_pulses == p0 && !a_irq, "serviced every ~70 cycles: no bark, no bite");

        //------------------------------------------------------------------ A4
        a_service();
        cycles_until(SIG_A_IRQ, 1000, n);
        a_service();
        #1ns;
        check(!a_irq, "service during bark clears the interrupt");
        repeat (B_A + 20) @(posedge clk);
        check(a_rst_pulses == p0, "service during bark prevents the bite");

        //------------------------------------------------------------------ A5
        a_wr(A_STATUS, 32'h1_000F);
        a_rd(A_STATUS, dat);
        check(dat == 0, "STATUS clears on write-1, bit 16 clears the bite count");
        a_wr(A_SERVICE, 32'h11);
        repeat (PULSE + 3) @(posedge clk);
        a_rd(A_STATUS, dat);
        check(a_rst_pulses == p0 + 1 && dat[3:0] == 4'b0100,
              $sformatf("wrong first key: immediate bite, cause BADKEY (0x%08h)", dat));
        a_wr(A_SERVICE, 32'h5A);                // second key without the first
        repeat (PULSE + 3) @(posedge clk);
        a_rd(A_STATUS, dat);
        check(a_rst_pulses == p0 + 2 && dat[15:8] == 2,
              $sformatf("second key alone: bite, 2 bites counted (0x%08h)", dat));
        a_wr(A_SERVICE, 32'hA5);
        a_wr(A_SERVICE, 32'hA5);                // first key twice
        repeat (PULSE + 3) @(posedge clk);
        check(a_rst_pulses == p0 + 3, "first key twice: bite");
        a_wr(A_STATUS, 32'h1_000F);

        //------------------------------------------------------------------ A6
        a_wr(A_WINDOW, 32'd60);
        a_wr(A_CTRL, EN | IRQEN | WIN);
        p0 = a_rst_pulses;
        a_service();                            // early: the count is near 0
        repeat (PULSE + 3) @(posedge clk);
        a_rd(A_STATUS, dat);
        check(a_rst_pulses == p0 + 1 && dat[3:0] == 4'b1000,
              $sformatf("service inside the window: bite, cause EARLY (0x%08h)", dat));
        repeat (70) @(posedge clk);             // past the window
        a_service();
        repeat (20) @(posedge clk);
        check(a_rst_pulses == p0 + 1, "service after the window: accepted");
        a_wr(A_STATUS, 32'h1_000F);
        a_wr(A_CTRL, EN | IRQEN);

        //------------------------------------------------------------------ A7
        a_wr(A_CTRL, EN | IRQEN | FREEZE);
        halt = 1'b1;
        a_service();
        repeat (3 * T_A) @(posedge clk);
        a_rd(A_COUNT, dat);
        check(!a_irq && dat < 4, $sformatf("frozen while halted (COUNT %0d)", dat));
        halt = 1'b0;
        cycles_until(SIG_A_IRQ, 1000, n);
        check(n >= T_A - 8 && n <= T_A + 4, $sformatf("counts again after halt (%0d)", n));
        a_service();
        a_wr(A_CTRL, EN | IRQEN);
        a_wr(A_STATUS, 32'h1_000F);

        //------------------------------------------------------------------ A8
        a_wr(A_CTRL, EN | IRQEN | LOCK);
        bfm_a.write(A_TIMEOUT, 32'd5, err);
        a_rd(A_TIMEOUT, dat);
        check(err && dat == T_A, "locked: TIMEOUT write refused with PSLVERR");
        bfm_a.write(A_CTRL, 32'h0, err);
        a_rd(A_CTRL, dat);
        check(err && dat == (EN | IRQEN | LOCK), "locked: cannot disable");
        bfm_a.read(8'h20, dat, err);
        check(err, "unmapped read: PSLVERR");
        bfm_a.write(A_ID, 32'h0, err);
        check(err, "write to ID: PSLVERR");
        a_service();

        //------------------------------------------------------------------ B
        begin
            bit e;
            bfm_b.write(A_CTRL, EN | IRQEN, e);
            bfm_b.write(A_SERVICE, 32'hA5, e);
            bfm_b.write(A_SERVICE, 32'h5A, e);
            cycles_until(SIG_B_IRQ, 1000, n);
            check(n >= 4 * 20 - 4 && n <= 4 * 20 + 4,
                  $sformatf("PS 2: bark after %0d cycles (20 ticks of 4)", n));
            bfm_b.read(A_ID, dat, e);
            check(dat[15:8] == 2, "PS reported in ID");
        end

        //------------------------------------------------------------------ C
        // Hung system: nothing services the watchdog after power-on
        por_n = 1'b0;
        repeat (10) @(posedge clk);
        #1ns por_n = 1'b1;
        n = 0;
        while (!c_ready && n < 2000) begin @(posedge clk); n++; end
        check(c_ready && c_cause == 6'b000001, "C: system up after power-on");
        begin
            bit e;
            bfm_r.write(8'h0C, 32'h3F, e);      // clear RST_CAUSE
        end
        p0 = c_sys_resets;
        n = 0;
        while (c_sys_resets == p0 && n < 2000) begin @(posedge clk); n++; end
        check(c_sys_resets == p0 + 1, $sformatf("C: hung system reset by the watchdog (%0d cycles)",
                                                n));
        n = 0;
        while (!c_ready && n < 2000) begin @(posedge clk); n++; end
        check(c_ready && c_cause == 6'b000100,
              $sformatf("C: controller records cause WDT (0x%02h)", c_cause));
        begin
            bit e;
            bfm_w.read(A_STATUS, dat, e);
            check(dat[3:0] == 4'b0010 && dat[15:8] == 1,
                  $sformatf("C: watchdog status survives the reset (0x%08h)", dat));
            // Software is back: it services the watchdog regularly
            p0 = c_sys_resets;
            repeat (10) begin
                bfm_w.write(A_SERVICE, 32'hA5, e);
                bfm_w.write(A_SERVICE, 32'h5A, e);
                repeat (150) @(posedge clk);
            end
            check(c_sys_resets == p0 && !w_irq, "C: serviced system is not reset again");
        end

        //------------------------------------------------------------------ done
        if (fail_count == 0) $display("[WATCHDOG_TB] ALL %0d CHECKS PASSED", pass_count);
        else                 $display("[WATCHDOG_TB] %0d CHECK(S) FAILED, %0d passed",
                                      fail_count, pass_count);
        $finish;
    end : TEST_SEQUENCE

    initial begin
        #2ms;
        $display("[WATCHDOG_TB] TIMEOUT");
        $finish;
    end

endmodule : watchdog_tb

`default_nettype wire
