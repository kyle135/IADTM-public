//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ddr3_test_tb.sv
//  Module:      ddr3_test_tb
//  Description:
//      Bench for the DDR3 test image (hdl/ddr3_test_top.sv) with a stand-in for the
//      generated controller (hvl/ddr3_mig_model.sv) and 4,096 bursts of memory. It reads
//      the results as tcl/ddr3_read.tcl does, through the BSCANE2 model.
//        +FAULT=0       good memory: five passes with no error, D2 and D3 on, the pass
//                       count rising; then SW3 injects one error (count 1, D3 blinks), and
//                       SW2 starts again with everything cleared
//        +FAULT=1..7    a planted fault (see the model): the test must report it, with
//                       the data lines or the address it is on
//      Prints PASS or FAIL.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ddr3_test_tb;
    localparam int A = 12;                      // 4,096 bursts

    logic          r_clk_50 = 1'b0;
    logic          r_sw2_n  = 1'b1;
    logic          r_sw3_n  = 1'b1;
    wire           w_d2_n, w_d3_n, w_d7_n;
    wire  [15:0]   w_dq;
    wire  [1:0]    w_dqs_p, w_dqs_n;
    int            errors   = 0;
    int            checks   = 0;
    int            fault    = 0;
    int            d3_edges = 0;
    logic [287:0]  st;                          // The last status read

    always #10 r_clk_50 = ~r_clk_50;
    always @(w_d3_n) d3_edges++;

    ddr3_test_top
    #(  .DEBOUNCE_TICKS(20), .HEARTBEAT_TICKS(1000), .ERROR_TICKS(100), .A(A), .STALL_BITS(10))
    u_dut
    (   .i_clk_50(r_clk_50), .i_sw2_n(r_sw2_n), .i_sw3_n(r_sw3_n),
        .o_led_d2_n(w_d2_n), .o_led_d3_n(w_d3_n), .o_led_d7_n(w_d7_n),
        .ddr3_dq(w_dq), .ddr3_dqs_p(w_dqs_p), .ddr3_dqs_n(w_dqs_n),
        .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(), .ddr3_cas_n(), .ddr3_we_n(),
        .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(), .ddr3_dm(), .ddr3_odt());

    // The status fields, as tcl/ddr3_read.tcl takes them
    wire         w_calib   = st[24];
    wire         w_passed  = st[25];
    wire         w_failed  = st[26];
    wire         w_stalled = st[27];
    wire [31:0]  w_passes  = st[63:32];
    wire [31:0]  w_errs    = st[95:64];
    wire [23:0]  w_adr     = st[119:96];
    wire [1:0]   w_step    = st[121:120];
    wire [15:0]  w_dq_bad  = st[143:128];
    wire [127:0] w_xor     = st[287:160];

    task automatic check(input string what, input logic ok);
        checks++;
        if (!ok) begin
            errors++;
            $display("[FAIL] %s at %0t", what, $time);
        end
    endtask

    task automatic read_status();
        automatic logic [511:0] data;
        u_dut.u_jtag_status.u_bscan.deselect();
        u_dut.u_jtag_status.u_bscan.select();
        u_dut.u_jtag_status.u_bscan.scan(288, data);
        st = data[287:0];
        #1;
        check("the magic number and version read back", st[23:0] == 24'h01_325D);
    endtask

    task automatic press_sw2();
        r_sw2_n = 1'b0;  #5us;  r_sw2_n = 1'b1;  #2us;
    endtask

    task automatic good_memory();
        automatic logic [31:0] n;
        #20us;
        check("D2 lights on calibration", !w_d2_n);
        check("D3 is off before a whole pass", w_d3_n);
        do begin #100us; read_status(); end while (w_passes < 5 && !w_failed && $time < 10ms);
        check("five passes", w_passes >= 5 && w_passed && w_calib);
        check("no error and no stall", w_errs == 0 && !w_failed && !w_stalled && w_dq_bad == 0);
        check("the temperature code comes through", st[155:144] == 12'h9C4);
        n = w_passes;
        d3_edges = 0;
        #400us;
        read_status();
        check("the pass count rises", w_passes > n);
        check("D3 is steady on", !w_d3_n && d3_edges == 0);
        // One injected error
        r_sw3_n = 1'b0;  #5us;  r_sw3_n = 1'b1;
        #400us;
        read_status();
        check("SW3 makes exactly one error", w_errs == 1 && w_failed);
        check("on one bit", w_dq_bad == 16'h0001 && w_xor == 128'd1);
        check("in a checking step", w_step[0]);
        check("D3 blinks", d3_edges > 5);
        // Start again
        press_sw2();
        #20us;
        read_status();
        check("SW2 clears the results", w_errs == 0 && w_passes == 0 && !w_failed && w_calib);
        #800us;
        read_status();
        check("and the test passes again", w_passes >= 1 && w_errs == 0 && w_passed);
    endtask

    task automatic bad_memory();
        #1500us;
        read_status();
        check("D3 blinks", d3_edges > 5 || fault == 6);
        case (fault)
            1: begin
                check("a stuck line is found", w_errs > 0 && w_failed);
                check("and only that line is named", w_dq_bad == 16'h0020);
            end
            2: begin
                check("an address fault is found", w_errs > 0 && w_failed);
                check("first at the first aliased burst", w_adr == 24'd0 && w_step == 2'd1);
            end
            3: begin
                check("a dead DM is found", w_errs > 0 && w_failed);
                check("first in the masked step", w_step == 2'd3);
            end
            4: begin
                check("a bad cell is found", w_errs > 0 && w_failed);
                check("at its address", w_adr == 24'h00_0123);
                check("on its bit", w_xor == (128'd1 << 77) && w_dq_bad == 16'h2000);
            end
            5: check("a dead port is reported as a stall", w_stalled && w_failed && !w_passed);
            6: begin
                check("no calibration: D2 and D3 stay off", w_d2_n && w_d3_n);
                check("and nothing is claimed", !w_calib && !w_passed && w_passes == 0);
            end
            7: begin
                check("a short is found", w_errs > 0 && w_failed);
                check("on both lines", w_dq_bad == 16'h000C);
            end
            default: check("a known fault number", 1'b0);
        endcase
    endtask

    initial begin : TEST
        void'($value$plusargs("FAULT=%d", fault));
        u_dut.u_ddr3_mig.fault = fault;
        if (fault == 0) good_memory();
        else            bad_memory();
        check("the user port's rules were kept", u_dut.u_ddr3_mig.errors == 0);
        check("the heartbeat runs", w_d7_n !== 1'bx);
        if (errors == 0) $display("PASS: ddr3_test_tb fault %0d, %0d checks, %0d commands",
                                  fault, checks, u_dut.u_ddr3_mig.commands);
        else             $display("FAIL: ddr3_test_tb fault %0d, %0d of %0d checks",
                                  fault, errors, checks);
        $finish;
    end : TEST

    initial begin : WATCHDOG
        #40ms;
        $display("FAIL: ddr3_test_tb fault %0d timed out", fault);
        $finish;
    end : WATCHDOG
endmodule : ddr3_test_tb
`default_nettype wire
