// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        clock_reset_controller_tb.sv
// Description: Directed, self-checking testbench for `clock_reset_controller`.
//
//   Clocks: reference 20 ns; source 0 10 ns (oscillator); source 1 4 ns (PLL, with a
//   lock input and a stop control); domains 0 and 2 run on o_clk_sys, domain 1 on an
//   independent 7 ns clock that can be stopped.
//
//   A monitor checks every phase of o_clk_sys while domain 0 is out of reset: none
//   may be shorter than half the fastest source period (2 ns). Another records each
//   domain's reset edges, so tests check which domains were reset and in what order.
//   The quiesce responder acknowledges a request 5 reference cycles later for every
//   domain whose ack_en bit is set.

`timescale 1ns/1ps
`default_nettype none

module clock_reset_controller_tb;

    //=================================================================================
    // Parameters
    //=================================================================================
    localparam int NCLK        = 2;
    localparam int NDOM        = 3;
    localparam int QTO_DEFAULT = 64;
    localparam int REL_TIMEOUT = 64;
    localparam real MIN_PHASE  = 2.0 - 0.01;    // ns

    localparam logic [7:0] A_ID      = 8'h00;
    localparam logic [7:0] A_CLK_SEL = 8'h04;
    localparam logic [7:0] A_CLK_STA = 8'h08;
    localparam logic [7:0] A_CAUSE   = 8'h0C;
    localparam logic [7:0] A_SW_RST  = 8'h10;
    localparam logic [7:0] A_RST_STA = 8'h14;
    localparam logic [7:0] A_QTO     = 8'h18;
    localparam logic [7:0] A_FAULT   = 8'h1C;
    localparam logic [31:0] KEY      = 32'h5AFE_0000;

    localparam int C_POR = 0, C_EXT = 1, C_WDT = 2, C_SW = 3, C_DBG = 4, C_LOCK = 5;

    //=================================================================================
    // Signals
    //=================================================================================
    logic             clk_ref;
    logic             por_n;
    logic [NCLK-1:0]  src_clk;
    logic [NCLK-1:0]  src_ok;
    logic             src1_run;
    logic             clk_d1;
    logic             d1_run;
    wire              clk_sys;
    wire  [NDOM-1:0]  dom_clk;
    wire  [NDOM-1:0]  dom_rst_n;
    wire  [NDOM-1:0]  qreq;
    logic [NDOM-1:0]  qack;
    logic [NDOM-1:0]  ack_en;
    logic             ext_rst_n;
    logic             wdt_req;
    logic             dbg_req;
    logic             psel, penable, pwrite;
    logic [7:0]       paddr;
    logic [31:0]      pwdata;
    wire              pready;
    wire  [31:0]      prdata;
    wire              pslverr;
    wire  [5:0]       rst_cause;
    wire              ready;

    int               fail_count = 0;
    int               pass_count = 0;

    assign dom_clk = {clk_sys, clk_d1, clk_sys};

    //=================================================================================
    // DUT
    //=================================================================================
    clock_reset_controller #(
        .NCLK        (NCLK),
        .NDOM        (NDOM),
        .DEFAULT_SRC (0),
        .RST_STAGES  (3),
        .TW          (16),
        .POR_HOLD    (8),
        .RST_HOLD    (4),
        .EXT_FILTER  (4),
        .QTO_DEFAULT (QTO_DEFAULT),
        .REL_TIMEOUT (REL_TIMEOUT),
        .LOCK_RST    (1'b1)
    ) u_dut (
        .i_clk_ref     (clk_ref),
        .i_por_n       (por_n),
        .i_src_clk     (src_clk),
        .i_src_ok      (src_ok),
        .o_clk_sys     (clk_sys),
        .i_dom_clk     (dom_clk),
        .o_dom_rst_n   (dom_rst_n),
        .o_quiesce_req (qreq),
        .i_quiesce_ack (qack),
        .i_ext_rst_n   (ext_rst_n),
        .i_wdt_rst_req (wdt_req),
        .i_dbg_rst_req (dbg_req),
        .i_psel        (psel),
        .i_penable     (penable),
        .i_pwrite      (pwrite),
        .i_paddr       (paddr),
        .i_pwdata      (pwdata),
        .o_pready      (pready),
        .o_prdata      (prdata),
        .o_pslverr     (pslverr),
        .o_rst_cause   (rst_cause),
        .o_ready       (ready)
    );

    //=================================================================================
    // Clocks
    //=================================================================================
    initial begin
        clk_ref = 1'b0; src_clk = '0; clk_d1 = 1'b0;
        src1_run = 1'b1; d1_run = 1'b1;
    end
    always #10ns  clk_ref    = ~clk_ref;
    always #5ns   src_clk[0] = ~src_clk[0];
    always #2ns   if (src1_run) src_clk[1] = ~src_clk[1];
    always #3.5ns if (d1_run)   clk_d1     = ~clk_d1;

    //=================================================================================
    // Monitors
    //=================================================================================
    realtime last_edge;
    int      glitches;
    initial begin last_edge = 0; glitches = 0; end
    always @(clk_sys) begin
        if (dom_rst_n[0] && last_edge > 0 && ($realtime - last_edge) < MIN_PHASE) begin
            glitches++;
            $display("FAIL glitch: o_clk_sys phase %0.3f ns at %0t",
                     $realtime - last_edge, $time);
        end
        last_edge = $realtime;
    end

    /* verilator lint_off BLKSEQ */
    int      fall_cnt [NDOM];
    realtime rise_time[NDOM];
    realtime fall_time[NDOM];
    for (genvar d = 0; d < NDOM; d++) begin : gen_mon
        initial begin fall_cnt[d] = 0; rise_time[d] = 0; fall_time[d] = 0; end
        always @(negedge dom_rst_n[d]) begin fall_cnt[d]++; fall_time[d] = $realtime; end
        always @(posedge dom_rst_n[d]) rise_time[d] = $realtime;
    end

    int      qreq_rises;
    realtime qack_time [NDOM];
    logic [NDOM-1:0] qreq_d;
    initial begin qreq_rises = 0; qreq_d = '0; end
    always @(posedge clk_ref) begin
        if ((qreq & ~qreq_d) != 0) qreq_rises++;
        qreq_d <= qreq;
    end

    // Quiesce responder: ack 5 reference cycles after the request; drop with it
    for (genvar d = 0; d < NDOM; d++) begin : gen_qresp
        initial begin qack[d] = 1'b0; qack_time[d] = 0; end
        always @(posedge clk_ref) begin
            if (!qreq[d]) qack[d] <= 1'b0;
            else if (ack_en[d] && !qack[d]) begin
                repeat (5) @(posedge clk_ref);
                if (qreq[d]) begin qack[d] <= 1'b1; qack_time[d] = $realtime; end
            end
        end
    end

    /* verilator lint_on BLKSEQ */

    //=================================================================================
    // Helpers
    //=================================================================================
    task automatic check(input bit cond, input string label);
        if (!cond) begin
            $display("FAIL %s (t=%0t)", label, $time);
            fail_count++;
        end else begin
            $display("PASS %s", label);
            pass_count++;
        end
    endtask

    task automatic apb_write(input logic [7:0] adr, input logic [31:0] dat,
                             output bit err);
        @(posedge clk_ref); #1ns;
        psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = adr; pwdata = dat;
        @(posedge clk_ref); #1ns;
        penable = 1'b1;
        #1ns;
        err = pslverr;
        @(posedge clk_ref); #1ns;
        psel = 1'b0; penable = 1'b0; pwrite = 1'b0;
    endtask

    task automatic apb_read(input logic [7:0] adr, output logic [31:0] dat,
                            output bit err);
        @(posedge clk_ref); #1ns;
        psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = adr;
        @(posedge clk_ref); #1ns;
        penable = 1'b1;
        #1ns;
        dat = prdata; err = pslverr;
        if (!pready) begin $display("FAIL PREADY low"); fail_count++; end
        @(posedge clk_ref); #1ns;
        psel = 1'b0; penable = 1'b0;
    endtask

    task automatic read_reg(input logic [7:0] adr, output logic [31:0] dat);
        bit err;
        apb_read(adr, dat, err);
        if (err) begin $display("FAIL read 0x%02h: PSLVERR", adr); fail_count++; end
    endtask

    task automatic write_reg(input logic [7:0] adr, input logic [31:0] dat);
        bit err;
        apb_write(adr, dat, err);
        if (err) begin $display("FAIL write 0x%02h: PSLVERR", adr); fail_count++; end
    endtask

    task automatic wait_ready(input string label, input int max_ref = 4000);
        int n = 0;
        // Leave time for the request to reach the sequencer first
        repeat (6) @(posedge clk_ref);
        while (!ready && n < max_ref) begin @(posedge clk_ref); n++; end
        check(ready, {label, ": ready"});
    endtask

    task automatic wait_not_ready(input int max_ref = 200);
        int n = 0;
        while (ready && n < max_ref) begin @(posedge clk_ref); n++; end
    endtask

    // Average o_clk_sys period over 20 rising edges
    task automatic measure_period(output real period);
        realtime t0;
        @(posedge clk_sys);
        t0 = $realtime;
        repeat (20) @(posedge clk_sys);
        period = ($realtime - t0) / 20.0;
    endtask

    task automatic wait_clk_settled(input int src, input string label);
        logic [31:0] sta;
        int n = 0;
        do begin
            read_reg(A_CLK_STA, sta);
            n++;
        end while ((sta[8] || sta[7:0] != 8'(src)) && n < 100);
        check(!sta[8] && sta[7:0] == 8'(src),
              $sformatf("%s: active source %0d, not busy (sta=0x%08h)", label, src, sta));
    endtask

    task automatic check_order(input string label);
        check(rise_time[0] < rise_time[1] && rise_time[1] < rise_time[2],
              $sformatf("%s: release order 0,1,2 (%0t %0t %0t)", label,
                        rise_time[0], rise_time[1], rise_time[2]));
    endtask

    task automatic snap_falls(output int s[NDOM]);
        for (int d = 0; d < NDOM; d++) s[d] = fall_cnt[d];
    endtask

    //=================================================================================
    // Test sequence
    //=================================================================================
    initial begin : TEST_SEQUENCE
        logic [31:0] dat;
        bit          err;
        real         period;
        int          f0[NDOM];
        int          q0;

        por_n = 1'b0; src_ok = 2'b01; ext_rst_n = 1'b1; wdt_req = 1'b0; dbg_req = 1'b0;
        psel = 1'b0; penable = 1'b0; pwrite = 1'b0; paddr = '0; pwdata = '0;
        ack_en = '1;

        //-------------------------------------------------------------------------
        // 1. Power-on
        //-------------------------------------------------------------------------
        #1ns;
        check(dom_rst_n == '0, "POR: domain resets low from the start");
        #200ns;
        check(dom_rst_n == '0 && !ready, "POR: held while i_por_n low");
        por_n = 1'b1;
        wait_ready("POR");
        check(dom_rst_n == '1, "POR: every domain released");
        check(rst_cause == 6'(1 << C_POR), $sformatf("POR: cause = POR (0x%02h)", rst_cause));
        check_order("POR");
        measure_period(period);
        check(period > 9.9 && period < 10.1,
              $sformatf("POR: o_clk_sys from source 0 (%0.2f ns)", period));
        wait_clk_settled(0, "POR");

        //-------------------------------------------------------------------------
        // 2. Registers
        //-------------------------------------------------------------------------
        read_reg(A_ID, dat);
        check(dat == 32'h4352_0302, $sformatf("ID = 0x%08h", dat));
        read_reg(A_QTO, dat);
        check(dat == QTO_DEFAULT, $sformatf("QTO resets to %0d", dat));
        apb_write(A_CAUSE, 32'h3F, err);
        read_reg(A_CAUSE, dat);
        check(!err && dat == 0, "RST_CAUSE clears on write-1");
        apb_read(8'h20, dat, err);
        check(err, "unmapped read: PSLVERR");
        apb_write(A_ID, 32'h0, err);
        check(err, "write to read-only ID: PSLVERR");

        //-------------------------------------------------------------------------
        // 3. Clock selection is refused when not possible
        //-------------------------------------------------------------------------
        apb_write(A_CLK_SEL, 32'd1, err);
        check(err, "CLK_SEL to an unlocked source: PSLVERR");
        apb_write(A_CLK_SEL, 32'd5, err);
        check(err, "CLK_SEL out of range: PSLVERR");
        read_reg(A_CLK_SEL, dat);
        check(dat == 0, "CLK_SEL unchanged");

        //-------------------------------------------------------------------------
        // 4. Switch to source 1 and back, glitch-free, no reset
        //-------------------------------------------------------------------------
        src_ok[1] = 1'b1;
        repeat (4) @(posedge clk_ref);
        snap_falls(f0);
        apb_write(A_CLK_SEL, 32'd1, err);
        check(!err, "CLK_SEL to locked source 1 accepted");
        wait_clk_settled(1, "switch to 1");
        measure_period(period);
        check(period > 3.9 && period < 4.1,
              $sformatf("o_clk_sys from source 1 (%0.2f ns)", period));
        apb_write(A_CLK_SEL, 32'd0, err);
        check(!err, "CLK_SEL back to source 0 accepted");
        wait_clk_settled(0, "switch to 0");
        measure_period(period);
        check(period > 9.9 && period < 10.1,
              $sformatf("o_clk_sys from source 0 again (%0.2f ns)", period));
        check(fall_cnt[0] == f0[0] && fall_cnt[1] == f0[1] && fall_cnt[2] == f0[2],
              "no domain reset during clock switches");

        //-------------------------------------------------------------------------
        // 5. Wrong key
        //-------------------------------------------------------------------------
        q0 = qreq_rises;
        apb_write(A_SW_RST, 32'h1234_0001, err);
        repeat (20) @(posedge clk_ref);
        check(err && ready && qreq_rises == q0 && fall_cnt[0] == f0[0],
              "SW_RST with a wrong key: PSLVERR, no reset");

        //-------------------------------------------------------------------------
        // 6. Domain reset with quiesce
        //-------------------------------------------------------------------------
        snap_falls(f0);
        apb_write(A_SW_RST, KEY | (32'b010 << 8), err);
        check(!err, "SW_RST domain 1 accepted");
        repeat (3) @(posedge clk_ref);
        check(qreq == 3'b010, $sformatf("quiesce request to domain 1 only (%b)", qreq));
        check(dom_rst_n[1], "domain 1 not reset before its acknowledgement");
        wait_ready("domain 1 reset");
        check(fall_cnt[1] == f0[1] + 1 && fall_cnt[0] == f0[0] && fall_cnt[2] == f0[2],
              "only domain 1 was reset");
        check(fall_time[1] > qack_time[1], "domain 1 reset after its acknowledgement");
        check(rise_time[1] > fall_time[1] && dom_rst_n == '1, "domain 1 released");
        check(rst_cause == 0, "a domain reset records no reset cause");

        //-------------------------------------------------------------------------
        // 7. Quiesce timeout
        //-------------------------------------------------------------------------
        ack_en[2] = 1'b0;
        snap_falls(f0);
        write_reg(A_SW_RST, KEY | (32'b100 << 8));
        repeat (QTO_DEFAULT / 2) @(posedge clk_ref);
        check(dom_rst_n[2] && qreq[2], "domain 2 waits for its acknowledgement");
        wait_ready("quiesce timeout");
        check(fall_cnt[2] == f0[2] + 1, "domain 2 reset after the quiesce timeout");
        read_reg(A_FAULT, dat);
        check(dat == (32'b100 << 8), $sformatf("FAULT records the quiesce timeout (0x%08h)",
                                              dat));
        write_reg(A_FAULT, 32'hFFFF);
        read_reg(A_FAULT, dat);
        check(dat == 0, "FAULT clears on write-1");
        ack_en[2] = 1'b1;

        //-------------------------------------------------------------------------
        // 8. Software system reset
        //-------------------------------------------------------------------------
        snap_falls(f0);
        q0 = qreq_rises;
        write_reg(A_SW_RST, KEY | 32'h1);
        wait_not_ready();
        wait_ready("SW system reset");
        check(fall_cnt[0] == f0[0] + 1 && fall_cnt[1] == f0[1] + 1 &&
              fall_cnt[2] == f0[2] + 1, "SW system reset: every domain reset once");
        check(qreq_rises == q0 + 1, "SW system reset: quiesce requested");
        check(rst_cause == (1 << C_SW), $sformatf("cause = SW (0x%02h)", rst_cause));
        check_order("SW system reset");
        write_reg(A_CAUSE, 32'h3F);

        //-------------------------------------------------------------------------
        // 9. Watchdog: immediate, no quiesce
        //-------------------------------------------------------------------------
        snap_falls(f0);
        q0 = qreq_rises;
        @(posedge clk_ref); #3ns; wdt_req = 1'b1;
        repeat (3) @(posedge clk_ref); #3ns; wdt_req = 1'b0;
        wait_not_ready();
        wait_ready("watchdog");
        check(fall_cnt[0] == f0[0] + 1 && fall_cnt[1] == f0[1] + 1 &&
              fall_cnt[2] == f0[2] + 1, "watchdog: every domain reset once");
        check(qreq_rises == q0, "watchdog: no quiesce request");
        check(rst_cause == (1 << C_WDT), $sformatf("cause = WDT (0x%02h)", rst_cause));
        write_reg(A_CAUSE, 32'h3F);

        //-------------------------------------------------------------------------
        // 10. Reset pin: a glitch is filtered, a press holds the system in reset
        //-------------------------------------------------------------------------
        snap_falls(f0);
        @(posedge clk_ref); #3ns; ext_rst_n = 1'b0;
        repeat (2) @(posedge clk_ref); #3ns; ext_rst_n = 1'b1;
        repeat (30) @(posedge clk_ref);
        check(ready && fall_cnt[0] == f0[0] && rst_cause == 0,
              "reset pin low 2 cycles: filtered");
        ext_rst_n = 1'b0;
        #1us;
        check(!ready && dom_rst_n == '0, "reset pin held: domains held in reset");
        ext_rst_n = 1'b1;
        wait_ready("reset pin");
        check(fall_cnt[0] == f0[0] + 1, "reset pin: one reset");
        check(rst_cause == (1 << C_EXT), $sformatf("cause = EXT (0x%02h)", rst_cause));
        write_reg(A_CAUSE, 32'h3F);

        //-------------------------------------------------------------------------
        // 11. Debug reset
        //-------------------------------------------------------------------------
        q0 = qreq_rises;
        @(posedge clk_ref); #3ns; dbg_req = 1'b1;
        repeat (3) @(posedge clk_ref); #3ns; dbg_req = 1'b0;
        wait_not_ready();
        wait_ready("debug");
        check(qreq_rises == q0 + 1, "debug: quiesce requested");
        check(rst_cause == (1 << C_DBG), $sformatf("cause = DBG (0x%02h)", rst_cause));
        write_reg(A_CAUSE, 32'h3F);

        //-------------------------------------------------------------------------
        // 12. Loss of lock, source 1 still running
        //-------------------------------------------------------------------------
        apb_write(A_CLK_SEL, 32'd1, err);
        wait_clk_settled(1, "lock test 1 setup");
        snap_falls(f0);
        src_ok[1] = 1'b0;
        wait_not_ready();
        wait_ready("loss of lock (running)");
        check(fall_cnt[0] == f0[0] + 1, "loss of lock: system reset");
        check(rst_cause == (1 << C_LOCK), $sformatf("cause = LOCK (0x%02h)", rst_cause));
        read_reg(A_CLK_SEL, dat);
        check(dat == 0, "loss of lock: fell back to source 0");
        wait_clk_settled(0, "fail-over (running)");
        measure_period(period);
        check(period > 9.9 && period < 10.1,
              $sformatf("fail-over: o_clk_sys from source 0 (%0.2f ns)", period));
        read_reg(A_CLK_STA, dat);
        check(dat[31:24] == 0, "fail-over: force-off released");
        write_reg(A_CAUSE, 32'h3F);

        //-------------------------------------------------------------------------
        // 13. Loss of lock with source 1 stopped high
        //-------------------------------------------------------------------------
        src_ok[1] = 1'b1;
        repeat (4) @(posedge clk_ref);
        apb_write(A_CLK_SEL, 32'd1, err);
        wait_clk_settled(1, "lock test 2 setup");
        @(posedge src_clk[1]); #0.5ns;
        src1_run  = 1'b0;                       // stopped high
        src_ok[1] = 1'b0;
        wait_not_ready();
        wait_ready("loss of lock (stopped)");
        check(rst_cause == (1 << C_LOCK), $sformatf("cause = LOCK (0x%02h)", rst_cause));
        wait_clk_settled(0, "fail-over (stopped)");
        measure_period(period);
        check(period > 9.9 && period < 10.1,
              $sformatf("fail-over from a stopped clock (%0.2f ns)", period));
        write_reg(A_CAUSE, 32'h3F);
        src1_run = 1'b1;

        //-------------------------------------------------------------------------
        // 14. Domain release timeout, then recovery
        //-------------------------------------------------------------------------
        @(negedge clk_d1); d1_run = 1'b0;
        write_reg(A_SW_RST, KEY | 32'h1);
        wait_not_ready();
        wait_ready("release timeout");
        check(dom_rst_n == 3'b101, $sformatf("domain 1 kept in reset, others released (%b)",
                                             dom_rst_n));
        read_reg(A_FAULT, dat);
        check(dat == 32'h2, $sformatf("FAULT records domain 1 release timeout (0x%08h)",
                                      dat));
        read_reg(A_RST_STA, dat);
        check(dat[7:0] == 8'h02 && dat[24], $sformatf("RST_STATUS: domain 1 in reset (0x%08h)",
                                                     dat));
        d1_run = 1'b1;
        write_reg(A_FAULT, 32'hFFFF);
        write_reg(A_SW_RST, KEY | (32'b010 << 8));
        wait_not_ready();
        wait_ready("domain 1 recovery");
        read_reg(A_FAULT, dat);
        check(dom_rst_n == '1 && dat == 0, "domain 1 released after its clock returns");

        //-------------------------------------------------------------------------
        // Summary
        //-------------------------------------------------------------------------
        check(glitches == 0, $sformatf("no short o_clk_sys phase while running (%0d)",
                                       glitches));
        repeat (10) @(posedge clk_ref);
        if (fail_count == 0)
            $display("[CLOCK_RESET_CONTROLLER_TB] ALL %0d CHECKS PASSED", pass_count);
        else
            $display("[CLOCK_RESET_CONTROLLER_TB] %0d CHECK(S) FAILED, %0d passed",
                     fail_count, pass_count);
        $finish;
    end : TEST_SEQUENCE

    initial begin
        #2ms;
        $display("[CLOCK_RESET_CONTROLLER_TB] TIMEOUT");
        $finish;
    end

endmodule : clock_reset_controller_tb

`default_nettype wire
