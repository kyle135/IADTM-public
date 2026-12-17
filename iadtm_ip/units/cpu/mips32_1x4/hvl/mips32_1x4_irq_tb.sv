//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_irq_tb.sv
//  Module:      mips32_1x4_irq_tb
//  Description:
//      Four real mips32_1 cores run one program from ROM through interrupt entry and ERET,
//      with memory stores contending on the shared data bus. The program is assembled by
//      the bench because the regression host has no MIPS toolchain.
//        1. IPI ring: 0 -> 1 -> 2 -> 3 -> 0 for ROUNDS rounds, each message naming its sender.
//        2. External routing: line 0 reaches one core; each handler moves it to the next
//           core by writing that core's IRQ_MASK, so it visits 2, 3, 0, 1 in turn.
//        3. Simultaneous IPIs: line 1 reaches all cores and each sends core 0 a message,
//           including core 0 itself; no message may be lost.
//      Every core's main loop stores two incrementing counts, and the monitor requires each
//      store to be exactly one higher than the last, so an interrupt that loses or repeats
//      an instruction fails. +WAITS=n adds random HREADY stalls on both buses,
//      in address and data phases: each cycle is ready with probability 1/(n+1).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_irq_tb;
    localparam int ROUNDS = 8;

    // Registers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, T4 = 12;
    localparam int S0 = 16, S1 = 17, S2 = 18, S3 = 19, S4 = 20, K0 = 26, K1 = 27;

    // Per-core log at physical (core * 0x40), offsets in bytes
    localparam int LOG_READY = 'h00, LOG_IPI_CNT = 'h04, LOG_IPI_LAST = 'h08, LOG_EXT_CNT = 'h0C;
    localparam int LOG_EXT_STAT = 'h10, LOG_SPIN = 'h14, LOG_FAIL = 'h18, LOG_IPI_OR = 'h20;
    localparam int LOG_LINE1 = 'h24, LOG_FAIL_EPC = 'h1C, LOG_SPIN2 = 'h28;
    // Shared words
    localparam int RING_DONE = 'h100, EXT_ACK = 'h104;
    // Register bank offsets
    localparam int IRQ_MASK = 'h0, IRQ_STATUS = 'h4, IPI_PENDING = 'h8, IPI_SET = 'hC;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int   waits = 0;
    logic i_ready = 1'b1;
    logic d_ready = 1'b1;
    logic [5:0] hw_irq = 6'b0;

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

    mips32_1x4 u_dut (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA), .i_HREADY(i_ready),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_ready),
        .hw_irq(hw_irq), .nmi('0), .soft_reset('0), .dint('0),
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
    // Bus models and store monitor
    //-----------------------------------------------------------------------------------
    logic [31:0] last_spin [4] = '{default: 32'd0};
    logic [31:0] last_spin2 [4] = '{default: 32'd0};
    int          spin_steps = 0;

    always @(negedge clk) begin
        i_ready = (waits == 0) || ($urandom_range(waits) == 0);
        d_ready = (waits == 0) || ($urandom_range(waits) == 0);
    end

    always_ff @(posedge clk) begin
        if (i_ready && i_HSEL && i_HTRANS[1]) i_dp_adr <= i_HADDR;
    end

    always @(posedge clk) begin
        if (rst_n && d_ready) begin
            if (d_dp && d_dp_wr) begin
                ram[d_dp_adr[11:2]] = d_HWDATA;
                for (int c = 0; c < 4; c++) begin
                    if (d_dp_adr == 32'(c * 'h40 + LOG_SPIN)) begin
                        if (d_HWDATA !== last_spin[c] + 32'd1) begin
                            fail_cnt++;
                            $display("FAIL: core %0d spin count %0d after %0d (t=%0t)",
                                     c, d_HWDATA, last_spin[c], $time);
                        end
                        last_spin[c] = d_HWDATA;
                        spin_steps++;
                    end
                    if (d_dp_adr == 32'(c * 'h40 + LOG_SPIN2)) begin
                        if (d_HWDATA !== last_spin2[c] + 32'd1) begin
                            fail_cnt++;
                            $display("FAIL: core %0d second count %0d after %0d (t=%0t)",
                                     c, d_HWDATA, last_spin2[c], $time);
                        end
                        last_spin2[c] = d_HWDATA;
                        spin_steps++;
                    end
                end
            end
            d_dp     <= d_HSEL && d_HTRANS[1];
            d_dp_wr  <= d_HWRITE;
            d_dp_adr <= d_HADDR;
            if (d_HSEL && d_HTRANS[1] && d_HADDR[31:12] != 20'h0) begin
                fail_cnt++;
                $display("FAIL: access to %h reached the external port (t=%0t)", d_HADDR, $time);
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Assembler
    //-----------------------------------------------------------------------------------
    localparam int L_BOOT_NOT0 = 0, L_POLL = 1, L_SPIN = 2, L_IPI = 3, L_NO_FWD = 4, L_ERET = 5;
    localparam int L_NOT_IPI = 6, L_LINE1 = 7, L_LINE1_WAIT = 8, L_EXT_WAIT = 9, L_BAD = 10;
    localparam int L_BAD_SPIN = 11, L_FWD = 12, NUM_LABELS = 13;

    int pc = 0;
    int label_at [NUM_LABELS];
    int fix_at [$];
    int fix_label [$];
    bit fix_is_jump [$];

    task automatic emit(input logic [31:0] w);
        rom[pc] = w;
        pc++;
    endtask

    task automatic label(input int l);
        label_at[l] = pc;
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
    task automatic lw(input int t, input int off, input int b);  i_type('h23, b, t, off); endtask
    task automatic sw(input int t, input int off, input int b);  i_type('h2B, b, t, off); endtask
    task automatic addu(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h21); endtask
    task automatic and_(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h24); endtask
    task automatic or_(input int d, input int s, input int t);   r_type(s, t, d, 0, 'h25); endtask
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic sllv(input int d, input int t, input int s);  r_type(s, t, d, 0, 'h04); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask
    task automatic mtc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h04, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask
    task automatic eret();                               emit(32'h4200_0018); endtask

    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        fix_is_jump.push_back(1'b0);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask
    task automatic j(input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        fix_is_jump.push_back(1'b1);
        emit({6'h02, 26'h0});
    endtask

    task automatic resolve();
        foreach (fix_at[i]) begin
            automatic int t = label_at[fix_label[i]];
            if (fix_is_jump[i])
                rom[fix_at[i]][25:0] = 26'((32'hBFC0_0000 >> 2) + t);
            else
                rom[fix_at[i]][15:0] = 16'(t - (fix_at[i] + 1));
        end
    endtask

    task automatic assemble();
        // Boot: s0 = core number, s1 = own register bank, s2 = own log
        mfc0(S0, 15, 1);
        andi(S0, S0, 'h3FF);
        lui(S1, 'hBFFE);
        sll(T0, S0, 4);
        addu(S1, S1, T0);
        lui(S2, 'hA000);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        lui(T4, 'h0040);                // Status: BEV, IM6 (IPI), IM3, IM2, IE
        ori(T4, T4, 'h4C01);
        bne(S0, ZERO, L_BOOT_NOT0);
        nop();

        // Core 0 waits for the others, routes external line 0 to core 2 only, starts the ring
        lui(T1, 'hA000);
        label(L_POLL);
        lw(T2, 'h40 + LOG_READY, T1);
        lw(T3, 'h80 + LOG_READY, T1);
        lw(T0, 'hC0 + LOG_READY, T1);
        and_(T2, T2, T3);
        and_(T2, T2, T0);
        beq(T2, ZERO, L_POLL);
        nop();
        lui(T1, 'hBFFE);
        ori(T0, ZERO, 'h3E);
        sw(T0, 'h00 + IRQ_MASK, T1);
        sw(T0, 'h10 + IRQ_MASK, T1);
        sw(T0, 'h30 + IRQ_MASK, T1);
        mtc0(T4, 12, 0);
        nop();
        nop();
        ori(T0, ZERO, 1);
        sw(T0, 'h10 + IPI_SET, T1);
        j(L_SPIN);
        nop();

        label(L_BOOT_NOT0);
        ori(T0, ZERO, 1);
        sw(T0, LOG_READY, S2);
        mtc0(T4, 12, 0);
        nop();
        nop();

        label(L_SPIN);
        addiu(S3, S3, 1);               // Two in a row: one can be in EX, the next in RD
        addiu(S4, S4, 1);
        sw(S3, LOG_SPIN, S2);
        sw(S4, LOG_SPIN2, S2);
        j(L_SPIN);
        nop();

        // General exception vector: 0xBFC0_0380
        if (pc > 'h380 / 4) $fatal(1, "boot code overruns the exception vector");
        pc = 'h380 / 4;
        mfc0(K0, 13, 0);
        andi(K1, K0, 'h7C);             // ExcCode must be Int
        bne(K1, ZERO, L_BAD);
        nop();
        andi(K1, K0, 'h4000);           // IP6: IPI
        beq(K1, ZERO, L_NOT_IPI);
        nop();

        // IPI: log and clear the messages, then pass the ring on
        lw(T0, IPI_PENDING, S1);
        sw(T0, LOG_IPI_LAST, S2);
        lw(T1, LOG_IPI_OR, S2);
        or_(T1, T1, T0);
        sw(T1, LOG_IPI_OR, S2);
        sw(T0, IPI_PENDING, S1);
        lw(T1, LOG_IPI_CNT, S2);
        addiu(T1, T1, 1);
        sw(T1, LOG_IPI_CNT, S2);
        bne(S0, ZERO, L_FWD);
        nop();
        // Core 0 ends the ring after ROUNDS messages
        addiu(T2, T1, -ROUNDS);
        beq(T2, ZERO, L_NO_FWD);
        nop();
        // A count above ROUNDS comes from phase 3: nothing to pass on
        andi(T2, T2, 'h8000);
        beq(T2, ZERO, L_ERET);
        nop();
        label(L_FWD);
        addiu(T2, S0, 1);               // Next core's bank
        andi(T2, T2, 3);
        sll(T2, T2, 4);
        lui(T3, 'hBFFE);
        addu(T3, T3, T2);
        ori(T4, ZERO, 1);               // Message bit names the sender
        sllv(T4, T4, S0);
        sw(T4, IPI_SET, T3);
        label(L_ERET);
        eret();
        nop();
        label(L_NO_FWD);
        lui(T1, 'hA000);
        ori(T0, ZERO, 1);
        sw(T0, RING_DONE, T1);
        eret();
        nop();

        label(L_NOT_IPI);
        andi(K1, K0, 'h0800);           // IP3: external line 1
        bne(K1, ZERO, L_LINE1);
        nop();
        andi(K1, K0, 'h0400);           // IP2: external line 0
        beq(K1, ZERO, L_BAD);
        nop();

        // External line 0: log, acknowledge, wait for it to drop, route it to the next core
        lw(T0, IRQ_STATUS, S1);
        sw(T0, LOG_EXT_STAT, S2);
        lw(T1, LOG_EXT_CNT, S2);
        addiu(T1, T1, 1);
        sw(T1, LOG_EXT_CNT, S2);
        lui(T1, 'hA000);
        addiu(T2, S0, 1);
        sw(T2, EXT_ACK, T1);
        label(L_EXT_WAIT);
        lw(T0, IRQ_STATUS, S1);
        andi(T0, T0, 1);
        bne(T0, ZERO, L_EXT_WAIT);
        nop();
        ori(T0, ZERO, 'h3E);
        sw(T0, IRQ_MASK, S1);
        addiu(T2, S0, 1);
        andi(T2, T2, 3);
        sll(T2, T2, 4);
        lui(T3, 'hBFFE);
        addu(T3, T3, T2);
        ori(T0, ZERO, 'h3F);
        sw(T0, IRQ_MASK, T3);
        eret();
        nop();

        // External line 1: every core sends core 0 a message at once
        label(L_LINE1);
        ori(T4, ZERO, 1);
        sllv(T4, T4, S0);
        lui(T3, 'hBFFE);
        sw(T4, IPI_SET, T3);
        ori(T0, ZERO, 1);
        sw(T0, LOG_LINE1, S2);
        label(L_LINE1_WAIT);
        lw(T0, IRQ_STATUS, S1);
        andi(T0, T0, 2);
        bne(T0, ZERO, L_LINE1_WAIT);
        nop();
        eret();
        nop();

        label(L_BAD);
        sw(K0, LOG_FAIL, S2);
        mfc0(K1, 14, 0);
        sw(K1, LOG_FAIL_EPC, S2);
        label(L_BAD_SPIN);
        j(L_BAD_SPIN);
        nop();

        resolve();
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    task automatic wait_for(input string what, input int cycles, ref bit done);
        int n = 0;
        while (!done && n < cycles) begin
            @(posedge clk);
            n++;
        end
        if (!done) begin
            $display("FAIL: timed out waiting for %s (t=%0t)", what, $time);
            for (int c = 0; c < 4; c++)
                $display("INFO: core %0d ipi %0d or %h ext %0d fail %h epc %h word %h spin %0d pending %h", c,
                         log_word(c, LOG_IPI_CNT), log_word(c, LOG_IPI_OR), log_word(c, LOG_EXT_CNT),
                         log_word(c, LOG_FAIL), log_word(c, LOG_FAIL_EPC),
                         rom[log_word(c, LOG_FAIL_EPC)[12:2]], log_word(c, LOG_SPIN),
                         u_dut.u_irq_ctrl.r_ipi_pending[c]);
            $fatal(1, "FAIL: mips32_1x4_irq_tb");
        end
    endtask

    bit cond;

    initial begin
        logic [31:0] spin_before [4];

        if (!$value$plusargs("WAITS=%d", waits)) waits = 0;
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        assemble();

        repeat (8) @(posedge clk);
        rst_n = 1'b1;

        // Phase 1: IPI ring
        begin
            automatic int n = 0;
            while (ram[RING_DONE >> 2] == 0 && n < 400000) begin
                @(posedge clk);
                n++;
            end
        end
        cond = (ram[RING_DONE >> 2] != 0);
        wait_for("the IPI ring", 1, cond);
        repeat (100 * (waits + 1)) @(posedge clk);
        for (int c = 0; c < 4; c++) begin
            check(log_word(c, LOG_IPI_CNT) == ROUNDS,
                  $sformatf("core %0d took %0d ring IPIs", c, log_word(c, LOG_IPI_CNT)));
            check(log_word(c, LOG_IPI_OR) == 32'(1 << ((c + 3) % 4)),
                  $sformatf("core %0d messages %h name the sender", c, log_word(c, LOG_IPI_OR)));
            check(u_dut.u_irq_ctrl.r_ipi_pending[c] == 0, $sformatf("core %0d IPI cleared", c));
        end

        // Phase 2: line 0 visits 2, 3, 0, 1 as each handler re-routes it
        for (int k = 0; k < 4; k++) begin
            automatic int e = (2 + k) % 4;
            automatic int n = 0;
            ram[EXT_ACK >> 2] = 0;
            hw_irq[0] = 1'b1;
            while (ram[EXT_ACK >> 2] == 0 && n < 100000) begin
                @(posedge clk);
                n++;
            end
            cond = (ram[EXT_ACK >> 2] != 0);
            wait_for("an external interrupt", 1, cond);
            check(ram[EXT_ACK >> 2] == 32'(e + 1),
                  $sformatf("line 0 pass %0d: taken by core %0d, expected %0d", k,
                            ram[EXT_ACK >> 2] - 1, e));
            check(log_word(e, LOG_EXT_STAT) == 32'h1,
                  $sformatf("core %0d IRQ_STATUS %h", e, log_word(e, LOG_EXT_STAT)));
            hw_irq[0] = 1'b0;
            repeat (300 * (waits + 1)) @(posedge clk);
            check(u_dut.u_irq_ctrl.r_irq_mask[e] == 6'h3E &&
                  u_dut.u_irq_ctrl.r_irq_mask[(e + 1) % 4] == 6'h3F,
                  $sformatf("core %0d handler moved line 0 on", e));
        end
        for (int c = 0; c < 4; c++)
            check(log_word(c, LOG_EXT_CNT) == 1,
                  $sformatf("core %0d took %0d external interrupts", c, log_word(c, LOG_EXT_CNT)));

        // Phase 3: all four cores message core 0 at once
        hw_irq[1] = 1'b1;
        begin
            automatic int n = 0;
            while (n < 100000 && !(log_word(0, LOG_LINE1) != 0 && log_word(1, LOG_LINE1) != 0 &&
                                   log_word(2, LOG_LINE1) != 0 && log_word(3, LOG_LINE1) != 0)) begin
                @(posedge clk);
                n++;
            end
            cond = (log_word(0, LOG_LINE1) != 0 && log_word(1, LOG_LINE1) != 0 &&
                    log_word(2, LOG_LINE1) != 0 && log_word(3, LOG_LINE1) != 0);
            wait_for("all cores to see line 1", 1, cond);
        end
        hw_irq[1] = 1'b0;
        repeat (400 * (waits + 1)) @(posedge clk);
        check(log_word(0, LOG_IPI_OR) == 32'h0F,
              $sformatf("core 0 received every message (%h)", log_word(0, LOG_IPI_OR)));
        check(log_word(0, LOG_IPI_CNT) > ROUNDS && log_word(0, LOG_IPI_CNT) <= ROUNDS + 4,
              $sformatf("core 0 took %0d IPIs", log_word(0, LOG_IPI_CNT)));
        for (int c = 1; c < 4; c++)
            check(log_word(c, LOG_IPI_CNT) == ROUNDS,
                  $sformatf("core %0d took no extra IPIs (%0d)", c, log_word(c, LOG_IPI_CNT)));
        for (int c = 0; c < 4; c++)
            check(u_dut.u_irq_ctrl.r_ipi_pending[c] == 0, $sformatf("core %0d IPI clear at end", c));

        // Every core is back in its main loop and still counting; nothing unexpected happened
        for (int c = 0; c < 4; c++) spin_before[c] = last_spin[c];
        repeat (500 * (waits + 1)) @(posedge clk);
        for (int c = 0; c < 4; c++) begin
            check(last_spin[c] > spin_before[c],
                  $sformatf("core %0d main loop still runs (%0d)", c, last_spin[c]));
            check(log_word(c, LOG_FAIL) == 0,
                  $sformatf("core %0d unexpected exception, Cause %h", c, log_word(c, LOG_FAIL)));
        end

        $display("INFO: WAITS=%0d: core 0 took %0d IPIs; %0d main-loop stores checked; ended at %0t",
                 waits, log_word(0, LOG_IPI_CNT), spin_steps, $time);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_irq_tb");
        else               $fatal(1, "FAIL: mips32_1x4_irq_tb");
        $finish;
    end

    initial begin
        #100ms;
        $fatal(1, "mips32_1x4_irq_tb timeout");
    end
endmodule

`default_nettype wire
