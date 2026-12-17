//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_fpu_tb.sv
//  Module:      mips32_1x4_fpu_tb
//  Description:
//      Per-core FPU integration (cpu/fpu_integration) with four real mips32_1 cores, all
//      running from reset, and FPU_ENABLE = 4'b0111: cores 0-2 have their own CP1, core 3
//      has none. Every core runs the same ROM program at the same time:
//        - s0 = CPUNum (EBase), log at physical core * 0x40 (kseg1);
//        - set Status.CU1, log Config1;
//        - CTC1 FCSR = CPUNum, so each core rounds in its own mode (nearest, zero, +inf);
//        - DIV.S 1.0 / 3.0 (0x3EAAAAAB up, 0x3EAAAAAA down), CVT.S.W of CPUNum + 1 and
//          ADD.S of that with itself, then log both results and FCSR.
//      Checks: each core with an FPU logs Config1.FP = 1, 1/3 rounded in its own RM (so
//      no core's FCSR leaks into another's), 2 * (CPUNum + 1) from its own FPRs, and FCSR
//      = its RM with Flags.I from the divide. Core 3 logs Config1.FP = 0 and takes
//      Coprocessor Unusable (CE = 1) on the CTC1, logging nothing from the FP code.
//      +WAITS=n adds random HREADY stalls on both buses.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_fpu_tb;
    // Registers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, S0 = 16, S2 = 18;

    // Per-core log at physical (core * 0x40)
    localparam int LOG_F3 = 'h00, LOG_F4 = 'h04, LOG_FCSR = 'h08, LOG_DONE = 'h0C,
                   LOG_CAUSE = 'h10, LOG_EPC = 'h14, LOG_CONFIG1 = 'h18;
    localparam logic [3:0] FPU_MASK = 4'b0111;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int   waits = 0;
    logic i_ready = 1'b1;
    logic d_ready = 1'b1;

    wire         i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    wire [31:0]  i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    wire [2:0]   i_HSIZE, d_HSIZE;
    wire [1:0]   i_HTRANS, d_HTRANS;
    wire [3:0]   i_HPROT, d_HPROT;

    logic [31:0] rom [0:2047];
    logic [31:0] ram [0:1023];
    logic [31:0] i_dp_adr = '0;
    logic        d_dp = 1'b0;
    logic        d_dp_wr = 1'b0;
    logic [31:0] d_dp_adr = '0;

    wire [31:0] i_HRDATA = rom[i_dp_adr[12:2]];
    wire [31:0] d_HRDATA = (d_dp && !d_dp_wr) ? ram[d_dp_adr[11:2]] : 32'hDEAD_BEEF;

    mips32_1x4 #(.FPU_ENABLE(FPU_MASK)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA), .i_HREADY(i_ready),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_ready),
        .hw_irq(6'b0), .nmi('0), .soft_reset('0), .dint('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-----------------------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------------------
    int pass_cnt = 0, fail_cnt = 0;

    task automatic check(input bit ok, input string name);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s (t=%0t)", name, $time);
        end
    endtask

    function automatic logic [31:0] log_word(input int core, input int off);
        log_word = ram[(core * 'h40 + off) >> 2];
    endfunction

    //-----------------------------------------------------------------------------------
    // Bus models
    //-----------------------------------------------------------------------------------
    always @(negedge clk) begin
        i_ready = (waits == 0) || ($urandom_range(waits) == 0);
        d_ready = (waits == 0) || ($urandom_range(waits) == 0);
    end

    always_ff @(posedge clk) begin
        if (i_ready && i_HSEL && i_HTRANS[1]) i_dp_adr <= i_HADDR;
    end

    always @(posedge clk) begin
        if (rst_n && d_ready) begin
            if (d_dp && d_dp_wr) ram[d_dp_adr[11:2]] = d_HWDATA;
            d_dp     <= d_HSEL && d_HTRANS[1];
            d_dp_wr  <= d_HWRITE;
            d_dp_adr <= d_HADDR;
        end
    end

    //-----------------------------------------------------------------------------------
    // Assembler
    //-----------------------------------------------------------------------------------
    int pc = 0;
    int ctc1_pc = 0;

    task automatic emit(input logic [31:0] w);
        rom[pc] = w;
        pc++;
    endtask

    task automatic i_type(input int op, input int rs, input int rt, input int imm);
        emit({6'(op), 5'(rs), 5'(rt), 16'(imm)});
    endtask

    task automatic r_type(input int rs, input int rt, input int rd, input int sa, input int fn);
        emit({6'd0, 5'(rs), 5'(rt), 5'(rd), 5'(sa), 6'(fn)});
    endtask

    task automatic nop();                                emit(32'h0); endtask
    task automatic lui(input int t, input int i);        i_type('h0F, 0, t, i); endtask
    task automatic ori(input int t, input int s, input int i);   i_type('h0D, s, t, i); endtask
    task automatic andi(input int t, input int s, input int i);  i_type('h0C, s, t, i); endtask
    task automatic addiu(input int t, input int s, input int i); i_type('h09, s, t, i); endtask
    task automatic sw(input int t, input int off, input int b);  i_type('h2B, b, t, off); endtask
    task automatic addu(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h21); endtask
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic spin();                               emit(32'h1000_FFFF); nop(); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask
    task automatic mtc0(input int t, input int rd);
        emit({6'h10, 5'h04, 5'(t), 5'(rd), 11'h000});
    endtask
    // COP1: moves (sub = MF 0, CF 2, MT 4, CT 6) and arithmetic (fmt S = 0x10, W = 0x14)
    task automatic cop1_move(input int sub, input int t, input int fs);
        emit({6'h11, 5'(sub), 5'(t), 5'(fs), 11'h000});
    endtask
    task automatic cop1_op(input int fmt, input int ft, input int fs, input int fd, input int fn);
        emit({6'h11, 5'(fmt), 5'(ft), 5'(fs), 5'(fd), 6'(fn)});
    endtask

    task automatic assemble();
        // Every core: s0 = core number, s2 = own log (kseg1)
        mfc0(S0, 15, 1);
        nop(); nop(); nop(); nop();
        andi(S0, S0, 'h3FF);
        lui(S2, 'hA000);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        lui(T1, 'h2040);                // CU1, BEV (ERL clear)
        mtc0(T1, 12);
        nop(); nop();
        mfc0(T3, 16, 1);                // Config1
        nop();
        sw(T3, LOG_CONFIG1, S2);
        ctc1_pc = pc;
        cop1_move(6, S0, 31);           // ctc1 s0, FCSR (RM = core; core 3 traps here)
        lui(T0, 'h3F80);
        cop1_move(4, T0, 5);            // mtc1 1.0, $f5
        lui(T0, 'h4040);
        cop1_move(4, T0, 6);            // mtc1 3.0, $f6
        cop1_op('h10, 6, 5, 4, 'h03);   // div.s   $f4, $f5, $f6 (1/3, rounded in RM)
        addiu(T2, S0, 1);
        cop1_move(4, T2, 1);            // mtc1 core + 1, $f1
        cop1_op('h14, 0, 1, 2, 'h20);   // cvt.s.w $f2, $f1
        cop1_op('h10, 2, 2, 3, 'h00);   // add.s   $f3, $f2, $f2
        cop1_move(0, T0, 3);            // mfc1 t0, $f3
        sw(T0, LOG_F3, S2);
        cop1_move(0, T0, 4);            // mfc1 t0, $f4
        sw(T0, LOG_F4, S2);
        cop1_move(2, T0, 31);           // cfc1 t0, FCSR
        sw(T0, LOG_FCSR, S2);
        ori(T0, ZERO, 'h600D);
        sw(T0, LOG_DONE, S2);
        spin();

        // General exception vector (BFC0_0380)
        pc = 'h380 / 4;
        mfc0(T0, 13, 0);
        nop();
        sw(T0, LOG_CAUSE, S2);
        mfc0(T0, 14, 0);
        nop();
        sw(T0, LOG_EPC, S2);
        spin();
    endtask

    //-----------------------------------------------------------------------------------
    // Test
    //-----------------------------------------------------------------------------------
    // 1/3 in RM nearest, toward zero, toward +inf
    localparam logic [31:0] THIRD [3] = '{32'h3EAA_AAAB, 32'h3EAA_AAAA, 32'h3EAA_AAAB};
    // 2 * (core + 1): 2.0, 4.0, 6.0
    localparam logic [31:0] TWICE [3] = '{32'h4000_0000, 32'h4080_0000, 32'h40C0_0000};

    function automatic bit all_logged();
        return log_word(0, LOG_DONE) == 32'h600D && log_word(1, LOG_DONE) == 32'h600D &&
               log_word(2, LOG_DONE) == 32'h600D && log_word(3, LOG_EPC) != 0;
    endfunction

    initial begin
        void'($value$plusargs("WAITS=%d", waits));
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        assemble();

        repeat (300) @(posedge clk);    // the I-caches sweep their tags first
        rst_n = 1'b1;

        while (!all_logged() && $time < 50ms) @(posedge clk);
        repeat (50) @(posedge clk);

        for (int c = 0; c < 3; c++) begin
            check(log_word(c, LOG_CONFIG1)[0] == 1'b1,
                  $sformatf("core %0d: Config1.FP = 1 (%h)", c, log_word(c, LOG_CONFIG1)));
            check(log_word(c, LOG_DONE) == 32'h600D,
                  $sformatf("core %0d: FP code ran to the end (%h)", c, log_word(c, LOG_DONE)));
            check(log_word(c, LOG_F4) == THIRD[c],
                  $sformatf("core %0d: 1/3 rounded in its own RM %0d = %h (%h)", c, c, THIRD[c],
                            log_word(c, LOG_F4)));
            check(log_word(c, LOG_F3) == TWICE[c],
                  $sformatf("core %0d: add.s of its own $f2 = %0d.0 (%h)", c, 2 * (c + 1),
                            log_word(c, LOG_F3)));
            check(log_word(c, LOG_FCSR) == 32'(32'h4 | c),
                  $sformatf("core %0d: FCSR = RM %0d, Flags.I from the divide (%h)", c, c,
                            log_word(c, LOG_FCSR)));
            check(log_word(c, LOG_CAUSE) == 0,
                  $sformatf("core %0d: no exception (Cause %h)", c, log_word(c, LOG_CAUSE)));
        end
        check(log_word(3, LOG_CONFIG1)[0] == 1'b0,
              $sformatf("core 3: Config1.FP = 0 (%h)", log_word(3, LOG_CONFIG1)));
        check(log_word(3, LOG_CAUSE)[6:2] == 5'd11,
              $sformatf("core 3: ExcCode = CpU (%0d)", log_word(3, LOG_CAUSE)[6:2]));
        check(log_word(3, LOG_CAUSE)[29:28] == 2'd1,
              $sformatf("core 3: Cause.CE = 1 (%0d)", log_word(3, LOG_CAUSE)[29:28]));
        check(log_word(3, LOG_EPC) == 32'hBFC0_0000 + 32'(ctc1_pc * 4),
              $sformatf("core 3: EPC = the CTC1 (%h)", log_word(3, LOG_EPC)));
        check(log_word(3, LOG_DONE) == 0 && log_word(3, LOG_F3) == 0 && log_word(3, LOG_FCSR) == 0,
              "core 3: no FP results logged");

        $display("INFO: WAITS=%0d: ended at %0t", waits, $time);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_fpu_tb");
        else               $fatal(1, "FAIL: mips32_1x4_fpu_tb");
        $finish;
    end

    initial begin
        #100ms;
        $fatal(1, "mips32_1x4_fpu_tb timeout");
    end
endmodule

`default_nettype wire
