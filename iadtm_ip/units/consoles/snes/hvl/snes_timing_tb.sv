// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Directed checks for the 5A22 H/V counters, NMI flag/edge and IRQ timer.
module snes_timing_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic tick = 1'b1;
    logic overscan = 1'b0;
    logic interlace = 1'b0;
    wire  field;
    logic we = 1'b0;
    logic re = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic [7:0] wdat = 8'h00;
    wire  [7:0] rdat;
    wire hit, nmi_n, irq_n, vblank, hblank;
    wire [8:0] h, v;
    wire [7:0] nmitimen;

    always #5 clk = ~clk;

    snes_timing dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_dot_tick(tick), .i_overscan(overscan), .i_interlace(interlace), .o_field(field),
        .i_joy_busy(1'b0), .i_we(we), .i_re(re), .i_adr(adr), .i_dat(wdat),
        .o_dat(rdat), .o_hit(hit), .o_nmi_n(nmi_n), .o_irq_n(irq_n), .o_h(h), .o_v(v),
        .o_vblank(vblank), .o_joy_start(), .o_hblank(hblank), .o_nmitimen(nmitimen)
    );

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d expected %0d", name, got, expected);
        end
    endtask

    task automatic wr(input logic [15:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a; wdat = d; we = 1'b1;
        @(negedge clk);
        we = 1'b0;
    endtask

    // Read with the clearing strobe, as the CPU bus does.
    task automatic rd(input logic [15:0] a, output logic [7:0] d);
        @(negedge clk);
        adr = a; re = 1'b1;
        #1 d = rdat;
        @(negedge clk);
        re = 1'b0;
    endtask

    task automatic run_to(input int line, input int dot);
        int guard = 0;
        while (!(int'(v) == line && int'(h) == dot) && guard < 400000) begin
            @(negedge clk);
            guard++;
        end
        if (guard >= 400000) begin
            fail_count++;
            $display("FAIL run_to %0d,%0d timed out", line, dot);
        end
    endtask

    logic [7:0] d;
    int irq_edges;

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Counter wrap: dot 339 -> 0 and the line increments.
        run_to(0, 339);
        @(negedge clk);
        check("wrap h", int'(h), 0);
        check("wrap v", int'(v), 1);
        check("hit", int'(hit), 0);

        // NMI flag: set at dot 1 of line 225, visible in $4210, cleared by a read.
        run_to(224, 300);
        rd(16'h4210, d);
        check("rdnmi pre", int'(d[7]), 0);
        run_to(225, 2);
        check("vblank", int'(vblank), 1);
        check("nmi masked", int'(nmi_n), 1);
        rd(16'h4210, d);
        check("rdnmi set", int'(d[7]), 1);
        check("cpu version", int'(d[3:0]), 2);
        rd(16'h4210, d);
        check("rdnmi cleared", int'(d[7]), 0);

        // Enabling NMI after the flag is set raises the edge; a read drops it.
        run_to(226, 0);
        run_to(224, 0);
        run_to(225, 3);
        wr(16'h4200, 8'h80);
        @(negedge clk);
        check("nmi asserted", int'(nmi_n), 0);
        rd(16'h4210, d);
        @(negedge clk);
        check("nmi cleared by read", int'(nmi_n), 1);

        // The flag clears at the end of V-blank even if unread.
        run_to(261, 339);
        @(negedge clk);
        check("frame wrap v", int'(v), 0);
        check("vblank off", int'(vblank), 0);
        rd(16'h4210, d);
        check("flag gone at frame end", int'(d[7]), 0);

        // Overscan moves V-blank to line 240.
        overscan = 1'b1;
        run_to(226, 5);
        check("no vblank at 226 overscan", int'(vblank), 0);
        run_to(240, 5);
        check("vblank at 240 overscan", int'(vblank), 1);
        overscan = 1'b0;
        wr(16'h4200, 8'h00);

        // Field and frame length: 262 lines, and with interlace 263 in the frames of field 0.
        begin
            automatic int lines[0:3];
            automatic logic fields[0:3];
            automatic int max_v;
            for (int mode = 0; mode < 2; mode++) begin
                interlace = (mode == 1);
                run_to(0, 0);                       // Into a whole frame
                @(negedge clk);
                while (v == 9'd0) @(negedge clk);
                for (int f = 0; f < 4; f++) begin
                    max_v = 0;
                    while (v != 9'd0) begin
                        if (int'(v) > max_v) max_v = int'(v);
                        @(negedge clk);
                    end
                    lines[f]  = max_v + 1;
                    fields[f] = field;              // Field of the frame now starting
                    while (v == 9'd0) @(negedge clk);
                end
                // fields[f] started just after a frame of lines[f] lines, with the other field.
                for (int f = 0; f < 4; f++) begin
                    check($sformatf("field toggles, interlace %0d frame %0d", mode, f), int'(fields[f]), int'(!fields[(f + 1) % 4]));
                    check($sformatf("frame length, interlace %0d frame %0d", mode, f), lines[f],
                          (mode == 1 && fields[f] == 1'b1) ? 263 : 262);
                end
            end
            interlace = 1'b0;
        end

        // H-blank flag.
        run_to(10, 100);
        check("hblank off", int'(hblank), 0);
        run_to(10, 280);
        check("hblank on", int'(hblank), 1);

        // H-IRQ: fires once per line at HTIME + 3; a $4211 read clears it.
        wr(16'h4207, 8'd100);
        wr(16'h4208, 8'h00);
        wr(16'h4200, 8'h10);
        run_to(20, 50);
        rd(16'h4211, d);
        check("h irq idle", int'(irq_n), 1);
        run_to(20, 104);
        @(negedge clk);
        check("h irq asserted", int'(irq_n), 0);
        rd(16'h4211, d);
        check("timeup bit", int'(d[7]), 1);
        @(negedge clk);
        check("h irq cleared", int'(irq_n), 1);
        run_to(21, 50);
        check("h irq still clear", int'(irq_n), 1);
        run_to(21, 104);
        @(negedge clk);
        check("h irq next line", int'(irq_n), 0);
        wr(16'h4200, 8'h00);
        check("irq off clears", int'(irq_n), 1);

        // V-IRQ: line VTIME at dot 2.
        wr(16'h4209, 8'd100);
        wr(16'h420A, 8'h00);
        wr(16'h4200, 8'h20);
        run_to(100, 0);
        check("v irq idle", int'(irq_n), 1);
        run_to(100, 4);
        check("v irq asserted", int'(irq_n), 0);
        rd(16'h4211, d);
        @(negedge clk);
        check("v irq cleared", int'(irq_n), 1);
        run_to(100, 200);
        check("v irq once per frame", int'(irq_n), 1);

        // H+V IRQ: single hit at (VTIME, HTIME+3).
        wr(16'h4200, 8'h30);
        run_to(100, 50);
        irq_edges = 0;
        check("hv idle", int'(irq_n), 1);
        run_to(100, 104);
        @(negedge clk);
        check("hv asserted", int'(irq_n), 0);
        rd(16'h4211, d);
        run_to(101, 104);
        @(negedge clk);
        check("hv wrong line", int'(irq_n), 1);

        // 9-bit VTIME.
        wr(16'h4209, 8'h05);
        wr(16'h420A, 8'h01);
        wr(16'h4200, 8'h20);
        run_to(261, 10);
        check("vtime 261 asserted", int'(irq_n), 0);
        rd(16'h4211, d);

        // Reset clears flags and counters.
        rst_n = 1'b0;
        @(negedge clk);
        check("rst h", int'(h), 0);
        check("rst irq", int'(irq_n), 1);
        check("rst nmitimen", int'(nmitimen), 0);

        $display("snes_timing_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "timing_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
