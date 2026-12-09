//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sysace_mpu_controller_tb.sv
// Module:      sysace_mpu_controller_tb
// Description: Self-checking bench for sysace_mpu_controller and sysace_bist (VER-042).
//              sysace_mpu_model is an asynchronous MPU-port slave with the register map
//              sysace_bist uses (CONTROLREG $18, STATUSREG $04, MPULBA $10, SECCNTCMD $14,
//              VERSIONREG $16, DATABUFFER $40): MPULOCK follows MPULOCKREQ after a delay,
//              DATABUFRDY rises some time after the read-sector command, and DATABUFFER
//              returns a word sequence. It checks the bus timing of every cycle: CEN#
//              and the address held from SETUP_CYCLES before the strobe to HOLD_CYCLES
//              after it, OEN#/WEN# asserted for STROBE_CYCLES, never both, and write data
//              driven for the whole write strobe and never during a read.
//                M1 the controller alone (setup/strobe/hold 3/2/2): 200 random register
//                   writes and reads; every read returns the register's value and
//                   o_rdata_valid pulses once per read;
//                B1 sysace_bist with a card present: device detected (VERSIONREG read),
//                   card present, the sector read completes, no failure, and the BIST
//                   wrote MPULOCKREQ, LBA 0 and the read-1-sector command and drained
//                   exactly 16 DATABUFFER words;
//                B2 no card (CFDETECT 0): detected, card absent, no sector read, done;
//                B3 the lock is never granted: o_fail after the poll timeout, then it
//                   carries on (best effort) and completes;
//                B4 DATABUFRDY never rises: o_fail, no read pass, done.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module sysace_mpu_model #(
    parameter int SETUP = 4, parameter int STROBE = 4, parameter int HOLD = 4,
    parameter bit CF_PRESENT = 1, parameter bit LOCK_OK = 1, parameter bit BUF_OK = 1
) (
    input  wire        clk,
    input  wire        rst_n,        // monitor only out of reset
    input  wire [6:0]  mpa,
    input  wire        cen_n, oen_n, wen_n,
    input  wire [15:0] mpd_ctl,      // controller's drive
    input  wire        mpd_oe,
    output logic [15:0] mpd_dev,     // model's drive
    output int         errors,
    output int         buf_reads
);
    int writes [$];                  // {addr, data} of every write (read hierarchically)
    logic [15:0] regs [0:127];
    int lock_delay, buf_delay;
    logic [15:0] buf_word;
    // Bus timing monitor state
    int setup_cnt, strobe_cnt, hold_cnt;
    bit in_strobe, was_wr;
    logic [6:0] cyc_addr;
    logic [15:0] last_wdata;         // declared before the monitor that reads it (Questa)

    initial begin
        errors = 0; buf_reads = 0; lock_delay = -1; buf_delay = -1; buf_word = 16'hC000;
        foreach (regs[i]) regs[i] = '0;
        regs[7'h16] = 16'h2A5B;                         // VERSIONREG
        regs[7'h04][4] = CF_PRESENT;                    // CFDETECT
        setup_cnt = 0; strobe_cnt = 0; hold_cnt = 0; in_strobe = 0;
    end

    function automatic logic [15:0] status();
        return regs[7'h04];
    endfunction

    // Read data while selected and OE# low.
    always_comb mpd_dev = (!cen_n && !oen_n) ? ((mpa == 7'h40) ? buf_word : regs[mpa]) : 16'hzzzz;

    always @(posedge clk) begin
        // Lock and buffer-ready delays
        if (lock_delay > 0) lock_delay--;
        else if (lock_delay == 0) begin regs[7'h04][1] = LOCK_OK; lock_delay = -1; end
        if (buf_delay > 0) buf_delay--;
        else if (buf_delay == 0) begin regs[7'h04][5] = BUF_OK; buf_delay = -1; end

        // Timing monitor, sampled at each edge (out of reset only).
        if (!rst_n) begin
            setup_cnt = 0; strobe_cnt = 0; hold_cnt = 0; in_strobe = 0;
        end else if (cen_n) begin
            if (in_strobe) begin errors++; $display("[MODEL] CEN# rose during a strobe"); end
            if (setup_cnt != 0 || hold_cnt != 0)
                if (hold_cnt != 0 && hold_cnt < HOLD) begin errors++; $display("[MODEL] hold %0d < %0d", hold_cnt, HOLD); end
            setup_cnt = 0; hold_cnt = 0; strobe_cnt = 0;
        end else begin
            if (setup_cnt == 0 && strobe_cnt == 0 && hold_cnt == 0) cyc_addr = mpa;
            if (mpa !== cyc_addr) begin errors++; $display("[MODEL] address changed in a cycle"); end
            if (!oen_n && !wen_n) begin errors++; $display("[MODEL] OE# and WE# both low"); end
            if (!oen_n || !wen_n) begin
                if (!in_strobe && setup_cnt < SETUP) begin errors++; $display("[MODEL] setup %0d < %0d", setup_cnt, SETUP); end
                in_strobe = 1; was_wr = !wen_n; strobe_cnt++;
                if (!wen_n && !mpd_oe) begin errors++; $display("[MODEL] write data not driven"); end
                if (!oen_n && mpd_oe)  begin errors++; $display("[MODEL] FPGA drives during a read"); end
            end else if (in_strobe) begin
                // strobe just ended: act on it
                if (strobe_cnt != STROBE) begin errors++; $display("[MODEL] strobe %0d != %0d", strobe_cnt, STROBE); end
                in_strobe = 0; hold_cnt = 1;
                if (was_wr) begin
                    writes.push_back({cyc_addr, last_wdata});
                    regs[cyc_addr] = last_wdata;
                    if (cyc_addr == 7'h18 && last_wdata[1]) lock_delay = 6;
                    if (cyc_addr == 7'h14 && last_wdata == 16'h0301) buf_delay = 20;
                end else if (cyc_addr == 7'h40) begin
                    buf_reads++; buf_word = buf_word + 1;
                end
            end else if (hold_cnt > 0) hold_cnt++;
            else setup_cnt++;
        end
    end
    always @(posedge clk) if (!wen_n && mpd_oe) last_wdata <= mpd_ctl;
endmodule

module sysace_bist_run #(parameter string NAME = "B", parameter bit CF = 1, parameter bit LOCK = 1,
                         parameter bit BUF = 1)
                        (output logic done_o, output int fails);
    logic clk = 0; always #5 clk = ~clk;
    logic rst_n;
    wire req, wr, rvalid, busy, done, det, cfp, rpass, fail;
    wire [6:0] addr; wire [15:0] wdata, rdata, ver;
    wire [6:0] mpa; wire cen_n, oen_n, wen_n, sclk, mpd_oe; wire [15:0] mpd_ctl, mpd_dev;
    int merr, bufr;

    sysace_bist #(.POLL_TIMEOUT(30), .DATABUFFER_WORDS(16)) bist (
        .i_clk(clk), .i_rst_n(rst_n), .o_req(req), .o_wr_en(wr), .o_addr(addr), .o_wdata(wdata),
        .i_rdata(rdata), .i_rdata_valid(rvalid), .i_busy(busy), .o_done(done), .o_version(ver),
        .o_device_detect(det), .o_cf_present(cfp), .o_read_pass(rpass), .o_fail(fail));
    sysace_mpu_controller ctl (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_wr_en(wr), .i_addr(addr), .i_wdata(wdata),
        .o_rdata(rdata), .o_rdata_valid(rvalid), .o_busy(busy), .o_mpa(mpa), .o_cen_n(cen_n),
        .o_oen_n(oen_n), .o_wen_n(wen_n), .o_sysace_clk(sclk), .o_mpd_out(mpd_ctl), .o_mpd_oe(mpd_oe),
        .i_mpd_in(mpd_dev));
    sysace_mpu_model #(.CF_PRESENT(CF), .LOCK_OK(LOCK), .BUF_OK(BUF)) mdl (
        .clk(clk), .rst_n(rst_n), .mpa(mpa), .cen_n(cen_n), .oen_n(oen_n), .wen_n(wen_n), .mpd_ctl(mpd_ctl),
        .mpd_oe(mpd_oe), .mpd_dev(mpd_dev), .errors(merr), .buf_reads(bufr));

    task automatic chk(input string n, input logic c);
        if (!c) begin fails++; $display("[FAIL] %s: %s", NAME, n); end
    endtask

    initial begin
        done_o = 0; fails = 0;
        rst_n = 0; repeat (3) @(negedge clk); rst_n = 1;
        fork
            wait (done === 1'b1);
            begin repeat (60000) @(negedge clk); end
        join_any
        disable fork;
        repeat (5) @(negedge clk);
        chk("done", done === 1'b1);
        chk("device detected, VERSIONREG read", det === 1'b1 && ver === 16'h2A5B);
        chk($sformatf("%0d bus protocol errors", merr), merr == 0);
        chk("first write requests the MPU lock", mdl.writes.size() > 0 && mdl.writes[0] == {7'h18, 16'h0002});
        if (CF && LOCK && BUF) begin
            chk("card present", cfp === 1'b1);
            chk("read pass, no fail", rpass === 1'b1 && fail === 1'b0);
            chk("LBA 0 then read-1-sector command written",
                mdl.writes.size() == 3 && mdl.writes[1] == {7'h10, 16'h0000} && mdl.writes[2] == {7'h14, 16'h0301});
            chk($sformatf("16 DATABUFFER words read (%0d)", bufr), bufr == 16);
        end
        if (!CF) begin
            chk("card absent", cfp === 1'b0);
            chk("no sector read", rpass === 1'b0 && bufr == 0 && mdl.writes.size() == 1);
            chk("no fail", fail === 1'b0);
        end
        if (!LOCK) begin
            chk("fail after the lock poll timeout", fail === 1'b1);
            chk("carries on and reads the sector", rpass === 1'b1 && bufr == 16);
        end
        if (!BUF) begin
            chk("fail after the buffer poll timeout", fail === 1'b1);
            chk("no read pass", rpass === 1'b0 && bufr == 0);
        end
        if (fails == 0) $display("[PASS] %s", NAME);
        done_o = 1;
    end
endmodule

module sysace_ctl_run (output logic done_o, output int fails);
    localparam int SU = 3, ST = 2, HO = 2;
    logic clk = 0; always #5 clk = ~clk;
    logic rst_n, req, wr; logic [6:0] addr; logic [15:0] wdata;
    wire [15:0] rdata; wire rvalid, busy;
    wire [6:0] mpa; wire cen_n, oen_n, wen_n, sclk, mpd_oe; wire [15:0] mpd_ctl, mpd_dev;
    int merr, bufr;
    sysace_mpu_controller #(.SETUP_CYCLES(SU), .STROBE_CYCLES(ST), .HOLD_CYCLES(HO)) ctl (
        .i_clk(clk), .i_rst_n(rst_n), .i_req(req), .i_wr_en(wr), .i_addr(addr), .i_wdata(wdata),
        .o_rdata(rdata), .o_rdata_valid(rvalid), .o_busy(busy), .o_mpa(mpa), .o_cen_n(cen_n),
        .o_oen_n(oen_n), .o_wen_n(wen_n), .o_sysace_clk(sclk), .o_mpd_out(mpd_ctl), .o_mpd_oe(mpd_oe),
        .i_mpd_in(mpd_dev));
    sysace_mpu_model #(.SETUP(SU), .STROBE(ST), .HOLD(HO)) mdl (
        .clk(clk), .rst_n(rst_n), .mpa(mpa), .cen_n(cen_n), .oen_n(oen_n), .wen_n(wen_n), .mpd_ctl(mpd_ctl),
        .mpd_oe(mpd_oe), .mpd_dev(mpd_dev), .errors(merr), .buf_reads(bufr));
    logic [15:0] refr [0:127];
    int valids = 0;
    always @(posedge clk) if (rvalid) valids++;
    initial begin
        int bad, reads;
        done_o = 0; fails = 0; bad = 0; reads = 0;
        foreach (refr[i]) refr[i] = '0;
        refr[7'h16] = 16'h2A5B; refr[7'h04][4] = 1'b1;
        rst_n = 0; req = 0; wr = 0; addr = 0; wdata = 0;
        repeat (3) @(negedge clk); rst_n = 1;
        for (int n = 0; n < 200; n++) begin
            // Even address 0x20..0x3E: bit 5 set, bits 4:1 random. No size cast on $urandom_range:
            // Questa (+acc) returned Z bits for 7'(... $urandom_range ...).
            automatic int unsigned r = $urandom_range(0, 15);
            automatic logic [6:0] a = (n % 4 == 0) ? 7'h16 : {2'b01, r[3:0], 1'b0};
            @(negedge clk); while (busy) @(negedge clk);
            req = 1; wr = (a != 7'h16) && $urandom_range(0, 1); addr = a; wdata = $urandom();
            @(negedge clk); req = 0;
            if (wr) refr[a] = wdata;
            else begin
                reads++;
                while (!rvalid) @(negedge clk);
                if (rdata !== refr[a]) begin bad++; $display("[sysace M1] read %h = %h exp %h", a, rdata, refr[a]); end
            end
        end
        repeat (20) @(negedge clk);
        if (bad) begin fails++; $display("[FAIL] M1: %0d wrong reads", bad); end
        if (merr) begin fails++; $display("[FAIL] M1: %0d bus protocol errors", merr); end
        if (valids != 200) begin fails++; $display("[FAIL] M1: %0d o_rdata_valid pulses for 200 cycles", valids); end
        if (fails == 0) $display("[PASS] M1: %0d reads, %0d writes", reads, 200 - reads);
        done_o = 1;
    end
endmodule

module sysace_mpu_controller_tb;
    logic [4:0] d; int f [5];
    sysace_ctl_run  m1 (.done_o(d[0]), .fails(f[0]));
    sysace_bist_run #(.NAME("B1")) b1 (.done_o(d[1]), .fails(f[1]));
    sysace_bist_run #(.NAME("B2"), .CF(0)) b2 (.done_o(d[2]), .fails(f[2]));
    sysace_bist_run #(.NAME("B3"), .LOCK(0)) b3 (.done_o(d[3]), .fails(f[3]));
    sysace_bist_run #(.NAME("B4"), .BUF(0)) b4 (.done_o(d[4]), .fails(f[4]));
    initial begin
        int total;
        wait (&d === 1'b1);
        total = 0; foreach (f[i]) total += f[i];
        if (total == 0) $display("[sysace_mpu_controller_tb] SIMULATION PASS");
        else begin
            $display("[sysace_mpu_controller_tb] SIMULATION FAIL");
            $fatal(1, "sysace_mpu_controller_tb: %0d checks failed", total);
        end
        $finish;
    end
    initial begin #20ms; $fatal(1, "sysace_mpu_controller_tb: timeout"); end
endmodule
`default_nettype wire
