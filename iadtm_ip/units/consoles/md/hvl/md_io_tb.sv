// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_io. The bench writes and reads the registers as
//  md_cpu_map would (one-clock write pulses, combinational reads) and checks them
//  against its own model of the ports and pads. Named checks:
//    io_reset      every register's reset value; the version on both byte lanes
//    io_regs       each writable register by odd byte, even byte and word; the
//                  version and RxData ignore writes; S-Ctrl bits 2-0 read 0
//    io_port_dir   data-port reads mix the data register (outputs, bit 7) with the
//                  pins (inputs) for 64 control/data pairs on every port
//    io_pad3       a 3-button pad on port 1: every button alone and 32 random sets,
//                  with TH high and low
//    io_pad6       a 6-button pad on port 2: the eight reads of a TH sequence for every
//                  button alone and random sets; the fifth fall starts the sequence
//                  again; the timeout returns it to phase 0, and toggling faster than
//                  the timeout does not; a 3-button pad never shows the 6-button
//                  reads; a pad sees nothing while TH is an input
//    io_none       ports with no controller (port 3, and type 0) read their pins high
//    io_th_int     a TH fall on an input with the TH interrupt enabled pulses
//                  o_ext_int once, on every port; no pulse when disabled, on a rise,
//                  or when TH is an output
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_io_tb;

    localparam int TIMEOUT = 300;               // Short 6-button timeout for the bench

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        wr = 1'b0;
    logic [ 3:0] adr = 4'h0;
    logic [ 1:0] be = 2'b00;
    logic [15:0] wdat = 16'h0000;
    logic [15:0] rdat;
    logic [ 1:0] pad1_type = 2'd1, pad2_type = 2'd2;
    logic [11:0] pad1 = 12'h000, pad2 = 12'h000;
    logic [ 2:0] th = 3'b111;
    logic        ext_int;

    int failures = 0;
    int n_ext = 0;

    always #9.312 clk = ~clk;
    always @(posedge clk) if (rst_n) n_ext += ext_int;

    md_io #(.VERSION(8'hA0), .TIMEOUT_MCLK(TIMEOUT)) dut (
        .i_clk       ( clk       ), .i_rst_n     ( rst_n     ),
        .i_wr        ( wr        ), .i_adr       ( adr       ), .i_be ( be ),
        .i_dat       ( wdat      ), .o_dat       ( rdat      ),
        .i_pad1_type ( pad1_type ), .i_pad1      ( pad1      ),
        .i_pad2_type ( pad2_type ), .i_pad2      ( pad2      ),
        .i_th        ( th        ), .o_ext_int   ( ext_int   )
    );

    // Questa 2021.1 with +acc gives X/Z bits for a size cast applied straight to
    // $urandom (N'($urandom) here). Cast this wrapper instead.
    function automatic int unsigned urand();
        return $urandom();
    endfunction

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_io_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Write: one clock, from the next falling edge to the one after (reads may have
    // left the bench anywhere in the clock).
    task automatic wreg(input logic [3:0] a, input logic [7:0] d, input logic [1:0] lanes = 2'b01);
        @(negedge clk);
        adr = a; be = lanes;
        wdat = (lanes == 2'b10) ? {d, 8'h5A} : (lanes == 2'b01) ? {8'hA5, d} : {8'h3C, d};
        wr = 1'b1;
        @(negedge clk);
        wr = 1'b0; be = 2'b00;
    endtask

    task automatic rreg(input logic [3:0] a, output logic [7:0] d, input string name);
        adr = a; #1;
        check(rdat[15:8] == rdat[7:0], name, $sformatf("reg %h lanes differ: %h", a, rdat));
        d = rdat[7:0];
    endtask

    task automatic expect_reg(input logic [3:0] a, input logic [7:0] want, input string name,
                              input string what);
        logic [7:0] got;
        rreg(a, got, name);
        check(got == want, name, $sformatf("%s: reg %h read %h, want %h", what, a, got, want));
    endtask

    //-----------------------------------------------------------------------------------
    // Reference: the pad pins (6 bits, active-low) from the published tables.
    // Buttons: {MODE, X, Y, Z, START, A, C, B, RIGHT, LEFT, DOWN, UP}.
    //-----------------------------------------------------------------------------------
    function automatic logic [5:0] ref_pins(input int kind, input logic [11:0] b,
                                            input bit th_level, input int phase);
        logic up, dn, lf, rt, bb, bc, ba, st, bz, by, bx, md;
        {md, bx, by, bz, st, ba, bc, bb, rt, lf, dn, up} = b;
        if (kind != 1 && kind != 2) return 6'h3F;
        if (kind == 2 && th_level && phase == 3)
            return {!bc, !bb, !md, !bx, !by, !bz};
        if (th_level)
            return {!bc, !bb, !rt, !lf, !dn, !up};
        if (kind == 2 && phase == 3) return {!st, !ba, 1'b0, 1'b0, 1'b0, 1'b0};
        if (kind == 2 && phase == 4) return {!st, !ba, 1'b1, 1'b1, 1'b1, 1'b1};
        return {!st, !ba, 1'b0, 1'b0, !dn, !up};
    endfunction

    // Port 2 as TH output, so writes to its data register drive TH. The pad's phase
    // follows TH one clock later; the 68000's next read is several bus states away.
    task automatic th2(input bit level);
        wreg(4'h2, {1'b0, level, 6'h00});
        @(negedge clk);
    endtask

    initial begin
        logic [7:0] got, c, d, want;
        logic [11:0] b;
        int phase;
        logic [3:0] tx_regs [3]  = '{4'h7, 4'hA, 4'hD};
        logic [3:0] sctl_regs [3] = '{4'h9, 4'hC, 4'hF};
        logic [3:0] rx0_regs [6] = '{4'h8, 4'h9, 4'hB, 4'hC, 4'hE, 4'hF};
        logic [3:0] rw_regs [6]  = '{4'h4, 4'h5, 4'h6, 4'h7, 4'hA, 4'hD};

        //--- io_reset ------------------------------------------------------------------
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        adr = 4'h0; #1;
        check(rdat == 16'hA0A0, "io_reset", $sformatf("version read %h", rdat));
        for (int r = 4; r <= 6; r++) expect_reg(4'(r), 8'h00, "io_reset", "control");
        foreach (tx_regs[i]) expect_reg(tx_regs[i], 8'hFF, "io_reset", "TxData");
        foreach (rx0_regs[i]) expect_reg(rx0_regs[i], 8'h00, "io_reset", "serial");
        // Data registers reset to 0, all pins inputs: bit 7 = 0, pins idle.
        expect_reg(4'h1, {1'b0, 1'b1, ref_pins(1, 12'h0, 1, 0)}, "io_reset", "port 1");
        expect_reg(4'h3, 8'h7F, "io_reset", "port 3");
        $display("[md_io_tb] check io_reset done");

        //--- io_regs -------------------------------------------------------------------
        foreach (rw_regs[i]) begin
            automatic logic [3:0] a = rw_regs[i];
            wreg(a, 8'h96, 2'b01); expect_reg(a, 8'h96, "io_regs", "odd byte");
            wreg(a, 8'h69, 2'b10); expect_reg(a, 8'h69, "io_regs", "even byte");
            wreg(a, 8'hC3, 2'b11); expect_reg(a, 8'hC3, "io_regs", "word");
            wreg(a, 8'h00, 2'b11);
        end
        foreach (sctl_regs[i]) begin
            automatic logic [3:0] a = sctl_regs[i];
            wreg(a, 8'hFF); expect_reg(a, 8'hF8, "io_regs", "S-Ctrl");
            wreg(a, 8'h00);
        end
        wreg(4'h0, 8'h00); expect_reg(4'h0, 8'hA0, "io_regs", "version after a write");
        wreg(4'h8, 8'h55); expect_reg(4'h8, 8'h00, "io_regs", "RxData after a write");
        // Writes with no byte enable change nothing.
        wreg(4'h4, 8'h12, 2'b00); expect_reg(4'h4, 8'h00, "io_regs", "write without a lane");
        $display("[md_io_tb] check io_regs done");

        //--- io_port_dir ----------------------------------------------------------------
        pad1 = 12'h0; pad2 = 12'h0;
        for (int p = 0; p < 3; p++) begin
            for (int k = 0; k < 64; k++) begin
                logic [5:0] pins;
                c = 8'(urand()) & 8'h3F;       // TH stays an input: phase untouched
                d = 8'(urand());
                if (k == 0) c = 8'h00;
                if (k == 1) c = 8'h3F;
                wreg(4'(4 + p), c);
                wreg(4'(1 + p), d);
                pins = (p == 2) ? 6'h3F : ref_pins(p == 0 ? 1 : 2, 12'h0, 1, 0);
                want = {d[7], 1'b1, (c[5:0] & d[5:0]) | (~c[5:0] & pins)};
                expect_reg(4'(1 + p), want, "io_port_dir", $sformatf("port %0d c=%h d=%h", p + 1, c, d));
            end
            wreg(4'(4 + p), 8'h00);
            wreg(4'(1 + p), 8'h00);
        end
        $display("[md_io_tb] check io_port_dir done");

        //--- io_pad3 --------------------------------------------------------------------
        wreg(4'h4, 8'h40);                      // Port 1 TH an output
        for (int k = 0; k < 44; k++) begin
            b = (k < 12) ? 12'(1 << k) : 12'(urand());
            pad1 = b;
            for (int lvl = 1; lvl >= 0; lvl--) begin
                wreg(4'h1, {1'b0, lvl[0], 6'h00});
                expect_reg(4'h1, {1'b0, lvl[0], ref_pins(1, b, lvl, 0)}, "io_pad3",
                           $sformatf("buttons %h TH %0d", b, lvl));
            end
        end
        // Many TH falls: a 3-button pad never shows the 6-button reads.
        b = 12'hFFF; pad1 = b;
        for (int k = 0; k < 6; k++) begin
            wreg(4'h1, 8'h40);
            expect_reg(4'h1, {2'b01, ref_pins(1, b, 1, 0)}, "io_pad6", "3-button pad, TH high");
            wreg(4'h1, 8'h00);
            expect_reg(4'h1, {2'b00, ref_pins(1, b, 0, 0)}, "io_pad6", "3-button pad, TH low");
        end
        wreg(4'h4, 8'h00); pad1 = 12'h0;
        $display("[md_io_tb] check io_pad3 done");

        //--- io_pad6 --------------------------------------------------------------------
        th2(1'b1);                              // Data first, so TH stays high...
        wreg(4'h5, 8'h40);                      // ...when it becomes an output
        repeat (TIMEOUT + 10) @(negedge clk);   // Phase 0
        for (int k = 0; k < 28; k++) begin
            b = (k < 12) ? 12'(1 << k) : 12'(urand());
            pad2 = b;
            phase = 0;
            expect_reg(4'h2, {2'b01, ref_pins(2, b, 1, 0)}, "io_pad6",
                       $sformatf("buttons %h phase 0 TH high", b));
            // Ten falls: phases 1-4, then 1-4 again, then 1-2.
            for (int f = 1; f <= 10; f++) begin
                phase = (f - 1) % 4 + 1;
                th2(1'b0);
                expect_reg(4'h2, {2'b00, ref_pins(2, b, 0, phase)}, "io_pad6",
                           $sformatf("buttons %h fall %0d (phase %0d) TH low", b, f, phase));
                th2(1'b1);
                expect_reg(4'h2, {2'b01, ref_pins(2, b, 1, phase)}, "io_pad6",
                           $sformatf("buttons %h fall %0d (phase %0d) TH high", b, f, phase));
            end
            // Timeout: TIMEOUT quiet clocks return phase 2 to 0, and falls TIMEOUT-20
            // apart keep counting.
            repeat (TIMEOUT + 4) @(negedge clk);
            th2(1'b0);
            expect_reg(4'h2, {2'b00, ref_pins(2, b, 0, 1)}, "io_pad6",
                       $sformatf("buttons %h after the timeout: phase 1", b));
            th2(1'b1);
            repeat (TIMEOUT - 20) @(negedge clk);
            th2(1'b0); th2(1'b1);
            repeat (TIMEOUT - 20) @(negedge clk);
            th2(1'b0);
            expect_reg(4'h2, {2'b00, ref_pins(2, b, 0, 3)}, "io_pad6",
                       $sformatf("buttons %h: no timeout between falls TIMEOUT-20 apart", b));
            th2(1'b1);
            expect_reg(4'h2, {2'b01, ref_pins(2, b, 1, 3)}, "io_pad6",
                       $sformatf("buttons %h phase 3 TH high", b));
            repeat (TIMEOUT + 4) @(negedge clk);
        end
        // TH as an input: writes to bit 6 never reach the pad.
        wreg(4'h5, 8'h00);
        b = 12'hFFF; pad2 = b;
        for (int k = 0; k < 4; k++) begin
            wreg(4'h2, 8'h00);
            wreg(4'h2, 8'h40);
        end
        expect_reg(4'h2, {2'b01, ref_pins(2, b, 1, 0)}, "io_pad6", "TH an input: phase 0");
        pad2 = 12'h0;
        $display("[md_io_tb] check io_pad6 done");

        //--- io_none --------------------------------------------------------------------
        pad1_type = 2'd0; pad2_type = 2'd3; pad1 = 12'hFFF; pad2 = 12'hFFF;
        expect_reg(4'h1, 8'h7F, "io_none", "port 1, type 0");
        expect_reg(4'h2, 8'h7F, "io_none", "port 2, type 3");
        expect_reg(4'h3, 8'h7F, "io_none", "port 3");
        pad1_type = 2'd1; pad2_type = 2'd2; pad1 = 12'h0; pad2 = 12'h0;
        $display("[md_io_tb] check io_none done");

        //--- io_th_int ------------------------------------------------------------------
        for (int p = 0; p < 3; p++) begin
            int base;
            wreg(4'(4 + p), 8'h80);             // TH interrupt on, TH an input
            base = n_ext;
            th[p] = 1'b0; repeat (4) @(negedge clk);
            check(n_ext == base + 1, "io_th_int", $sformatf("port %0d fall: %0d pulses", p + 1, n_ext - base));
            expect_reg(4'(1 + p), {1'b0, 1'b0, (p == 2) ? 6'h3F : ref_pins(p == 0 ? 1 : 2, 12'h0, 0, 0)},
                       "io_th_int", "TH pin reads low");
            th[p] = 1'b1; repeat (4) @(negedge clk);
            check(n_ext == base + 1, "io_th_int", $sformatf("port %0d rise pulsed", p + 1));
            wreg(4'(4 + p), 8'h00);             // Disabled
            th[p] = 1'b0; repeat (4) @(negedge clk); th[p] = 1'b1; repeat (4) @(negedge clk);
            check(n_ext == base + 1, "io_th_int", $sformatf("port %0d pulsed while disabled", p + 1));
            wreg(4'(1 + p), 8'h40);             // TH an output, interrupt on
            wreg(4'(4 + p), 8'hC0);
            th[p] = 1'b0; repeat (4) @(negedge clk);
            wreg(4'(1 + p), 8'h00);             // Output falls: no interrupt
            repeat (4) @(negedge clk);
            check(n_ext == base + 1, "io_th_int", $sformatf("port %0d pulsed with TH an output", p + 1));
            th[p] = 1'b1;
            wreg(4'(4 + p), 8'h00);
            wreg(4'(1 + p), 8'h00);
        end
        $display("[md_io_tb] check io_th_int done");

        if (failures != 0) $fatal(1, "[md_io_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_io_tb] PASS: io_reset, io_regs, io_port_dir, io_pad3, io_pad6, io_none, io_th_int");
        $finish;
    end

endmodule : md_io_tb
`default_nettype wire
