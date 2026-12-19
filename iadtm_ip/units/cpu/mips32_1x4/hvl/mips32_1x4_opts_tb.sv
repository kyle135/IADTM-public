//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mips32_1x4_opts_tb.sv
//  Module:      mips32_1x4_opts_tb
//  Description:
//      The mips32_1 options and per-core inputs that mips32_1x4 passes through (FEAT-051).
//      OPTS = 1 builds every core with SHADOW_SETS = 4, BIG_ENDIAN, EJTAG, MIPS16,
//      SMALL_PAGES and a 32-entry TLB;
//      OPTS = 0 builds the defaults. Every core runs the same ROM program from reset:
//        - s2 = its log at physical core * 0x40 (kseg1);
//        - Status.NMI or Status.SR set (an NMI or a soft reset, which enter at the reset
//          vector): log Status and ErrorEPC, then spin;
//        - else log Config, Config1 and SRSCtl and a done word, then spin.
//      The debug vector (0xBFC0_0480) logs Debug and DEPC and spins.
//      Once every core has logged, the bench raises nmi[2], soft_reset[1] and dint[3]
//      together. Checks: each core's Config.BE, Config1.CA and Config1.EP and SRSCtl.HSS
//      match the options; with OPTS = 1 core 2 alone takes an NMI, core 1 alone a soft
//      reset and core 3 alone a debug interrupt, each with ErrorEPC or DEPC at the spin
//      loop; core 0 logs none of them. With OPTS = 0 core 2 and core 1 still take theirs
//      and core 3 ignores dint (no EJTAG). +WAITS=n adds random HREADY stalls.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_opts_tb #(
    parameter bit OPTS = 1'b1
);
    // Registers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, S0 = 16, S2 = 18;

    // Per-core log at physical (core * 0x40)
    localparam int LOG_CONFIG = 'h00, LOG_CONFIG1 = 'h04, LOG_SRSCTL = 'h08, LOG_DONE = 'h0C,
                   LOG_STATUS = 'h10, LOG_ERREPC = 'h14, LOG_DEBUG = 'h18, LOG_DEPC = 'h1C,
                   LOG_CONFIG3 = 'h20;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    logic [3:0] nmi = '0, soft_reset = '0, dint = '0;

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

    mips32_1x4 #(.SHADOW_SETS(OPTS ? 4 : 1), .BIG_ENDIAN(OPTS), .EJTAG(OPTS), .MIPS16(OPTS),
                 .SMALL_PAGES(OPTS), .TLB_ENTRIES(OPTS ? 32 : 16)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA), .i_HREADY(i_ready),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_ready),
        .hw_irq(6'b0), .nmi(nmi), .soft_reset(soft_reset), .dint(dint),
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
    task automatic srl(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h02); endtask
    task automatic beq(input int s, input int t, input int off); i_type('h04, s, t, off); endtask

    int spin_pc = 0;

    task automatic assemble();
        int br_pc;
        // Every core: s0 = core number, s2 = own log (kseg1)
        mfc0(S0, 15, 1);
        nop(); nop(); nop(); nop();
        andi(S0, S0, 'h3FF);
        lui(S2, 'hA000);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        mfc0(T2, 12, 0);                // Status
        nop();
        srl(T3, T2, 19);
        andi(T3, T3, 3);                // {SR, NMI}
        br_pc = pc;
        beq(T3, ZERO, 0);               // patched below: normal start-up
        nop();
        sw(T2, LOG_STATUS, S2);         // NMI or soft reset
        mfc0(T0, 30, 0);                // ErrorEPC
        nop();
        sw(T0, LOG_ERREPC, S2);
        spin();
        rom[br_pc][15:0] = 16'(pc - br_pc - 1);
        mfc0(T0, 16, 0);                // Config
        nop();
        sw(T0, LOG_CONFIG, S2);
        mfc0(T0, 16, 1);                // Config1
        nop();
        sw(T0, LOG_CONFIG1, S2);
        mfc0(T0, 16, 3);                // Config3
        nop();
        sw(T0, LOG_CONFIG3, S2);
        mfc0(T0, 12, 2);                // SRSCtl
        nop();
        sw(T0, LOG_SRSCTL, S2);
        ori(T0, ZERO, 'h600D);
        sw(T0, LOG_DONE, S2);
        spin_pc = pc;
        spin();

        // Debug exception vector (BFC0_0480, ProbEn = 0)
        pc = 'h480 / 4;
        mfc0(T0, 23, 0);                // Debug
        nop();
        sw(T0, LOG_DEBUG, S2);
        mfc0(T0, 24, 0);                // DEPC
        nop();
        sw(T0, LOG_DEPC, S2);
        spin();
    endtask

    //-----------------------------------------------------------------------------------
    // Test
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SPIN_LO = 32'hBFC0_0000;

    function automatic bit at_spin(input logic [31:0] a);
        return a == SPIN_LO + 32'(spin_pc * 4) || a == SPIN_LO + 32'(spin_pc * 4 + 4);
    endfunction

    function automatic bit all_done();
        for (int c = 0; c < 4; c++) if (log_word(c, LOG_DONE) != 32'h600D) return 0;
        return 1;
    endfunction

    initial begin
        void'($value$plusargs("WAITS=%d", waits));
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        assemble();

        repeat (300) @(posedge clk);    // the I-caches sweep their tags first
        rst_n = 1'b1;

        while (!all_done() && $time < 50ms) @(posedge clk);
        for (int c = 0; c < 4; c++) begin
            check(log_word(c, LOG_DONE) == 32'h600D,
                  $sformatf("core %0d: start-up ran to the end (%h)", c, log_word(c, LOG_DONE)));
            check(log_word(c, LOG_CONFIG)[15] == OPTS,
                  $sformatf("core %0d: Config.BE = %0d (%h)", c, OPTS, log_word(c, LOG_CONFIG)));
            check(log_word(c, LOG_CONFIG1)[2:1] == {OPTS, OPTS},
                  $sformatf("core %0d: Config1.CA = EP = %0d (%h)", c, OPTS, log_word(c, LOG_CONFIG1)));
            check(log_word(c, LOG_CONFIG1)[30:25] == (OPTS ? 6'd31 : 6'd15),
                  $sformatf("core %0d: Config1.MMUSize-1 = %0d (%h)", c, OPTS ? 31 : 15, log_word(c, LOG_CONFIG1)));
            check(log_word(c, LOG_CONFIG3)[4] == OPTS,
                  $sformatf("core %0d: Config3.SP = %0d (%h)", c, OPTS, log_word(c, LOG_CONFIG3)));
            check(log_word(c, LOG_SRSCTL)[29:26] == (OPTS ? 4'd3 : 4'd0),
                  $sformatf("core %0d: SRSCtl.HSS = %0d (%h)", c, OPTS ? 3 : 0, log_word(c, LOG_SRSCTL)));
        end

        // One edge each, to a different core
        repeat (20) @(posedge clk);
        nmi[2] = 1'b1; soft_reset[1] = 1'b1; dint[3] = 1'b1;
        repeat (4) @(posedge clk);
        nmi = '0; soft_reset = '0; dint = '0;
        repeat (3000) @(posedge clk);

        check(log_word(2, LOG_STATUS)[20:19] == 2'b01,
              $sformatf("core 2: NMI taken, Status.NMI = 1, SR = 0 (%h)", log_word(2, LOG_STATUS)));
        check(at_spin(log_word(2, LOG_ERREPC)),
              $sformatf("core 2: ErrorEPC at the spin loop (%h)", log_word(2, LOG_ERREPC)));
        check(log_word(1, LOG_STATUS)[20:19] == 2'b10,
              $sformatf("core 1: soft reset taken, Status.SR = 1, NMI = 0 (%h)", log_word(1, LOG_STATUS)));
        check(at_spin(log_word(1, LOG_ERREPC)),
              $sformatf("core 1: ErrorEPC at the spin loop (%h)", log_word(1, LOG_ERREPC)));
        if (OPTS) begin
            check(log_word(3, LOG_DEBUG)[5] == 1'b1,
                  $sformatf("core 3: debug exception, Debug.DINT = 1 (%h)", log_word(3, LOG_DEBUG)));
            check(at_spin(log_word(3, LOG_DEPC)),
                  $sformatf("core 3: DEPC at the spin loop (%h)", log_word(3, LOG_DEPC)));
        end else begin
            check(log_word(3, LOG_DEBUG) == 0 && log_word(3, LOG_DEPC) == 0,
                  "core 3: dint ignored without EJTAG");
        end
        check(log_word(3, LOG_STATUS) == 0, "core 3: no NMI or soft reset");
        check(log_word(0, LOG_STATUS) == 0 && log_word(0, LOG_DEBUG) == 0,
              "core 0: no NMI, soft reset or debug exception");
        check(log_word(1, LOG_DEBUG) == 0 && log_word(2, LOG_DEBUG) == 0,
              "cores 1 and 2: no debug exception");

        $display("INFO: OPTS=%0d WAITS=%0d: ended at %0t", OPTS, waits, $time);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_opts_tb");
        else               $fatal(1, "FAIL: mips32_1x4_opts_tb");
        $finish;
    end

    initial begin
        #100ms;
        $fatal(1, "mips32_1x4_opts_tb timeout");
    end
endmodule

`default_nettype wire
