// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_io. The bench drives the device bus as ng_cpu_map
//  does (select, offset, byte enables, data, and a one-clock write pulse) and compares
//  every output, every clock, with a reference model written from the register table
//  in ng_io's header using byte addresses. Named checks:
//    io_reset       outputs and latch clear after reset; reset mid-run clears them again
//    io_read        every 32nd word offset of $300000-$39FFFF and both sides of each
//                   range edge, under 64 random input sets, plus the system latches
//    io_mirror      each register read through copies spread across its range
//    io_watchdog    REG_DIPSW kicks on writes with D7-D0 only, anywhere in its range
//    io_sound       REG_SOUND writes with D15-D8 only give o_snd_cmd_wr and the byte
//    io_outputs     REG_POUTPUT and REG_CRDBANK by A6-A4 and lane; the MVS registers,
//                   reads and other ranges leave them alone
//    io_latch       all 16 latch addresses, by byte and by word, from random states
//    io_select      a write without its select, or a select without a write, does
//                   nothing
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_io_tb;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        io_sel = 1'b0, sys_sel = 1'b0, wr = 1'b0;
    logic [19:1] adr = '0;
    logic [ 1:0] be = 2'b00;
    logic [15:0] wdat = '0;
    logic [15:0] io_dat, sys_dat;
    logic [ 7:0] p1_n = 8'hFF, p2_n = 8'hFF, status_a = 8'hFF, reply = 8'hFF;
    logic [ 1:0] start_n = 2'b11, select_n = 2'b11;
    logic [ 2:0] p1_out, p2_out, crdbank;
    logic        snd_cmd_wr, wdog_kick;
    logic [ 7:0] snd_cmd, sys_latch;

    always #20.69 clk = ~clk;

    ng_io dut (
        .i_clk       ( clk        ), .i_rst_n     ( rst_n      ),
        .i_io_sel    ( io_sel     ), .i_sys_sel   ( sys_sel    ), .i_wr ( wr ),
        .i_adr       ( adr        ), .i_be        ( be         ), .i_dat ( wdat ),
        .o_io_dat    ( io_dat     ), .o_sys_dat   ( sys_dat    ),
        .i_p1_n      ( p1_n       ), .i_p2_n      ( p2_n       ),
        .i_start_n   ( start_n    ), .i_select_n  ( select_n   ), .i_status_a ( status_a ),
        .o_p1_out    ( p1_out     ), .o_p2_out    ( p2_out     ), .o_crdbank ( crdbank ),
        .o_snd_cmd_wr( snd_cmd_wr ), .o_snd_cmd   ( snd_cmd    ), .i_snd_reply ( reply ),
        .o_wdog_kick ( wdog_kick  ), .o_sys_latch ( sys_latch  )
    );

    //-----------------------------------------------------------------------------------
    // Reference model
    //-----------------------------------------------------------------------------------
    int          failures = 0;
    logic [ 5:0] m_poutput = '0;
    logic [ 2:0] m_crdbank = '0;
    logic [ 7:0] m_latch = '0;
    int          n_kick = 0, n_cmd = 0, n_out = 0, n_latch = 0, n_rd = 0;

    // Word offsets on both sides of each range edge.
    localparam int EDGES [10] = '{'h00000, 'h0FFFF, 'h10000, 'h1FFFF, 'h20000, 'h2FFFF,
                                  'h30000, 'h3FFFF, 'h40000, 'h4FFFF};

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_io_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom (or $urandom_range); a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    // Byte address in $300000-$39FFFF of a word offset.
    function automatic int io_byte(input logic [19:1] a);
        return 'h300000 + int'(a) * 2;
    endfunction

    function automatic logic [15:0] want_io(input int a);
        logic [7:0] sb;
        sb = {1'b0, 1'b1, 2'b11, select_n[1], start_n[1], select_n[0], start_n[0]};
        if (a >= 'h300000 && a <= 'h31FFFF)      return {p1_n, 8'hFF};
        else if (a >= 'h320000 && a <= 'h33FFFF) return {reply, status_a};
        else if (a >= 'h340000 && a <= 'h35FFFF) return {p2_n, 8'hFF};
        else if (a >= 'h380000 && a <= 'h39FFFF) return {sb, 8'hFF};
        else                                     return 16'hFFFF;
    endfunction

    // Compare the outputs with the model (between clock edges).
    task automatic compare(input string name);
        check({p2_out, p1_out} == m_poutput, name,
              $sformatf("REG_POUTPUT %h, want %h", {p2_out, p1_out}, m_poutput));
        check(crdbank == m_crdbank, name, $sformatf("REG_CRDBANK %0d, want %0d", crdbank,
                                                    m_crdbank));
        check(sys_latch == m_latch, name, $sformatf("latch %b, want %b", sys_latch, m_latch));
        check(sys_dat == 16'hFFFF, name, $sformatf("system latch read %h", sys_dat));
    endtask

    // One write cycle: present the bus at a negedge, pulse wr for one clock, and check
    // the strobes in the pulse clock and the registers after it.
    task automatic write(input bit is_io, input bit is_sys, input logic [19:1] a,
                         input logic [1:0] lanes, input logic [15:0] d, input bit pulse,
                         input string name);
        int  ba;
        bit  want_kick, want_cmd;
        @(negedge clk);
        io_sel = is_io; sys_sel = is_sys; adr = a; be = lanes; wdat = d; wr = pulse;
        ba = is_io ? io_byte(a) : 'h3A0000 + int'(a[4:1]) * 2;
        want_kick = pulse && is_io && lanes[0] && ba <= 'h31FFFF;
        want_cmd  = pulse && is_io && lanes[1] && ba >= 'h320000 && ba <= 'h33FFFF;
        #1;
        check(wdog_kick == want_kick, name == "" ? "io_watchdog" : name,
              $sformatf("kick %0d at $%06h be=%b wr=%0d", wdog_kick, ba, lanes, pulse));
        check(snd_cmd_wr == want_cmd, name == "" ? "io_sound" : name,
              $sformatf("command strobe %0d at $%06h be=%b wr=%0d", snd_cmd_wr, ba, lanes,
                        pulse));
        if (want_cmd) check(snd_cmd == d[15:8], "io_sound",
                            $sformatf("command %h, want %h", snd_cmd, d[15:8]));
        n_kick += want_kick; n_cmd += want_cmd;
        // The model's register effects.
        if (pulse && is_io && lanes[0] && ba >= 'h380000) begin
            case ((ba >> 4) & 7)
                0: m_poutput = d[5:0];
                1: m_crdbank = d[2:0];
                default: ;
            endcase
            n_out++;
        end
        if (pulse && is_sys) begin
            m_latch[(ba >> 1) & 7] = ((ba - 'h3A0000) >= 'h10);
            n_latch++;
        end
        @(negedge clk);
        io_sel = 0; sys_sel = 0; wr = 0; be = 2'b00;
        #1;
        check(!wdog_kick && !snd_cmd_wr, "io_select", "a strobe outlived the write pulse");
        compare(name == "" ? "io_outputs" : name);
    endtask

    task automatic read_at(input logic [19:1] a, input string name);
        io_sel = 1; adr = a;
        #1;
        check(io_dat == want_io(io_byte(a)), name, $sformatf("$%06h read %h, want %h",
              io_byte(a), io_dat, want_io(io_byte(a))));
        check(!wdog_kick && !snd_cmd_wr, "io_select", "a read gave a strobe");
        n_rd++;
    endtask

    task automatic randomize_inputs;
        p1_n = 8'(urand()); p2_n = 8'(urand()); status_a = 8'(urand());
        reply = 8'(urand()); start_n = 2'(urand()); select_n = 2'(urand());
    endtask

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        logic [19:1] a;
        void'($urandom(32'h4E47_0002));
        repeat (4) @(negedge clk);
        compare("io_reset");
        rst_n = 1'b1;
        @(negedge clk);
        compare("io_reset");
        $display("[ng_io_tb] check io_reset: outputs and latch clear");

        // io_read: every 32nd word, the range edges, under random inputs.
        for (int set = 0; set < 64; set++) begin
            @(negedge clk);
            randomize_inputs();
            for (int w = set % 32; w < 'h50000; w += 32) read_at(19'(w), "io_read");
            foreach (EDGES[i]) read_at(19'(EDGES[i]), "io_read");
            sys_sel = 1; io_sel = 0; adr = $urandom_range(0, 15);
            #1 check(sys_dat == 16'hFFFF, "io_read", "system latch read not $FFFF");
            sys_sel = 0;
        end
        io_sel = 0;
        $display("[ng_io_tb] check io_read: %0d reads", n_rd);

        // io_mirror: each register's copies, with one input set held.
        @(negedge clk);
        randomize_inputs();
        for (int r = 0; r < 5; r++)
            for (int k = 0; k < 256; k++)
                read_at(r * 'h10000 + $urandom_range(0, 'hFFFF), "io_mirror");
        io_sel = 0;
        $display("[ng_io_tb] check io_mirror: 1280 copies read");

        // io_watchdog and io_sound: every lane set, across the ranges.
        for (int k = 0; k < 400; k++) begin
            a = $urandom_range(0, 'h4FFFF);
            write(1, 0, a, 2'(urand()), 16'(urand()), 1, "");
        end
        for (int k = 0; k < 200; k++) begin   // REG_DIPSW, then REG_SOUND
            a = $urandom_range(0, 'hFFFF);
            write(1, 0, a, 2'(urand()), 16'(urand()), 1, "");
            a = $urandom_range('h10000, 'h1FFFF);
            write(1, 0, a, 2'(urand()), 16'(urand()), 1, "");
        end
        check(n_kick > 50 && n_cmd > 50, "io_watchdog", "too few kicks or commands written");
        $display("[ng_io_tb] check io_watchdog: %0d kicks", n_kick);
        $display("[ng_io_tb] check io_sound: %0d commands", n_cmd);

        // io_outputs: each A6-A4 value, each lane set, across the $380000 range.
        for (int k = 0; k < 600; k++) begin
            a = $urandom_range('h40000, 'h4FFFF);
            if (k < 64) a[6:1] = 6'(k);
            write(1, 0, a, 2'(urand()), 16'(urand()), 1, "io_outputs");
        end
        $display("[ng_io_tb] check io_outputs: %0d writes reached the output decode", n_out);

        // io_latch: all 16 addresses by byte and by word, in random order.
        for (int k = 0; k < 512; k++) begin
            a = $urandom_range(0, 15);
            write(0, 1, a, (k % 3 == 0) ? 2'b11 : ((k % 3 == 1) ? 2'b01 : 2'b10),
                  16'(urand()), 1, "io_latch");
        end
        for (int b = 0; b < 8; b++) begin
            write(0, 1, 19'(b + 8), 2'b01, 16'h0000, 1, "io_latch");   // set bit b
            write(0, 1, 19'(b), 2'b01, 16'hFFFF, 1, "io_latch");       // clear bit b
        end
        $display("[ng_io_tb] check io_latch: %0d latch writes", n_latch);

        // io_select: no pulse, or no select.
        for (int k = 0; k < 200; k++) begin
            a = $urandom_range(0, 'h4FFFF);
            write(1, 0, a, 2'b11, 16'(urand()), 0, "io_select");
            write(0, 0, a, 2'b11, 16'(urand()), 1, "io_select");
            write(0, 1, 19'(a[4:1]), 2'b11, 16'(urand()), 0, "io_select");
        end
        $display("[ng_io_tb] check io_select done");

        // io_reset again, mid-run, after setting everything.
        write(1, 0, 19'h40000, 2'b01, 16'h003F, 1, "io_reset");
        write(1, 0, 19'h40008, 2'b01, 16'h0007, 1, "io_reset");
        for (int b = 0; b < 8; b++) write(0, 1, 19'(b + 8), 2'b01, 16'h0, 1, "io_reset");
        @(negedge clk) rst_n = 1'b0;
        m_poutput = '0; m_crdbank = '0; m_latch = '0;
        @(negedge clk) #1 compare("io_reset");
        rst_n = 1'b1;
        @(negedge clk) #1 compare("io_reset");

        if (failures != 0) $fatal(1, "[ng_io_tb] FAIL: %0d check(s) failed", failures);
        $display("[ng_io_tb] PASS: io_reset, io_read, io_mirror, io_watchdog, io_sound, io_outputs, io_latch, io_select");
        $finish;
    end : RUN

endmodule : ng_io_tb
`default_nettype wire
