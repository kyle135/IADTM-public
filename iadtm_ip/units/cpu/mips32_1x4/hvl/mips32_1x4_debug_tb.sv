//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_debug_tb.sv
//  Module:      mips32_1x4_debug_tb
//  Description:
//      JTAG debug (HW-017): mips32_1x4 with DEBUG_ENABLE = 1, CORE_RUN_RESET = 4'b0001 and
//      four real mips32_1 cores. The bench drives the dbg_* ports as the Altera virtual
//      JTAG hub does (Capture-DR, W Shift-DR cycles, Update-DR on a TCK unrelated to the
//      system clock) and does everything through scans, as the host tool does.
//
//      ROM program (every core): jump to a nonzero START_PC[CPUNum] (as the GX150 crt0
//      does); otherwise core 0 counts at 0x100 (uncached stores, steady data-bus
//      traffic) and cores 1-3 park.
//
//      RAM program, loaded by the debugger at 0x2000 and run from kseg0 (cached fetches
//      and cached data): poll FLAG (0x200) until nonzero; store it to ACK (0x300 + 4n);
//      store a marker word, the immediate of the ORI at MARK_INSN, to MARK (0x500 + 4n);
//      then count at CNT (0x400 + 4n).
//
//      Checks:
//        - status ID, version and core count; RUNNING follows CORE_RUN and HOLD
//        - reads and writes contend with core 0's stores; reads of RAM, the boot ROM and
//          the irq_ctrl window; word, halfword and byte writes on the right lanes
//        - HOLD stops core 0, which CORE_RUN cannot; a held core makes no fetches
//        - load a program, set START_PC[0] and [1] and CORE_RUN over the bus, release:
//          both cores run it, and FETCH[n] points into it
//        - D-cache coherence: the cores poll FLAG through their D-caches; the debugger's
//          store must reach them (+MUT checks: without the snoop they spin forever)
//        - I-cache coherence: rewrite MARK_INSN while core 0 is held, release it: it must
//          run the new instruction, not the line still in its I-cache
//        - a command that arrives while a transfer is stalled is DROPPED; SEQ counts
//          completed commands; a scan without the key does nothing
//      +WAITS=n adds random HREADY stalls on both buses. +TCK_HALF=ns sets TCK.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_debug_tb;
    localparam int NC = 4;
    localparam int W  = 80 + 32 * NC;

    // Registers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, S0 = 16, S1 = 17, S2 = 18;

    // Physical addresses
    localparam logic [31:0] CNT0     = 32'h100;         // core 0's ROM counter
    localparam logic [31:0] FLAG     = 32'h200;
    localparam logic [31:0] ACK      = 32'h300;
    localparam logic [31:0] CNT      = 32'h400;
    localparam logic [31:0] MARK     = 32'h500;
    localparam logic [31:0] PROG     = 32'h2000;
    localparam logic [31:0] LANES    = 32'h3000;
    localparam logic [31:0] ROM_BASE = 32'h1FC0_0000;
    localparam logic [31:0] WIN      = 32'h1FFE_0000;   // mips32_1x4_irq_ctrl
    localparam int          START_PC = 'h80, CORE_RUN = 'hC0;

    // Debug commands
    localparam logic [3:0] C_NOP = 4'd0, C_READ = 4'd1, C_WRITE = 4'd2, C_HOLD = 4'd3;
    localparam logic [3:0] KEY = 4'hD;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    int   waits = 0;
    real  tck_half = 83.0;          // 6 MHz, as the USB-Blaster runs
    logic i_ready = 1'b1;
    logic d_ready = 1'b1;
    logic d_stall = 1'b0;           // Hold the data bus not ready

    wire         i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    wire [31:0]  i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    wire [2:0]   i_HSIZE, d_HSIZE;
    wire [1:0]   i_HTRANS, d_HTRANS;
    wire [3:0]   i_HPROT, d_HPROT;

    logic [31:0] rom [0:2047];
    logic [31:0] ram [0:16383];     // 64 KB at physical 0
    logic [31:0] i_dp_adr = '0;
    logic        d_dp = 1'b0;
    logic        d_dp_wr = 1'b0;
    logic [31:0] d_dp_adr = '0;
    logic [2:0]  d_dp_size = '0;

    function automatic bit is_rom(input logic [31:0] a);
        is_rom = (a[31:20] == ROM_BASE[31:20]);
    endfunction

    wire [31:0] i_HRDATA = is_rom(i_dp_adr) ? rom[i_dp_adr[12:2]] : ram[i_dp_adr[15:2]];
    wire [31:0] d_HRDATA = (d_dp && !d_dp_wr) ? (is_rom(d_dp_adr) ? rom[d_dp_adr[12:2]] : ram[d_dp_adr[15:2]])
                                              : 32'hDEAD_BEEF;

    logic tck = 1'b0, tdi = 1'b0, cdr = 1'b0, sdr = 1'b0, udr = 1'b0;
    wire  tdo;

    mips32_1x4 #(.CORE_RUN_RESET(4'b0001), .DEBUG_ENABLE(1'b1)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA), .i_HREADY(i_ready),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(d_ready),
        .hw_irq(6'b0), .nmi('0), .soft_reset('0), .dint('0),
        .dbg_tck(tck), .dbg_tdi(tdi), .dbg_tdo(tdo), .dbg_cdr(cdr), .dbg_sdr(sdr), .dbg_udr(udr),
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

    //-----------------------------------------------------------------------------------
    // Bus models
    //-----------------------------------------------------------------------------------
    always @(negedge clk) begin
        i_ready = (waits == 0) || ($urandom_range(waits) == 0);
        d_ready = !d_stall && ((waits == 0) || ($urandom_range(waits) == 0));
    end

    always_ff @(posedge clk) begin
        if (i_ready && i_HSEL && i_HTRANS[1]) i_dp_adr <= i_HADDR;
    end

    always @(posedge clk) begin
        if (rst_n && d_ready) begin
            if (d_dp && d_dp_wr && !is_rom(d_dp_adr)) begin
                for (int b = 0; b < 4; b++) begin
                    bit en;
                    case (d_dp_size)
                        3'd0:    en = (b == int'(d_dp_adr[1:0]));
                        3'd1:    en = ((b >> 1) == int'(d_dp_adr[1]));
                        default: en = 1'b1;
                    endcase
                    if (en) ram[d_dp_adr[15:2]][8*b +: 8] = d_HWDATA[8*b +: 8];
                end
            end
            d_dp      <= d_HSEL && d_HTRANS[1];
            d_dp_wr   <= d_HWRITE;
            d_dp_adr  <= d_HADDR;
            d_dp_size <= d_HSIZE;
        end
    end

    // Instruction requests from each core while the debugger holds it
    wire [NC-1:0] dbg_hold = u_dut.w_dbg_hold;
    int held_req [NC] = '{default: 0};
    int held_cycles [NC] = '{default: 0};
    always @(posedge clk) begin
        if (rst_n)
            for (int c = 0; c < NC; c++)
                if (dbg_hold[c]) begin
                    held_cycles[c]++;
                    if (u_dut.w_cpu_i_HTRANS[c][1] || u_dut.w_iline_req[c]) held_req[c]++;
                end
    end

    //-----------------------------------------------------------------------------------
    // JTAG: the virtual JTAG hub's view of one DR scan
    //-----------------------------------------------------------------------------------
    task automatic tck_cycle();
        #(tck_half) tck = 1'b1;
        #(tck_half) tck = 1'b0;
    endtask

    // Capture-DR, W Shift-DR cycles (TDO sampled before each rising edge), Update-DR,
    // then a few idle cycles before the next scan
    task automatic scan(input logic [W-1:0] din, output logic [W-1:0] dout);
        cdr = 1'b1;
        tck_cycle();
        cdr = 1'b0;
        sdr = 1'b1;
        for (int i = 0; i < W; i++) begin
            tdi = din[i];
            dout[i] = tdo;
            tck_cycle();
        end
        sdr = 1'b0;
        udr = 1'b1;
        tck_cycle();
        udr = 1'b0;
        repeat (3) tck_cycle();
    endtask

    function automatic logic [W-1:0] cmd(input logic [3:0] c, input logic [1:0] size,
                                         input logic [31:0] addr, input logic [31:0] data);
        cmd = '0;
        cmd[79:0] = {data, addr, 6'd0, size, KEY, c};
    endfunction

    // Status fields
    logic [W-1:0] st;
    function automatic logic       st_busy(input logic [W-1:0] s);    return s[16];          endfunction
    function automatic logic       st_dropped(input logic [W-1:0] s); return s[17];          endfunction
    function automatic logic [3:0] st_seq(input logic [W-1:0] s);     return s[23:20];       endfunction
    function automatic logic [3:0] st_hold(input logic [W-1:0] s);    return s[27:24];       endfunction
    function automatic logic [3:0] st_run(input logic [W-1:0] s);     return s[35:32];       endfunction
    function automatic logic [31:0] st_rdata(input logic [W-1:0] s);  return s[79:48];       endfunction
    function automatic logic [31:0] st_fetch(input logic [W-1:0] s, input int n);
        return s[80 + 32 * n +: 32];
    endfunction

    logic [3:0] seq = '0;           // SEQ the next completed command will leave

    // Scan NOPs until the last command has completed; returns the status
    task automatic settle(output logic [W-1:0] s);
        int tries = 0;
        do begin
            scan(cmd(C_NOP, 0, 0, 0), s);
            tries++;
        end while ((st_busy(s) || st_seq(s) != seq) && tries < 200);
        if (tries >= 200) begin
            fail_cnt++;
            $display("FAIL: command did not complete (busy %b seq %0d want %0d)", st_busy(s), st_seq(s), seq);
        end
    endtask

    task automatic dbg_write(input logic [31:0] addr, input logic [31:0] data, input logic [1:0] size = 2);
        logic [W-1:0] s;
        scan(cmd(C_WRITE, size, addr, data), s);
        seq++;
    endtask

    task automatic dbg_read(input logic [31:0] addr, output logic [31:0] data, input logic [1:0] size = 2);
        logic [W-1:0] s;
        scan(cmd(C_READ, size, addr, 0), s);
        seq++;
        settle(s);
        data = st_rdata(s);
    endtask

    task automatic dbg_hold_set(input logic [NC-1:0] mask);
        logic [W-1:0] s;
        scan(cmd(C_HOLD, 0, 32'(mask), 0), s);
        seq++;
    endtask

    task automatic wait_clk(input int n);
        repeat (n * (waits + 1)) @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // Assembler: emits into rom[] (ROM program) or prog[] (RAM program)
    //-----------------------------------------------------------------------------------
    localparam int L_NOSTART = 0, L_PARK = 1, L_CNT = 2, L_POLL = 3, L_MARK = 4, L_SPIN = 5, NUM_LABELS = 6;

    logic [31:0] prog [0:63];
    bit   to_rom = 1'b1;
    int   pc = 0;
    int   label_at [NUM_LABELS];
    int   fix_at [$];
    int   fix_label [$];

    task automatic emit(input logic [31:0] w);
        if (to_rom) rom[pc] = w;
        else        prog[pc] = w;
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
    task automatic sll(input int d, input int t, input int sa);  r_type(0, t, d, sa, 'h00); endtask
    task automatic jr(input int s);                      r_type(s, 0, 0, 0, 'h08); endtask
    task automatic mfc0(input int t, input int rd, input int sel);
        emit({6'h10, 5'h00, 5'(t), 5'(rd), 8'h00, 3'(sel)});
    endtask

    task automatic branch(input int op, input int s, input int t, input int l);
        fix_at.push_back(pc);
        fix_label.push_back(l);
        i_type(op, s, t, 0);
    endtask
    task automatic beq(input int s, input int t, input int l);  branch('h04, s, t, l); endtask
    task automatic bne(input int s, input int t, input int l);  branch('h05, s, t, l); endtask

    task automatic resolve();
        foreach (fix_at[i])
            if (to_rom) rom[fix_at[i]][15:0]  = 16'(label_at[fix_label[i]] - (fix_at[i] + 1));
            else        prog[fix_at[i]][15:0] = 16'(label_at[fix_label[i]] - (fix_at[i] + 1));
        fix_at.delete();
        fix_label.delete();
    endtask

    task automatic cpunum(input int r);
        mfc0(r, 15, 1);
        nop(); nop(); nop(); nop();
        andi(r, r, 'h3FF);
    endtask

    int prog_len;
    int mark_insn;                  // Word index of the marker ORI in prog[]

    task automatic assemble();
        // ROM: every core; a nonzero START_PC[CPUNum] wins
        to_rom = 1'b1;
        pc = 0;
        cpunum(S0);
        lui(T1, 'hBFFE);
        sll(T0, S0, 2);
        addu(T1, T1, T0);
        lw(T2, START_PC, T1);
        nop();
        beq(T2, ZERO, L_NOSTART);
        nop();
        jr(T2);
        nop();
        label(L_NOSTART);
        bne(S0, ZERO, L_PARK);
        nop();
        lui(S2, 'hA000);                // core 0: count at CNT0 (uncached)
        ori(T3, ZERO, 0);
        label(L_CNT);
        addiu(T3, T3, 1);
        sw(T3, CNT0, S2);
        beq(ZERO, ZERO, L_CNT);
        nop();
        label(L_PARK);
        beq(ZERO, ZERO, L_PARK);
        nop();
        resolve();

        // RAM program at PROG, run from kseg0
        to_rom = 1'b0;
        pc = 0;
        cpunum(S0);
        sll(T0, S0, 2);
        lui(S1, 'h8000);                // kseg0: cached
        lui(S2, 'hA000);                // kseg1: uncached
        addu(S2, S2, T0);
        label(L_POLL);
        lw(T1, FLAG, S1);
        nop();
        beq(T1, ZERO, L_POLL);
        nop();
        sw(T1, ACK, S2);
        mark_insn = pc;
        ori(T3, ZERO, 'h1111);
        sw(T3, MARK, S2);
        ori(T3, ZERO, 0);
        label(L_SPIN);
        addiu(T3, T3, 1);
        sw(T3, CNT, S2);
        beq(ZERO, ZERO, L_SPIN);
        nop();
        resolve();
        prog_len = pc;
    endtask

    //-----------------------------------------------------------------------------------
    // Test
    //-----------------------------------------------------------------------------------
    logic [31:0] v, v2;
    logic [W-1:0] s;

    initial begin
        void'($value$plusargs("WAITS=%d", waits));
        void'($value$plusargs("TCK_HALF=%f", tck_half));
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        foreach (prog[i]) prog[i] = 32'h0;
        assemble();

        repeat (300) @(posedge clk);    // the I-caches sweep their tags first
        rst_n = 1'b1;

        // 0. The command encoding the host tool uses (host/mips32_1x4_dbg.py selftest)
        check(cmd(C_WRITE, 2, 32'h2000, 32'hDEAD_BEEF) == W'(80'hDEADBEEF_00002000_02D2) &&
              cmd(C_READ, 0, 32'h1FC0_0003, 0)         == W'(80'h00000000_1FC00003_00D1) &&
              cmd(C_HOLD, 0, 32'h5, 0)                 == W'(80'h00000000_00000005_00D3),
              "command encoding matches the host tool's");

        // 1. Identity and run state after reset
        scan(cmd(C_NOP, 0, 0, 0), s);
        check(s[7:0] == 8'h4D && s[11:8] == 4'd1 && s[15:12] == 4'(NC),
              $sformatf("ID 4D, version 1, %0d cores (%h)", NC, s[15:0]));
        check(!st_busy(s) && !st_dropped(s) && st_seq(s) == 0 && st_hold(s) == 0,
              $sformatf("idle after reset (busy %b dropped %b seq %0d hold %b)",
                        st_busy(s), st_dropped(s), st_seq(s), st_hold(s)));
        check(st_run(s) == 4'b0001, $sformatf("RUNNING = 0001 with CORE_RUN_RESET (%b)", st_run(s)));

        // 2. Reads under contention with core 0's stores; ROM and window reads
        wait_clk(2000);
        dbg_read(CNT0, v);
        wait_clk(2000);
        dbg_read(CNT0, v2);
        check(v != 0 && v2 > v, $sformatf("core 0 counter read twice while it runs (%0d, %0d)", v, v2));
        dbg_read(ROM_BASE + 32'h8, v);
        check(v == rom[2], $sformatf("boot ROM word 2 = %h (%h)", rom[2], v));
        dbg_read(WIN + CORE_RUN, v);
        check(v == 32'h1, $sformatf("CORE_RUN reads 1 through the debugger (%h)", v));

        // 3. Hold core 0, which CORE_RUN cannot stop
        dbg_hold_set(4'b0001);
        settle(s);
        check(st_hold(s) == 4'b0001 && st_run(s) == 4'b0000,
              $sformatf("HOLD 0001: hold %b running %b", st_hold(s), st_run(s)));
        dbg_read(CNT0, v);
        wait_clk(2000);
        dbg_read(CNT0, v2);
        check(v == v2, $sformatf("core 0 stopped while held (%0d, %0d)", v, v2));

        // 4. Write lanes: bytes, a halfword, then a word over them
        dbg_write(LANES + 0, 32'h11, 0);
        dbg_write(LANES + 1, 32'h22, 0);
        dbg_write(LANES + 2, 32'h33, 0);
        dbg_write(LANES + 3, 32'h44, 0);
        dbg_write(LANES + 6, 32'hBEEF, 1);
        dbg_write(LANES + 9, 32'hFFFF_FF5A, 0);   // only the low byte lands
        dbg_read(LANES + 0, v);
        check(v == 32'h4433_2211, $sformatf("four byte writes give 44332211 (%h)", v));
        dbg_read(LANES + 4, v);
        check(v == 32'hBEEF_0000, $sformatf("halfword write at +6 gives BEEF0000 (%h)", v));
        dbg_read(LANES + 8, v);
        check(v == 32'h0000_5A00, $sformatf("byte write at +9 gives 00005A00 (%h)", v));
        dbg_read(LANES + 2, v, 0);
        check(v == 32'h4433_2211, $sformatf("byte read returns the whole bus word (%h)", v));
        dbg_write(LANES + 7, 32'hCAFE_F00D, 2);   // word write aligns down to +4
        dbg_read(LANES + 4, v);
        check(v == 32'hCAFE_F00D, $sformatf("word write at +7 aligns to +4 (%h)", v));

        // 5. A scan without the key does nothing
        scan({{(W-80){1'b0}}, 32'h1234_5678, LANES, 6'd0, 2'd2, 4'h0, C_WRITE}, s);
        settle(s);
        check(ram[LANES[15:2]] == 32'h4433_2211, "a write without the key is ignored");

        // 6. Load the RAM program, read it back, set START_PC[0] and [1], release core 1
        for (int i = 0; i < prog_len; i++)
            dbg_write(PROG + 32'(4 * i), prog[i]);
        for (int i = 0; i < prog_len; i++) begin
            dbg_read(PROG + 32'(4 * i), v);
            if (v != prog[i]) check(1'b0, $sformatf("program word %0d reads back %h (%h)", i, prog[i], v));
        end
        check(ram[PROG[15:2] + prog_len - 1] == prog[prog_len - 1], "program loaded");
        dbg_write(WIN + START_PC + 0, 32'h8000_0000 | PROG);
        dbg_write(WIN + START_PC + 4, 32'h8000_0000 | PROG);
        dbg_write(WIN + CORE_RUN, 32'h3);
        dbg_read(WIN + CORE_RUN, v);
        check(v == 32'h3, $sformatf("CORE_RUN = 3 written through the debugger (%h)", v));
        dbg_read(WIN + START_PC + 4, v);
        check(v == (32'h8000_0000 | PROG), $sformatf("START_PC[1] = %h (%h)", 32'h8000_0000 | PROG, v));

        // 7. Release core 0: both cores run the program and poll FLAG in their D-caches
        dbg_hold_set(4'b0000);
        settle(s);
        check(st_hold(s) == 0 && st_run(s) == 4'b0011,
              $sformatf("released: hold %b running %b", st_hold(s), st_run(s)));
        wait_clk(5000);
        scan(cmd(C_NOP, 0, 0, 0), s);   // samples FETCH[] ...
        scan(cmd(C_NOP, 0, 0, 0), s);   // ... which this scan returns
        for (int c = 0; c < 2; c++)
            check(st_fetch(s, c) >= PROG && st_fetch(s, c) < PROG + 32'(4 * prog_len),
                  $sformatf("FETCH[%0d] = %h inside the program", c, st_fetch(s, c)));
        for (int c = 2; c < NC; c++)
            check(st_fetch(s, c) == 0, $sformatf("FETCH[%0d] = 0: never fetched (%h)", c, st_fetch(s, c)));
        dbg_read(ACK, v);
        dbg_read(ACK + 4, v2);
        check(v == 0 && v2 == 0, $sformatf("no ACK before FLAG is set (%h, %h)", v, v2));

        // 8. D-cache coherence: the debugger's FLAG store must reach both cores
        dbg_write(FLAG, 32'h5A5A_0001);
        for (int c = 0; c < 2; c++) begin
            int tries = 0;
            do begin
                dbg_read(ACK + 32'(4 * c), v);
                tries++;
            end while (v != 32'h5A5A_0001 && tries < 20);
            check(v == 32'h5A5A_0001, $sformatf("core %0d saw FLAG through its D-cache (ACK %h)", c, v));
        end
        dbg_read(MARK, v);
        check(v == 32'h1111, $sformatf("core 0 ran the original marker (%h)", v));
        dbg_read(CNT + 4, v);
        wait_clk(2000);
        dbg_read(CNT + 4, v2);
        check(v2 > v, $sformatf("core 1 counts (%0d, %0d)", v, v2));

        // 9. I-cache coherence: rewrite the marker ORI while core 0 is held
        dbg_hold_set(4'b0001);
        dbg_write(PROG + 32'(4 * mark_insn), {prog[mark_insn][31:16], 16'h2222});
        dbg_write(MARK, 32'h0);
        dbg_hold_set(4'b0000);
        begin
            int tries = 0;
            do begin
                dbg_read(MARK, v);
                tries++;
            end while (v == 0 && tries < 20);
        end
        check(v == 32'h2222, $sformatf("core 0 ran the rewritten marker after release (%h)", v));
        check(held_req[0] == 0 && held_cycles[0] > 100,
              $sformatf("core 0 made no fetch while held (%0d in %0d cycles)", held_req[0], held_cycles[0]));

        // 10. A command that arrives while a transfer is stalled is dropped
        settle(s);
        d_stall = 1'b1;
        scan(cmd(C_WRITE, 2, LANES + 12, 32'h0BAD_0001), s);
        scan(cmd(C_WRITE, 2, LANES + 12, 32'h0BAD_0002), s);   // dropped
        scan(cmd(C_NOP, 0, 0, 0), s);
        check(st_busy(s) && st_dropped(s), $sformatf("stalled: busy %b dropped %b", st_busy(s), st_dropped(s)));
        d_stall = 1'b0;
        seq++;                          // only the first write completes
        settle(s);
        check(!st_busy(s) && st_dropped(s), "DROPPED stays set until the next command runs");
        check(ram[(LANES[15:2]) + 3] == 32'h0BAD_0001,
              $sformatf("the first write landed, the dropped one did not (%h)", ram[(LANES[15:2]) + 3]));
        dbg_read(LANES + 12, v);
        settle(s);
        check(!st_dropped(s), "DROPPED cleared by the next command");

        $display("INFO: WAITS=%0d TCK half period %0.1f ns: %0d checks, ended at %0t",
                 waits, tck_half, pass_cnt + fail_cnt, $time);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_debug_tb");
        else               $fatal(1, "FAIL: mips32_1x4_debug_tb");
        $finish;
    end

    initial begin
        #400ms;
        $fatal(1, "mips32_1x4_debug_tb timeout");
    end
endmodule

`default_nettype wire
