// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Sound replay bench for Gate 9 (make mame_check): plays the YM2610 writes that MAME's
//  Z80 made, at MAME's times, into ng_ym2610 and ng_snd_mix alone, so that the sound can
//  be compared with MAME's whatever the point of a frame the two systems start at.
//    +YM=<file>     the writes, as sw/ng_mame_dump.lua logs them: seconds from reset, port
//                   0-3, data in hex, a line each
//    +VROM=<hex>    V ROM bytes, as ng_cart_tb takes them
//    +OUT=<file>    the mix, o_l and o_r in decimal, a line per sample
//    +FRAMES=<n>    run for n frames of 264 lines (default 8)
//    +PHASE=<n>     master clocks added to each write's time (default PHASE below)
//  Named checks:
//    replay_writes  every write in the run's time was made; none waited for the one before
//    replay_rom     no ADPCM sample late
//  Failures end with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_snd_replay_tb;

    localparam int  VROM_BYTES = 1 << 19;       // ng_cart_tb's
    localparam int  FRAME_CLKS = 264 * 1536;
    localparam real CLK_HZ     = 24.0e6;
    // Lines MAME's 18 us samples and 54 us ADPCM-A periods up with ng_ym2610's, which
    // count from its reset. Both run freely from reset, so one value serves every program.
    localparam int  PHASE      = 432;

    logic        clk = 1'b0, rst_n = 1'b0;
    logic        ce = 1'b0, wr = 1'b0;
    logic [ 1:0] port = '0;
    logic [ 7:0] dat = '0;
    wire         ssg_tick, fm_tick, va_req, vb_req, a_late, b_late, tick;
    wire  [15:0] ssg;
    wire  signed [18:0] a_l, a_r;
    wire  signed [15:0] b_l, b_r, l, r;
    wire  signed [17:0] fm_l, fm_r;
    wire  [23:0] va_adr, vb_adr;
    logic        va_ack = 1'b0, vb_ack = 1'b0;
    logic [ 7:0] va_dat = '0, vb_dat = '0;
    logic [ 7:0] vrom [0:VROM_BYTES-1];

    always #20.833 clk = ~clk;

    /* verilator lint_off PINCONNECTEMPTY */
    ng_ym2610 u_ym (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( ce ),
        .i_wr ( wr ), .i_a ( port ), .i_dat ( dat ), .o_dat ( ), .o_irq_n ( ),
        .o_flags ( ), .o_tick_a ( ), .o_mode ( ),
        .o_ssg_tick ( ssg_tick ), .o_ssg ( ssg ),
        .o_adpcma_tick ( ), .o_adpcma_l ( a_l ), .o_adpcma_r ( a_r ),
        .o_vrom_req ( va_req ), .o_vrom_adr ( va_adr ), .i_vrom_ack ( va_ack ), .i_vrom_dat ( va_dat ),
        .o_adpcma_late ( a_late ),
        .o_vromb_req ( vb_req ), .o_vromb_adr ( vb_adr ), .i_vromb_ack ( vb_ack ), .i_vromb_dat ( vb_dat ),
        .o_adpcmb_late ( b_late ),
        .o_adpcmb_tick ( ), .o_adpcmb_l ( b_l ), .o_adpcmb_r ( b_r ),
        .o_fm_tick ( fm_tick ), .o_fm_l ( fm_l ), .o_fm_r ( fm_r ));
    /* verilator lint_on PINCONNECTEMPTY */

    ng_snd_mix u_mix (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_ssg_tick ( ssg_tick ), .i_ssg ( ssg ),
        .i_adpcma_l ( a_l ), .i_adpcma_r ( a_r ), .i_adpcmb_l ( b_l ), .i_adpcmb_r ( b_r ),
        .i_fm_tick ( fm_tick ), .i_fm_l ( fm_l ), .i_fm_r ( fm_r ),
        .o_tick ( tick ), .o_l ( l ), .o_r ( r ));

    int          fd_ym, fd_out, frames = 8, phase = PHASE;
    int          ce_cnt = 0, n_wr = 0, n_held = 0, n_late = 0, n_out = 0;
    longint      cyc = 0, due = 0, last_cyc;
    bit          have = 1'b0;
    int          nxt_port;
    logic [ 7:0] nxt_dat;

    function automatic void next_write();
        real t;
        have = ($fscanf(fd_ym, "%f %d %h", t, nxt_port, nxt_dat) == 3);
        if (have) due = longint'(t * CLK_HZ) + longint'(phase);
    endfunction

    initial begin : SETUP
        string ym, rom, out;
        if (!$value$plusargs("YM=%s", ym) || !$value$plusargs("VROM=%s", rom) || !$value$plusargs("OUT=%s", out))
            $fatal(1, "[ng_snd_replay_tb] FAIL: usage: +YM=<file> +VROM=<hex> +OUT=<file> [+FRAMES=n] [+PHASE=n]");
        void'($value$plusargs("FRAMES=%d", frames));
        void'($value$plusargs("PHASE=%d", phase));
        for (int i = 0; i < VROM_BYTES; i++) vrom[i] = 8'h00;
        $readmemh(rom, vrom);
        fd_ym  = $fopen(ym, "r");
        fd_out = $fopen(out, "w");
        if (fd_ym == 0 || fd_out == 0) $fatal(1, "[ng_snd_replay_tb] FAIL: cannot open %s or %s", ym, out);
        last_cyc = longint'(frames) * FRAME_CLKS;
        next_write();
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
    end : SETUP

    // Drive on the falling edge; the design samples on the rising one
    always @(negedge clk) if (rst_n) begin : DRIVE
        ce     = (ce_cnt == 0);
        ce_cnt = (ce_cnt == 2) ? 0 : ce_cnt + 1;
        wr     = 1'b0;
        if (have && cyc >= due) begin
            if (cyc > due) n_held++;
            wr   = 1'b1;
            port = 2'(nxt_port);
            dat  = nxt_dat;
            n_wr++;
            next_write();
        end
        cyc++;
    end : DRIVE

    // The V ROM answers a clock after each request
    always @(posedge clk) begin : ROM
        va_ack <= va_req;
        va_dat <= vrom[va_adr[18:0]];
        vb_ack <= vb_req;
        vb_dat <= vrom[vb_adr[18:0]];
    end : ROM

    always @(posedge clk) if (rst_n) begin : RECORD
        if (a_late || b_late) n_late++;
        if (tick) begin
            $fwrite(fd_out, "%0d %0d\n", l, r);
            n_out++;
        end
        if (cyc >= last_cyc) begin
            $fclose(fd_out);
            $display("[ng_snd_replay_tb] %0d writes replayed, %0d held, %0d samples, %0d late",
                     n_wr, n_held, n_out, n_late);
            if (n_held != 0 || (have && due < last_cyc)) $fatal(1, "[ng_snd_replay_tb] FAIL replay_writes");
            if (n_late != 0) $fatal(1, "[ng_snd_replay_tb] FAIL replay_rom");
            $display("[ng_snd_replay_tb] PASS: replay_writes, replay_rom");
            $finish;
        end
    end : RECORD

endmodule : ng_snd_replay_tb
`default_nettype wire
