//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_ui_model.sv
//  Module:      qk7_ui_model
//  Description:
//      For simulation: the user port of Vivado's 7-series DDR3 controller at 4:1, with the
//      timing of the DDR3 behind it, so that the memory port's latency and bandwidth mean
//      something. (ddr3_mig_model.sv, which the memory test uses, has random timing.)
//      The memory itself is outside, on the o_mem_* port: a stand-in for a console's
//      memory model keeps its own array there (hvl/standin/).
//
//      From the DDR3 and mig/ddr3_mig.prj (400 MHz, CL 6, CWL 5, BL8, times rounded up to
//      2.5 ns clocks): tRCD, tRP 15 ns, tRAS 37.5, tRRD 7.5, tWTR 7.5, tWR 15, tRTP 7.5,
//      tRFC 160, tREFI 7.8 us; a burst is 10 ns on the bus. A row stays open for commands
//      already waiting for it and is closed otherwise, as the controller does. Commands
//      go to the DDR3 in the order taken (the real one may reorder them), four at a time
//      (its bank machines) before app_rdy drops.
//      ASSUMED: what the controller and its PHY add. UI_LAT is the whole latency of a read
//      of a closed row with nothing else going on, in user clocks from the clock that
//      takes the command to the one that shows its data. AMD's guide gives no figure. 24
//      is a guess below the 26 to 28 that ZipCPU's article of 2025-05-28 reports through
//      the same controller's AXI side on another Kintex-7. +UI_LAT=n changes it, and
//      `make read IMAGE=probe` on the board replaces it.
//      +UI_REFUSE=n: besides, refuse commands and data n% of the time at random.
//
//      Checks (each failure counts in `errors`): a command or data that change or leave
//      before they are taken, a write's command before its data (UG586 allows two clocks
//      more; the bridge promises not to need them), app_wdf_end missing, an address not on
//      a burst or past 256 MB, a command before calibration.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module qk7_ui_model
#(  parameter int         LAT    = 24,          // UI_LAT
    parameter int         REFUSE = 0            // UI_REFUSE, percent
)  (input  wire           i_clk,                // 100 MHz
    input  wire           i_rst_n,              // Low until "calibrated"
    input  wire  [27:0]   i_app_addr,
    input  wire  [2:0]    i_app_cmd,
    input  wire           i_app_en,
    output logic          o_app_rdy,
    input  wire  [127:0]  i_app_wdf_data,
    input  wire  [15:0]   i_app_wdf_mask,
    input  wire           i_app_wdf_wren,
    input  wire           i_app_wdf_end,
    output logic          o_app_wdf_rdy,
    output logic [127:0]  o_app_rd_data,
    output logic          o_app_rd_data_valid,
    // The memory: a command a clock at most, in order. A read's data are taken from
    // i_mem_rdat at the end of the clock after o_mem_rd.
    output logic          o_mem_wr,
    output logic          o_mem_rd,
    output logic [27:0]   o_mem_adr,            // Byte address, on 16 bytes
    output logic [127:0]  o_mem_wdat,
    output logic [15:0]   o_mem_mask,           // 1: leave the byte
    input  wire  [127:0]  i_mem_rdat
);
    localparam real T_UI = 10.0, T_RCD = 15.0, T_RP = 15.0, T_RAS = 37.5, T_RRD = 7.5;
    localparam real T_WTR = 7.5, T_WR = 15.0, T_RTP = 7.5, T_CL = 15.0, T_CWL = 12.5;
    localparam real T_BURST = 10.0, T_RFC = 160.0, T_REFI = 7800.0, T_FRONT = 30.0;

    int lat = LAT, refuse = REFUSE;
    int errors = 0, n_rd = 0, n_wr = 0, n_refused = 0, n_refresh = 0, n_hit = 0;
    initial begin
        void'($value$plusargs("UI_LAT=%d", lat));
        void'($value$plusargs("UI_REFUSE=%d", refuse));
        if (lat < 10) $fatal(1, "qk7_ui_model: UI_LAT=%0d is less than the DDR3 itself needs", lat);
    end

    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("[FAIL] qk7_ui_model: %s at %0t", what, $time);
    endtask
    function automatic real max2(input real a, input real b);
        return a > b ? a : b;
    endfunction
    function automatic bit refused();
        return refuse > 0 && int'($urandom_range(99)) < refuse;
    endfunction

    typedef struct { logic [127:0] data; logic [15:0] mask; } wr_t;
    typedef struct { real due; } rd_t;
    wr_t          wdq [$];                      // Data the controller holds
    rd_t          rdq [$];                      // Reads on their way back
    logic [127:0] rdat [$];                     // Their data
    real          cas_q [$];                    // CAS times of the commands in bank machines
    real          act_ok [8], pre_ok [8];       // Per bank: earliest next ACT, PRE
    logic [13:0]  row [8];
    real          cas_last [8];                 // The bank's last CAS
    real          act_last, bus_free, wr_end, next_ref, ref_end;
    bit           last_was_wr;
    logic         r_en_wait, r_wren_wait, r_mem_rd;
    logic [30:0]  r_cmd_wait;
    logic [143:0] r_wdf_wait;

    wire w_take = i_app_en & o_app_rdy & i_rst_n;
    always_comb begin
        o_mem_wr   = w_take && i_app_cmd == 3'd0;
        o_mem_rd   = w_take && i_app_cmd == 3'd1;
        o_mem_adr  = {i_app_addr[26:3], 4'd0};
    end

    // When this command's column command goes out, and the banks' state after it
    task automatic schedule(input logic [27:0] a, input bit wr, output real cas);
        automatic logic [2:0]  b = a[26:24];    // BANK_ROW_COLUMN
        automatic logic [13:0] w = a[23:10];
        automatic real t = $realtime + T_FRONT;
        if ($realtime < ref_end) t = max2(t, ref_end + T_FRONT);
        if (row[b] == w && cas_last[b] > $realtime) begin       // Still wanted: open
            cas = t - T_FRONT + 10.0;
            cas = max2(cas, cas_last[b]);
            n_hit++;
        end
        else begin
            t = max2(t, act_ok[b]);
            t = max2(t, act_last + T_RRD);
            act_last  = t;
            pre_ok[b] = t + T_RAS;
            row[b]    = w;
            cas       = t + T_RCD;
        end
        // The data bus: one burst after another, a gap when it turns round
        if (wr) cas = max2(cas, bus_free + (last_was_wr ? 0.0 : 5.0) - T_CWL);
        else    cas = max2(cas, last_was_wr ? max2(wr_end + T_WTR, bus_free - T_CL)
                                            : bus_free - T_CL);
        bus_free = cas + (wr ? T_CWL : T_CL) + T_BURST;
        if (wr) wr_end = bus_free;
        last_was_wr = wr;
        cas_last[b] = cas;
        pre_ok[b]   = max2(pre_ok[b], wr ? bus_free + T_WR : cas + T_RTP);
        act_ok[b]   = pre_ok[b] + T_RP;
    endtask

    always @(posedge i_clk) begin : PORT
        automatic real cas;
        automatic wr_t w;
        automatic rd_t r;
        if (!i_rst_n) begin
            o_app_rdy <= 1'b0;  o_app_wdf_rdy <= 1'b0;  o_app_rd_data_valid <= 1'b0;
            o_app_rd_data <= '0;  o_mem_wdat <= '0;  o_mem_mask <= '1;
            r_en_wait <= 1'b0;  r_wren_wait <= 1'b0;  r_mem_rd <= 1'b0;
            wdq.delete();  rdq.delete();  rdat.delete();  cas_q.delete();
            for (int b = 0; b < 8; b++) begin
                act_ok[b] = 0.0;  pre_ok[b] = 0.0;  row[b] = '0;  cas_last[b] = 0.0;
            end
            act_last = -100.0;  bus_free = 0.0;  wr_end = 0.0;  last_was_wr = 1'b0;
            ref_end  = 0.0;     next_ref = $realtime + T_REFI;
            if (i_app_en && $realtime > 100.0) fail("a command before calibration");
        end
        else begin
            // What is offered must stay until it is taken
            if (r_en_wait && !(i_app_en && {i_app_addr, i_app_cmd} == r_cmd_wait))
                fail("a command changed or left before app_rdy");
            r_en_wait  <= i_app_en & ~o_app_rdy;
            r_cmd_wait <= {i_app_addr, i_app_cmd};
            if (r_wren_wait && !(i_app_wdf_wren && {i_app_wdf_data, i_app_wdf_mask} == r_wdf_wait))
                fail("write data changed or left before app_wdf_rdy");
            r_wren_wait <= i_app_wdf_wren & ~o_app_wdf_rdy;
            r_wdf_wait  <= {i_app_wdf_data, i_app_wdf_mask};
            if (i_app_en && !o_app_rdy) n_refused++;

            // The command
            if (w_take) begin
                if (i_app_addr[2:0] != 3'd0 || i_app_addr[27]) fail("a bad address");
                if (i_app_cmd > 3'd1) fail("an unknown command");
                schedule({i_app_addr[27:0]}, i_app_cmd == 3'd0, cas);
                cas_q.push_back(cas);
                if (i_app_cmd == 3'd0) begin
                    n_wr++;
                    if (wdq.size() == 0) fail("a write's command before its data");
                    else void'(wdq.pop_front());
                end
                else begin
                    n_rd++;
                    // FRONT + tRCD + CL + burst of the least latency are in cas already
                    r.due = cas + T_CL + T_BURST
                          + (T_UI * lat - T_FRONT - T_RCD - T_CL - T_BURST);
                    rdq.push_back(r);
                end
            end
            if (i_app_wdf_wren && o_app_wdf_rdy) begin
                if (!i_app_wdf_end) fail("app_wdf_end low with write data");
                w.data = i_app_wdf_data;
                w.mask = i_app_wdf_mask;
                wdq.push_back(w);
            end
            // The next write command's data, for the memory
            if (wdq.size() > 0) begin
                o_mem_wdat <= wdq[0].data;
                o_mem_mask <= wdq[0].mask;
            end

            // Read data: from the memory a clock after the command, out when due
            r_mem_rd <= o_mem_rd;
            if (r_mem_rd) rdat.push_back(i_mem_rdat);
            o_app_rd_data_valid <= 1'b0;
            // The edge that ends this clock is the one before the data show
            if (rdat.size() > 0 && $realtime + T_UI >= rdq[0].due - 0.01) begin
                o_app_rd_data       <= rdat.pop_front();
                o_app_rd_data_valid <= 1'b1;
                void'(rdq.pop_front());
            end

            // Refresh: every row is closed first
            if ($realtime >= next_ref) begin
                automatic real t = $realtime;
                n_refresh++;
                next_ref = next_ref + T_REFI;
                for (int b = 0; b < 8; b++) t = max2(t, pre_ok[b]);
                ref_end = t + T_RP + T_RFC;
                for (int b = 0; b < 8; b++) begin
                    act_ok[b] = ref_end;
                    cas_last[b] = 0.0;
                end
            end
            while (cas_q.size() > 0 && cas_q[0] <= $realtime) void'(cas_q.pop_front());
            o_app_rdy     <= cas_q.size() < 4 && !refused();
            o_app_wdf_rdy <= wdq.size() < 15 && !refused();
        end
    end : PORT
endmodule : qk7_ui_model
`default_nettype wire
