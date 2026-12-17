//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_run_tb.sv
//  Module:      mips32_1x4_run_tb
//  Description:
//      Run control (mips32_1x4_irq_ctrl START_PC / CORE_RUN) with four real mips32_1 cores
//      and CORE_RUN_RESET = 4'b0001, so only core 0 leaves reset. The ROM program, assembled
//      by the bench:
//        - core 0 writes 0 to CORE_RUN (bit 0 must stay set: core 0 keeps running), stores a
//          byte into START_PC[1] (ignored: START_PC takes word stores only), writes
//          START_PC[1] and START_PC[2] (core 3's stays 0), then sets CORE_RUN to 0xF and
//          logs its read-back;
//        - a released core leaves reset at the boot ROM, reads its START_PC and jumps there;
//          a zero START_PC parks it in the ROM instead. The start routine logs 0x100 + core.
//      Checks: no instruction fetch from a held core, core 0 unaffected by clearing
//      CORE_RUN, cores 1 and 2 run their start routine once released, core 3 parks,
//      CORE_RUN reads back 0xF. +WAITS=n adds random HREADY stalls on both buses.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_run_tb;
    // Registers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, S0 = 16, S2 = 18;

    // Per-core log at physical (core * 0x40)
    localparam int LOG_START = 'h00, LOG_RUN = 'h04, LOG_ALIVE = 'h08, LOG_PARK = 'h0C;
    // Run-control offsets in the 0x1FFE_0000 window (kseg1 0xBFFE_0000)
    localparam int START_PC = 'h80, CORE_RUN = 'hC0;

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

    mips32_1x4 #(.CORE_RUN_RESET(4'b0001)) u_dut (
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
    // Bus models and monitors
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

    // Instruction requests from each core, total and while it is held in reset
    wire [3:0] core_run = u_dut.w_core_run;
    wire [3:0] core_req = {u_dut.w_cpu_i_HTRANS[3][1], u_dut.w_cpu_i_HTRANS[2][1],
                           u_dut.w_cpu_i_HTRANS[1][1], u_dut.w_cpu_i_HTRANS[0][1]};
    int held_req [4] = '{default: 0};
    int fetches  [4] = '{default: 0};
    int held_cycles [4] = '{default: 0};
    always @(posedge clk) begin
        if (rst_n) begin
            for (int c = 0; c < 4; c++) begin
                if (core_req[c]) fetches[c]++;
                if (!core_run[c]) begin
                    held_cycles[c]++;
                    if (core_req[c]) held_req[c]++;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Assembler
    //-----------------------------------------------------------------------------------
    localparam int L_NOT0 = 0, L_SPIN0 = 1, L_PARK = 2, L_START = 3, L_SPIN = 4, NUM_LABELS = 5;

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
    task automatic sb(input int t, input int off, input int b);  i_type('h28, b, t, off); endtask
    task automatic addu(input int d, input int s, input int t);  r_type(s, t, d, 0, 'h21); endtask
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic jr(input int s);                      r_type(s, 0, 0, 0, 'h08); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask

    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        fix_is_jump.push_back(1'b0);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask

    // Patch branch offsets; 'la' words hold label indices and become kseg1 addresses
    int la_at [$];
    int la_label [$];
    task automatic la_lo(input int t, input int l);      // ori t, t, %lo(label)
        la_at.push_back(pc);
        la_label.push_back(l);
        ori(t, t, 0);
    endtask

    task automatic resolve();
        foreach (fix_at[i])
            rom[fix_at[i]][15:0] = 16'(label_at[fix_label[i]] - (fix_at[i] + 1));
        foreach (la_at[i])
            rom[la_at[i]][15:0] = 16'(label_at[la_label[i]] * 4);
    endtask

    task automatic assemble();
        // Every core: s0 = core number, s2 = own log, t1 = run-control window (kseg1)
        mfc0(S0, 15, 1);
        nop(); nop(); nop(); nop();
        andi(S0, S0, 'h3FF);
        lui(S2, 'hA000);
        sll(T0, S0, 6);
        addu(S2, S2, T0);
        lui(T1, 'hBFFE);
        bne(S0, ZERO, L_NOT0);
        nop();

        // Core 0
        sw(ZERO, CORE_RUN, T1);         // must not stop core 0
        ori(T0, ZERO, 'h55);
        sb(T0, START_PC + 4, T1);       // byte store: START_PC[1] must stay 0 until the sw
        lui(T0, 'hBFC0);
        la_lo(T0, L_START);
        sw(T0, START_PC + 4, T1);       // START_PC[1]
        sw(T0, START_PC + 8, T1);       // START_PC[2]; START_PC[3] stays 0
        ori(T0, ZERO, 'h0F);
        sw(T0, CORE_RUN, T1);           // release cores 1-3
        lw(T2, CORE_RUN, T1);
        nop();
        sw(T2, LOG_RUN, S2);
        ori(T3, ZERO, 1);
        label(L_SPIN0);
        sw(T3, LOG_ALIVE, S2);
        addiu(T3, T3, 1);
        beq(ZERO, ZERO, L_SPIN0);
        nop();

        // Cores 1-3 after release: jump to START_PC, or park if it is 0
        label(L_NOT0);
        sll(T0, S0, 2);
        addu(T1, T1, T0);
        lw(T2, START_PC, T1);
        nop();
        beq(T2, ZERO, L_PARK);
        nop();
        jr(T2);
        nop();
        label(L_PARK);
        ori(T0, ZERO, 1);
        sw(T0, LOG_PARK, S2);
        label(L_SPIN);
        beq(ZERO, ZERO, L_SPIN);
        nop();

        // Start routine for released cores
        label(L_START);
        addiu(T3, S0, 'h100);
        sw(T3, LOG_START, S2);
        beq(ZERO, ZERO, L_SPIN);
        nop();
        resolve();
    endtask

    //-----------------------------------------------------------------------------------
    // Test
    //-----------------------------------------------------------------------------------
    initial begin
        void'($value$plusargs("WAITS=%d", waits));
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        assemble();

        repeat (300) @(posedge clk);    // the I-caches sweep their tags first
        rst_n = 1'b1;

        // The byte store reaches START_PC[1] before the word store does; it must not change it
        wait (u_dut.u_irq_ctrl.r_core_run != 4'b0001 || $time > 50ms);
        check(u_dut.u_irq_ctrl.r_core_run == 4'b1111, "CORE_RUN set to 0xF by core 0");
        repeat (3000 * (waits + 1)) @(posedge clk);

        check(log_word(0, LOG_RUN) == 32'h0F,
              $sformatf("CORE_RUN reads back 0xF (%h)", log_word(0, LOG_RUN)));
        check(log_word(0, LOG_ALIVE) > 32'd10,
              $sformatf("core 0 keeps running after writing 0 to CORE_RUN (%0d)", log_word(0, LOG_ALIVE)));
        for (int c = 1; c < 4; c++) begin
            check(held_req[c] == 0,
                  $sformatf("core %0d made no fetch while held (%0d of %0d held cycles)",
                            c, held_req[c], held_cycles[c]));
            check(held_cycles[c] > 50, $sformatf("core %0d was held after reset (%0d cycles)", c, held_cycles[c]));
            check(fetches[c] > 0, $sformatf("core %0d fetched once released (%0d)", c, fetches[c]));
        end
        for (int c = 1; c < 3; c++)
            check(log_word(c, LOG_START) == 32'(32'h100 + c) && log_word(c, LOG_PARK) == 0,
                  $sformatf("core %0d ran its start routine (%h, park %0d)", c,
                            log_word(c, LOG_START), log_word(c, LOG_PARK)));
        check(log_word(3, LOG_START) == 0 && log_word(3, LOG_PARK) == 1,
              $sformatf("core 3 parked with START_PC 0 (start %h, park %0d)",
                        log_word(3, LOG_START), log_word(3, LOG_PARK)));
        check(u_dut.u_irq_ctrl.r_start_pc[3] == '0, "START_PC[3] still 0");
        check({u_dut.u_irq_ctrl.r_start_pc[1], 2'b00} == 32'hBFC0_0000 + 32'(label_at[L_START] * 4),
              $sformatf("START_PC[1] holds the word store, not the byte (%h)",
                        {u_dut.u_irq_ctrl.r_start_pc[1], 2'b00}));

        $display("INFO: WAITS=%0d: held cycles %0d/%0d/%0d, fetches %0d/%0d/%0d/%0d, ended at %0t",
                 waits, held_cycles[1], held_cycles[2], held_cycles[3],
                 fetches[0], fetches[1], fetches[2], fetches[3], $time);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_run_tb");
        else               $fatal(1, "FAIL: mips32_1x4_run_tb");
        $finish;
    end

    // START_PC[1] must never take the byte store's value (0x55 in byte 0)
    always @(posedge clk)
        if (rst_n && u_dut.u_irq_ctrl.r_start_pc[1] != '0 &&
            {u_dut.u_irq_ctrl.r_start_pc[1], 2'b00} != 32'hBFC0_0000 + 32'(label_at[L_START] * 4)) begin
            fail_cnt++;
            $display("FAIL: START_PC[1] = %h after a byte store (t=%0t)",
                     {u_dut.u_irq_ctrl.r_start_pc[1], 2'b00}, $time);
        end

    initial begin
        #100ms;
        $fatal(1, "mips32_1x4_run_tb timeout");
    end
endmodule

`default_nettype wire
