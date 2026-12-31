//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_bench.svh
//  Module:      included in the benches
//  Description:
//      The engine, its bus, and what compares it with the model: each plane that setup works out,
//      how many dots a line draws and how long that takes, and each dot shown.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
    //-----------------------------------------------------------------------------------
    // The engine
    //-----------------------------------------------------------------------------------
    logic               clk = 1'b0, rst_n = 1'b0;
    logic               psel = 1'b0, penable = 1'b0, pwrite = 1'b0;
    logic [15:0]        paddr = '0;
    logic [31:0]        pwdata = '0;
    logic [3:0]         pstrb = '1;
    wire                pready, pslverr, irq;
    wire  [31:0]        prdata;
    logic               frame_go = 1'b0, line_go = 1'b0;
    logic signed [10:0] line = '0;
    logic               bg_ready = 1'b0;
    wire                bg_on;
    wire                bg_valid;
    wire  [23:0]        bg_rgb;
    wire  [2:0]         bg_pri;
    always #5 clk = !clk;
    triangle_engine dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_psel(psel), .i_penable(penable), .i_pwrite(pwrite), .i_paddr(paddr), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr), .o_irq(irq), .i_frame_go(frame_go), .i_line_go(line_go), .i_line(line),
        .o_bg_on(bg_on), .o_bg_valid(bg_valid), .i_bg_ready(bg_ready), .o_bg_rgb(bg_rgb), .o_bg_pri(bg_pri));

    int                 checks = 0, errors = 0;
    bit                 save_picture = 1'b0;    // Keep what is shown for triangle_engine_save
    bit                 again = 1'b0;           // A line is shown the second time
    int                 last_lates = 0;         // The last picture's
    logic [15:0]        last_slowest = '0;
    task automatic check(input bit ok, input string what, input longint got, input longint want);
        checks++;
        if (!ok) begin
            errors++;
            if (errors <= 20) $display("%0t: %s: got %0h, want %0h", $time, what, got, want);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The bus
    //-----------------------------------------------------------------------------------
    task automatic bus(input bit wr, input logic [15:0] adr, input logic [31:0] data, output logic [31:0] got, output bit err);
        // Driven just after the clock's edge, so that one access may follow another at once
        #1;
        psel   = 1'b1;
        pwrite = wr;
        paddr  = adr;
        pwdata = data;
        @(posedge clk);
        #1 penable = 1'b1;
        do @(posedge clk); while (!pready);
        got = prdata;
        err = pslverr;
        #1;
        psel    = 1'b0;
        penable = 1'b0;
    endtask
    // To the engine and the model
    task automatic put(input logic [15:0] adr, input logic [31:0] data);
        logic [31:0] got;
        bit          err;
        bus(1'b1, adr, data, got, err);
        check(!err, "a write is answered with an error", 64'(adr), 0);
        triangle_engine_write(32'(adr), data);
    endtask
    task automatic get(input logic [15:0] adr, output logic [31:0] got);
        bit          err;
        bus(1'b0, adr, '0, got, err);
        check(!err, "a read is answered with an error", 64'(adr), 0);
    endtask

    //-----------------------------------------------------------------------------------
    // Every plane that setup works out, and every dot that is shown, against the model
    //-----------------------------------------------------------------------------------
    int                 drawn_line = -1;        // The line being drawn, -1 none
    int                 dots = 0;               // Its dots so far
    int                 shown_line = -1;        // The one being shown
    int                 taken = 0;              // Its dots so far
    bit                 known = 1'b0;           // What it has to be is known
    int                 lates = 0, lines = 0, swaps = 0, pictures = 0, planes = 0, stats_lates = 0;
    logic [15:0]        slowest = '0, stats_slowest = '0;
    longint             all_dots = 0;
    always @(posedge clk) if (rst_n) begin : COMPARE
        int           width, n;
        longint       mask;
        bit           late;
        width = triangle_engine_width();
        // Setup
        if (dut.w_edge_wr) begin
            check(64'(dut.w_y0) == triangle_engine_plane(int'(dut.w_setup_num), 6, 0), "first line", 64'(dut.w_y0), triangle_engine_plane(int'(dut.w_setup_num), 6, 0));
            check(64'(dut.w_y1) == triangle_engine_plane(int'(dut.w_setup_num), 6, 1), "last line", 64'(dut.w_y1), triangle_engine_plane(int'(dut.w_setup_num), 6, 1));
        end
        if (dut.w_plane_wr) begin
            n    = int'(dut.w_plane);
            mask = (n == 0) ? 64'h7_FFFF_FFFF : (n <= 3) ? 64'h1F_FFFF : 64'h1F_FFFF_FFFF;
            planes++;
            check((64'(dut.w_at) & mask) == triangle_engine_plane(int'(dut.w_setup_num), n, 0), $sformatf("plane %0d at", n), 64'(dut.w_at) & mask, triangle_engine_plane(int'(dut.w_setup_num), n, 0));
            check((64'(dut.w_dx) & mask) == triangle_engine_plane(int'(dut.w_setup_num), n, 1), $sformatf("plane %0d dx", n), 64'(dut.w_dx) & mask, triangle_engine_plane(int'(dut.w_setup_num), n, 1));
            check((64'(dut.w_dy) & mask) == triangle_engine_plane(int'(dut.w_setup_num), n, 2), $sformatf("plane %0d dy", n), 64'(dut.w_dy) & mask, triangle_engine_plane(int'(dut.w_setup_num), n, 2));
        end
        // Dots shown
        if (bg_valid && bg_ready) begin
            n = dut.w_double ? taken / 2 : taken;
            if (shown_line < 0 || n >= width) check(1'b0, "a dot that nobody asked for", 64'(taken), 0);
            else if (known) check({5'd0, bg_pri, bg_rgb} == triangle_engine_dot(n), $sformatf("line %0d dot %0d", shown_line, n), 64'({bg_pri, bg_rgb}), 64'(triangle_engine_dot(n)));
            if (save_picture && shown_line >= 0) triangle_engine_canvas((dut.w_double ? 2 * shown_line + (again ? 1 : 0) : shown_line) * 640 + taken, 32'(bg_rgb));
            taken++;
            all_dots++;
        end
        // Lines
        if (dut.w_drawn) begin
            stats_slowest = (dut.w_clocks > stats_slowest) ? dut.w_clocks : stats_slowest;
            if (!dut.w_late) check(!dut.u_line.r1_valid && !dut.u_line.rm_valid, "a line is called finished with dots still on their way", 0, 0);
            if (!dut.w_late) check(int'(dut.w_clocks) <= width + last_budget(), "the line took too long", 64'(dut.w_clocks), 64'(width + last_budget()));
        end
        if (dut.u_line.r2_valid) dots++;
        if (dut.c_stop) begin
            late  = (drawn_line >= 0) && dut.u_line.r_drawing && dut.w_late;
            known = (drawn_line >= 0) && !(late && dut.w_hold);
            if (drawn_line >= 0) begin
                lines++;
                n = triangle_engine_line(drawn_line, late ? dots : -1);
                check(n == dots, $sformatf("dots drawn on line %0d", drawn_line), 64'(dots), 64'(n));
            end
            if (late) begin
                lates++;
                stats_lates++;
            end
            dots       = 0;
            drawn_line = dut.w_draw_go ? int'(dut.w_draw_line) : -1;
        end
        if (line_go) begin
            check(32'(bg_on) == triangle_engine_on(), "whether the engine is on", 64'(bg_on), 64'(triangle_engine_on()));
            taken      = 0;
            again      = !dut.w_new;
            shown_line = dut.w_show_go ? (dut.w_double ? int'(line) / 2 : int'(line)) : -1;
        end
        if (frame_go) begin
            shown_line = -1;
            pictures++;
            if (dut.w_swap) swaps++;
            last_lates   = stats_lates;
            last_slowest = stats_slowest;
            stats_lates   = 0;
            stats_slowest = '0;
            triangle_engine_frame_go(int'(dut.w_swap));
        end
    end : COMPARE
    // What the line being drawn may take besides its wiping: 12 clocks and its dots for each triangle, a clock to look at
    // each of the set, and the way through
    function automatic int last_budget();
        last_budget = triangle_engine_budget(drawn_line) + int'(dut.c_count) + 60;
    endfunction
