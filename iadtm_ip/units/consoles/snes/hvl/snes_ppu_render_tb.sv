// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_ppu with its renderer against sw/ppu_model.py: replays a stimulus through the B-bus, runs
// the counters, and compares every dot of every visible line and the sprite flags after each frame.
// +STIM=<file> +GOLD=<file>; +EXPECT_OVERRUN for a scene that has to reach the line's deadline.
module snes_ppu_render_tb;
    localparam int CLOCKS_PER_DOT = 4;
    localparam int DOTS_PER_LINE  = 340;
    localparam int H_BLANK_WRITE  = 276;    // Dot of the H-blank writes for the next line
    localparam int HBLANK_START   = 274;
    localparam int MAX_FAILS      = 20;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] adr = 8'd0;
    logic [7:0] dat = 8'd0;
    logic wr_stb = 1'b0;
    logic rd_stb = 1'b0;
    logic [8:0] h = 9'd0;
    logic [8:0] v = 9'd0;
    logic dot_tick = 1'b0;
    logic field = 1'b0;
    logic vblank = 1'b1;
    logic hblank = 1'b0;
    wire [7:0] rd_dat;
    wire hit;
    wire pix_valid;
    wire [7:0] x_out;
    wire [7:0] y_out;
    wire [14:0] main_px;
    wire [14:0] sub_px;
    wire overrun;

    always #5 clk = ~clk;

    snes_ppu dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(adr), .i_dat(dat), .i_wr_stb(wr_stb), .i_rd_stb(rd_stb),
        .o_dat(rd_dat), .o_hit(hit), .i_vblank(vblank), .i_hblank(hblank), .i_h(h), .i_v(v),
        .i_dot_tick(dot_tick), .i_field(field), .o_regs(), .o_pix_valid(pix_valid), .o_x(x_out), .o_y(y_out),
        .o_main(main_px), .o_sub(sub_px), .o_overrun(overrun)
    );

    int fails = 0;
    int pixels_checked = 0;
    int lines_checked = 0;
    int frames_checked = 0;
    int max_line_clocks = 0;
    int line_clocks = 0;

    task automatic fail(input string msg);
        fails++;
        if (fails <= MAX_FAILS) $display("FAIL %s", msg);
        if (fails == MAX_FAILS) $display("... further failures not shown");
    endtask

    // Longest time the renderer stays busy after a line starts
    always_ff @(posedge clk) begin
        if (h == 9'd0 && line_clocks > CLOCKS_PER_DOT) line_clocks <= 0;
        else if (dut.u_render.r_state != 4'd0) begin
            line_clocks <= line_clocks + 1;
            if (line_clocks + 1 > max_line_clocks) max_line_clocks <= line_clocks + 1;
        end
    end

    task automatic bus_wr(input logic [7:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a;
        dat = d;
        wr_stb = 1'b1;
        @(negedge clk);
        wr_stb = 1'b0;
    endtask

    int gold_fd;
    logic [14:0] want_main [0:255];
    logic [14:0] want_sub [0:255];
    int want_line = -1;

    task automatic read_gold_line(input int line);
        string kind;
        int n, got_line, m, s;
        n = $fscanf(gold_fd, " %s %h", kind, got_line);
        if (kind != "P" || got_line != line)
            $fatal(1, "gold file: expected line %0d, have %s %0d", line, kind, got_line);
        for (int i = 0; i < 256; i++) begin
            n = $fscanf(gold_fd, " %h %h", m, s);
            want_main[i] = 15'(m);
            want_sub[i]  = 15'(s);
        end
        want_line = line;
    endtask

    int next_x = 0;
    always @(negedge clk) begin
        if (pix_valid) begin
            if (int'(y_out) != want_line)
                fail($sformatf("dot on line %0d while checking %0d", y_out, want_line));
            else begin
                if (int'(x_out) != next_x) fail($sformatf("line %0d: column %0d, expected %0d", y_out, x_out, next_x));
                if (main_px !== want_main[x_out])
                    fail($sformatf("line %0d x %0d: main %04x want %04x", y_out, x_out, main_px, want_main[x_out]));
                if (sub_px !== want_sub[x_out])
                    fail($sformatf("line %0d x %0d: sub %04x want %04x", y_out, x_out, sub_px, want_sub[x_out]));
                pixels_checked++;
            end
            next_x = (x_out == 8'd255) ? 0 : int'(x_out) + 1;
        end
    end

    // Writes for the H-blank before a line
    int hw_adr [int][$];
    int hw_dat [int][$];

    task automatic run_frame(input int lines);
        int vdisp;
        vdisp = dut.r_regs[8*8'h33 + 2] ? 240 : 225;
        for (int line = 0; line < lines; line++) begin
            for (int dot = 0; dot < DOTS_PER_LINE; dot++) begin
                @(negedge clk);
                h = 9'(dot);
                v = 9'(line);
                vblank = (line >= vdisp);
                hblank = (dot >= HBLANK_START) || (dot == 0);
                // A line drawn during this one is shown during the next.
                if (dot == 0 && line >= 2 && line <= vdisp) begin
                    read_gold_line(line - 1);
                    lines_checked++;
                end
                repeat (CLOCKS_PER_DOT - 2) @(negedge clk);
                dot_tick = 1'b1;
                @(negedge clk);
                dot_tick = 1'b0;
                if (dot == H_BLANK_WRITE && hw_adr.exists(line + 1)) begin
                    foreach (hw_adr[line + 1][i]) begin
                        @(negedge clk);
                        adr = 8'(hw_adr[line + 1][i]);
                        dat = 8'(hw_dat[line + 1][i]);
                        wr_stb = 1'b1;
                        @(negedge clk);
                        wr_stb = 1'b0;
                    end
                end
            end
        end
    endtask

    initial begin
        string stim_path, gold_path, kind;
        int fd, n, a, b, c, want_t, want_r;
        logic [7:0] stat;
        if (!$value$plusargs("STIM=%s", stim_path) || !$value$plusargs("GOLD=%s", gold_path))
            $fatal(1, "need +STIM= and +GOLD=");
        fd = $fopen(stim_path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", stim_path);
        gold_fd = $fopen(gold_path, "r");
        if (gold_fd == 0) $fatal(1, "cannot open %s", gold_path);
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        forever begin
            n = $fscanf(fd, " %s", kind);
            if (n != 1) break;
            if (kind == "W") begin
                n = $fscanf(fd, " %h %h", a, b);
                bus_wr(8'(a), 8'(b));
            end
            else if (kind == "H") begin
                n = $fscanf(fd, " %h %h %h", a, b, c);
                hw_adr[a].push_back(b);
                hw_dat[a].push_back(c);
            end
            else if (kind == "F") begin
                // Pending H-blank writes follow this record: read them all first.
                int pos;
                n = $fscanf(fd, " %h %h", a, b);
                field = b[0];
                forever begin
                    int line, wa, wd;
                    string k2;
                    pos = $ftell(fd);
                    n = $fscanf(fd, " %s", k2);
                    if (n != 1 || k2 != "H") begin
                        n = $fseek(fd, pos, 0);
                        break;
                    end
                    n = $fscanf(fd, " %h %h %h", line, wa, wd);
                    hw_adr[line].push_back(wa);
                    hw_dat[line].push_back(wd);
                end
                run_frame(a);
                hw_adr.delete();
                hw_dat.delete();
                n = $fscanf(gold_fd, " %s %h %h", kind, want_t, want_r);
                if (kind != "T") $fatal(1, "gold file: expected T, have %s", kind);
                adr = 8'h3E;
                repeat (3) @(negedge clk);
                stat = rd_dat;
                if (want_t != 2 && int'(stat[7]) != want_t) fail($sformatf("frame %0d: time over %0d want %0d", frames_checked, stat[7], want_t));
                if (want_r != 2 && int'(stat[6]) != want_r) fail($sformatf("frame %0d: range over %0d want %0d", frames_checked, stat[6], want_r));
                frames_checked++;
                $display("frame %0d: %0d failures so far, %0d pixels, longest line %0d clocks",
                         frames_checked, fails, pixels_checked, max_line_clocks);
            end
            else begin
                $fatal(1, "bad stimulus record %s", kind);
            end
        end
        if ($test$plusargs("EXPECT_OVERRUN")) begin
            if (!overrun) fail("the scene was meant to reach the deadline");
        end
        else if (overrun) fail("a line did not finish in time");
        $display("snes_ppu_render_tb: %0d frames, %0d lines, %0d pixels, %0d failures, longest line %0d clocks",
                 frames_checked, lines_checked, pixels_checked, fails, max_line_clocks);
        if (fails != 0) $fatal(1, "snes_ppu_render_tb failed");
        $display("snes_ppu_render_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
