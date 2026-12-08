//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        zbt_sram_controller_tb.sv
// Module:      zbt_sram_controller_tb
// Description: Self-checking bench for zbt_sram_controller and sram_walking_bist
//              (VER-042). zbt_sram_model is a no-bus-latency SRAM: it takes the address,
//              WE and byte enables at an edge, takes write data WRITE_LATENCY edges later,
//              and drives read data so that it is on DQ at the edge READ_LATENCY after
//              the address; it flags DQ contention and data taken while the controller
//              does not drive.
//                C1..C4 the controller at (WRITE_LATENCY, READ_LATENCY) = (2,2), (1,1),
//                   (3,3) and (4,4). The model puts the SRAM straight on the core's pins,
//                   where back-to-back reads and writes need equal latencies (otherwise a
//                   read then a write share a DQ cycle). The ML505's READ_LATENCY = 4 with
//                   WRITE_LATENCY = 2 counts its IOB and IDDR capture stages, which this
//                   model does not have: 3000 random accesses, one per clock with no idle
//                   cycles between reads and writes, random byte enables, every read
//                   checked against a reference memory, o_rdata_valid pulsing exactly
//                   READ_LATENCY + 1 clocks after its request, CE/WE/BE/ADV-LD decoded
//                   right, and no contention;
//                B1 sram_walking_bist through the controller passes both phases;
//                B2 with SRAM data bit 20 stuck at 0 the pattern phase fails and the walk
//                   (address-as-data, bits 9:0 only) still passes;
//                B3 with address bit 3 not connected (aliasing) the walk phase fails.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module zbt_sram_model #(
    parameter int AW = 12,
    parameter int DW = 32,
    parameter int WL = 2,
    parameter int RL = 2,
    parameter int STUCK0_BIT = -1,   // data bit stuck at 0 (-1 = none)
    parameter int OPEN_ADDR  = -1    // address bit not connected (-1 = none)
) (
    input  wire            clk,
    input  wire [AW-1:0]   a,
    input  wire            cen_n, oen_n, wen_n, adv_ld_n,
    input  wire [DW/8-1:0] ben_n,
    input  wire [DW-1:0]   dq_in,      // controller's drive
    input  wire            dq_oe,
    output logic [DW-1:0]  dq_out,     // SRAM's drive
    output logic           dq_drive,
    output int             errors
);
    logic [DW-1:0] mem [0:(1<<AW)-1];
    // Pending operations by edges remaining.
    typedef struct { bit valid; bit wr; logic [AW-1:0] a; logic [DW/8-1:0] ben; int left; } op_t;
    op_t ops [$];

    function automatic logic [AW-1:0] phys(input logic [AW-1:0] x);
        if (OPEN_ADDR >= 0) x[OPEN_ADDR] = 1'b0;
        return x;
    endfunction

    initial begin errors = 0; dq_drive = 0; dq_out = '0; for (int i = 0; i < (1<<AW); i++) mem[i] = '0; end

    op_t nq [$];
    always @(posedge clk) begin
        nq.delete();
        // Ops whose data edge is now.
        foreach (ops[i]) begin
            automatic op_t o = ops[i];
            o.left--;
            if (o.left == 0) begin
                if (o.wr) begin
                    if (!dq_oe) begin errors++; $display("[MODEL] t=%0t write data not driven", $time); end
                    for (int b = 0; b < DW/8; b++) if (!o.ben[b]) mem[phys(o.a)][8*b +: 8] = dq_in[8*b +: 8];
                end
            end else nq.push_back(o);
        end
        ops = nq;
        if (!cen_n) begin
            if (adv_ld_n) begin errors++; $display("[MODEL] ADV/LD high (burst) not expected"); end
            ops.push_back('{1'b1, !wen_n, a, ben_n, wen_n ? RL : WL});
        end
    end

    // Read data on DQ from the falling edge before its capture edge (left == 1) to the
    // falling edge after it, so the capture never races the model.
    always @(negedge clk) begin
        dq_drive = 1'b0; dq_out = 'x;
        foreach (ops[i]) if (!ops[i].wr && ops[i].left == 1) begin
            dq_drive = 1'b1;
            dq_out   = mem[phys(ops[i].a)];
            if (STUCK0_BIT >= 0) dq_out[STUCK0_BIT] = 1'b0;
        end
        if (dq_drive && dq_oe) begin errors++; $display("[MODEL] t=%0t DQ contention", $time); end
    end
endmodule

module zbt_cfg_tb #(parameter int WL = 2, parameter int RL = 2, parameter string NAME = "C")
                  (output logic done, output int fails);
    localparam int AW = 10;
    localparam int DW = 32;
    logic clk = 0; always #5 clk = ~clk;
    logic rst_n;
    logic req, wr; logic [AW-1:0] addr; logic [DW/8-1:0] be; logic [DW-1:0] wdata;
    wire [DW-1:0] rdata; wire rvalid;
    wire [AW-1:0] sa; wire cen_n, oen_n, wen_n, adv_n, dq_oe; wire [DW/8-1:0] ben_n;
    wire [DW-1:0] dq_c, dq_s; wire dq_drv; int merr;

    zbt_sram_controller #(.AW(AW), .DW(DW), .WRITE_LATENCY(WL), .READ_LATENCY(RL)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_wr_en(wr), .i_addr(addr), .i_byte_en(be),
        .i_wdata(wdata), .o_rdata(rdata), .o_rdata_valid(rvalid), .o_sram_a(sa), .o_sram_cen_n(cen_n),
        .o_sram_oen_n(oen_n), .o_sram_wen_n(wen_n), .o_sram_ben_n(ben_n), .o_sram_adv_ld_n(adv_n),
        .o_sram_dq(dq_c), .o_sram_dq_oe(dq_oe), .i_sram_dq(dq_drv ? dq_s : 'x));
    zbt_sram_model #(.AW(AW), .DW(DW), .WL(WL), .RL(RL)) mdl (
        .clk(clk), .a(sa), .cen_n(cen_n), .oen_n(oen_n), .wen_n(wen_n), .adv_ld_n(adv_n), .ben_n(ben_n),
        .dq_in(dq_c), .dq_oe(dq_oe), .dq_out(dq_s), .dq_drive(dq_drv), .errors(merr));

    logic [DW-1:0] refm [0:(1<<AW)-1];
    logic [DW-1:0] exp_q [$];
    int  t_req [$];
    int  cyc = 0, bad_data = 0, bad_lat = 0, bad_ctl = 0, reads = 0;
    always @(posedge clk) cyc <= cyc + 1;

    always @(posedge clk) if (rst_n) begin
        if (rvalid) begin
            if (exp_q.size() == 0) bad_lat++;
            else begin
                automatic logic [DW-1:0] e = exp_q.pop_front();
                automatic int t = t_req.pop_front();
                if (rdata !== e) begin bad_data++; if (bad_data < 5) $display("[%s] read %h exp %h", NAME, rdata, e); end
                if (cyc - t != RL + 1) bad_lat++;
                reads++;
            end
        end
    end

    initial begin
        done = 0; fails = 0;
        rst_n = 0; req = 0; wr = 0; addr = '0; be = '0; wdata = '0;
        for (int i = 0; i < (1<<AW); i++) refm[i] = '0;
        repeat (3) @(negedge clk); rst_n = 1; @(negedge clk);
        for (int n = 0; n < 3000; n++) begin
            req   = ($urandom_range(0, 7) != 0);
            wr    = $urandom_range(0, 1);
            addr  = (n < 200) ? AW'($urandom_range(0, 15)) : AW'($urandom());   // early: heavy reuse
            be    = (n % 3 == 0) ? 4'hF : 4'($urandom());
            wdata = $urandom();
            #1;
            if (cen_n !== !req || wen_n !== !(req && wr) || adv_n !== 1'b0 || sa !== addr ||
                ben_n !== ((req && wr) ? ~be : 4'hF)) bad_ctl++;
            if (req && !wr) begin exp_q.push_back(refm[addr]); t_req.push_back(cyc); end
            if (req && wr) for (int b = 0; b < 4; b++) if (be[b]) refm[addr][8*b +: 8] = wdata[8*b +: 8];
            @(negedge clk);
        end
        req = 0;
        repeat (10) @(negedge clk);
        if (bad_data) begin fails++; $display("[FAIL] %s WL=%0d RL=%0d: %0d wrong reads", NAME, WL, RL, bad_data); end
        if (bad_lat || exp_q.size()) begin fails++; $display("[FAIL] %s: %0d latency errors, %0d reads missing", NAME, bad_lat, exp_q.size()); end
        if (bad_ctl) begin fails++; $display("[FAIL] %s: %0d control decode errors", NAME, bad_ctl); end
        if (merr) begin fails++; $display("[FAIL] %s: %0d SRAM protocol errors", NAME, merr); end
        if (fails == 0) $display("[PASS] %s WL=%0d RL=%0d: %0d reads checked", NAME, WL, RL, reads);
        done = 1;
    end
endmodule

module zbt_bist_tb #(parameter int STUCK = -1, parameter int OPEN = -1, parameter string NAME = "B",
                     parameter bit EXP_PAT = 1, parameter bit EXP_WALK = 1)
                    (output logic done, output int fails);
    localparam int AW = 10;
    localparam int DW = 32;
    logic clk = 0; always #5 clk = ~clk;
    logic rst_n;
    wire req, wr; wire [AW-1:0] addr; wire [3:0] be; wire [DW-1:0] wdata, rdata; wire rvalid;
    wire bdone, ppass, pfail, wpass, wfail;
    wire [AW-1:0] sa; wire cen_n, oen_n, wen_n, adv_n, dq_oe; wire [3:0] ben_n;
    wire [DW-1:0] dq_c, dq_s; wire dq_drv; int merr;

    sram_walking_bist #(.AW(AW), .DW(DW)) bist (
        .i_clk(clk), .i_rst_n(rst_n), .o_req(req), .o_wr_en(wr), .o_addr(addr), .o_byte_en(be),
        .o_wdata(wdata), .i_rdata(rdata), .i_rdata_valid(rvalid), .o_done(bdone),
        .o_pattern_pass(ppass), .o_pattern_fail(pfail), .o_walk_pass(wpass), .o_walk_fail(wfail));
    zbt_sram_controller #(.AW(AW), .DW(DW)) ctl (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_wr_en(wr), .i_addr(addr), .i_byte_en(be),
        .i_wdata(wdata), .o_rdata(rdata), .o_rdata_valid(rvalid), .o_sram_a(sa), .o_sram_cen_n(cen_n),
        .o_sram_oen_n(oen_n), .o_sram_wen_n(wen_n), .o_sram_ben_n(ben_n), .o_sram_adv_ld_n(adv_n),
        .o_sram_dq(dq_c), .o_sram_dq_oe(dq_oe), .i_sram_dq(dq_s));
    zbt_sram_model #(.AW(AW), .DW(DW), .STUCK0_BIT(STUCK), .OPEN_ADDR(OPEN)) mdl (
        .clk(clk), .a(sa), .cen_n(cen_n), .oen_n(oen_n), .wen_n(wen_n), .adv_ld_n(adv_n), .ben_n(ben_n),
        .dq_in(dq_c), .dq_oe(dq_oe), .dq_out(dq_s), .dq_drive(dq_drv), .errors(merr));

    initial begin
        done = 0; fails = 0;
        rst_n = 0; repeat (3) @(negedge clk); rst_n = 1;
        fork
            wait (bdone === 1'b1);
            begin repeat (5000) @(negedge clk); end
        join_any
        disable fork;
        if (bdone !== 1'b1) begin fails++; $display("[FAIL] %s: BIST never finished", NAME); end
        if ({ppass, pfail} !== (EXP_PAT ? 2'b10 : 2'b01)) begin fails++; $display("[FAIL] %s: pattern pass/fail %b%b", NAME, ppass, pfail); end
        if ({wpass, wfail} !== (EXP_WALK ? 2'b10 : 2'b01)) begin fails++; $display("[FAIL] %s: walk pass/fail %b%b", NAME, wpass, wfail); end
        if (merr) begin fails++; $display("[FAIL] %s: %0d SRAM protocol errors", NAME, merr); end
        if (fails == 0) $display("[PASS] %s: pattern %s, walk %s as expected", NAME, EXP_PAT ? "pass" : "fail", EXP_WALK ? "pass" : "fail");
        done = 1;
    end
endmodule

module zbt_sram_controller_tb;
    logic [6:0] d; int f [7];
    zbt_cfg_tb  #(.WL(2), .RL(2), .NAME("C1")) c1 (.done(d[0]), .fails(f[0]));
    zbt_cfg_tb  #(.WL(1), .RL(1), .NAME("C2")) c2 (.done(d[1]), .fails(f[1]));
    zbt_cfg_tb  #(.WL(3), .RL(3), .NAME("C3")) c3 (.done(d[2]), .fails(f[2]));
    zbt_cfg_tb  #(.WL(4), .RL(4), .NAME("C4")) c4 (.done(d[3]), .fails(f[3]));
    zbt_bist_tb #(.NAME("B1")) b1 (.done(d[4]), .fails(f[4]));
    zbt_bist_tb #(.STUCK(20), .EXP_PAT(0), .EXP_WALK(1), .NAME("B2")) b2 (.done(d[5]), .fails(f[5]));
    zbt_bist_tb #(.OPEN(3), .EXP_PAT(1), .EXP_WALK(0), .NAME("B3")) b3 (.done(d[6]), .fails(f[6]));
    initial begin
        int total;
        wait (&d === 1'b1);
        total = 0; foreach (f[i]) total += f[i];
        if (total == 0) $display("[zbt_sram_controller_tb] SIMULATION PASS");
        else begin
            $display("[zbt_sram_controller_tb] SIMULATION FAIL");
            $fatal(1, "zbt_sram_controller_tb: %0d checks failed", total);
        end
        $finish;
    end
    initial begin #20ms; $fatal(1, "zbt_sram_controller_tb: timeout"); end
endmodule
`default_nettype wire
