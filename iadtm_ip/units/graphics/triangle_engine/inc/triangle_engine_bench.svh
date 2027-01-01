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
    wire  [31:0]        araddr;
    wire  [3:0]         arlen;
    wire  [2:0]         arsize;
    wire  [1:0]         arburst;
    wire                arvalid, rready;
    logic               arready = 1'b0, rvalid = 1'b0, rlast = 1'b0;
    logic [63:0]        rdata = '0;
    logic [1:0]         rresp = '0;
    always #5 clk = !clk;
    triangle_engine dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_psel(psel), .i_penable(penable), .i_pwrite(pwrite), .i_paddr(paddr), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr), .o_irq(irq), .i_frame_go(frame_go), .i_line_go(line_go), .i_line(line),
        .o_araddr(araddr), .o_arlen(arlen), .o_arsize(arsize), .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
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
    // The memory: up to eight reads on their way, each answered `latency` clocks after it was asked for and up to `jitter` more, in order
    //-----------------------------------------------------------------------------------
    int                 latency = 40, jitter = 0, gaps = 0;     // gaps: a beat is missing in one of so many clocks, 0 never
    typedef struct { logic [31:0] adr; longint due; } read_t;
    read_t              asked [$];
    int                 beat_now = 0;
    longint             clocks = 0;
    int                 fetched = 0, last_fetched = 0, reads = 0, bad_beats = 0;
    bit                 was_waiting = 1'b0;
    logic [31:0]        was_adr = '0;
    always @(posedge clk) if (rst_n) begin : MEMORY
        read_t       r;
        logic [31:0] a;
        clocks++;
        if (was_waiting) check(arvalid && (araddr == was_adr), "an address changed while it waited", 64'(araddr), 64'(was_adr));
        was_waiting = arvalid && !arready;
        was_adr     = araddr;
        if (arvalid && arready) begin
            check({araddr[5:0], arlen, arsize, arburst, rready} == {6'd0, 4'd7, 3'b011, 2'b01, 1'b1}, "a read's form", 64'(araddr), 0);
            r.adr = araddr;
            r.due = clocks + 64'(latency) + ((jitter == 0) ? 0 : 64'($urandom_range(jitter)));
            asked.push_back(r);
            check(asked.size() <= 8, "reads on their way", 64'(asked.size()), 8);
            reads++;
        end
        arready <= (gaps == 0) || ($urandom_range(gaps) != 0);
        rvalid  <= 1'b0;
        if ((asked.size() != 0) && (asked[0].due <= clocks) && ((gaps == 0) || ($urandom_range(gaps) != 0))) begin
            a      = asked[0].adr + 32'(8 * beat_now);
            rvalid <= 1'b1;
            rdata  <= {triangle_engine_word(a, 1), triangle_engine_word(a, 0)};
            rresp  <= (triangle_engine_bad(a) != 0) ? 2'b10 : 2'b00;
            rlast  <= (beat_now == 7);
            if (triangle_engine_bad(a) != 0) bad_beats++;
            beat_now++;
            if (beat_now == 8) begin
                beat_now = 0;
                void'(asked.pop_front());
            end
        end
    end : MEMORY

    //-----------------------------------------------------------------------------------
    // Every plane that setup works out, and every dot that is shown, against the model
    //-----------------------------------------------------------------------------------
    int                 drawn_line = -1;        // The line being drawn, -1 none
    int                 dots = 0;               // Its dots so far, up to the last one that has been written
    int                 walked = 0;             // and those that the walk has come by, drawn, hidden or passed over
    int                 coming = 0;             // The number of the last dot but one
    int                 passed = 0, last_passed = 0;            // Passed over in this picture, and in the last
    int                 order [$];              // Which of them are in the texture block
    int                 leaving [0:11];          // and in its last clocks, which none can stop in
    int                 waits = 0;              // Clocks in which they waited there
    int                 shown_line = -1;        // The one being shown
    int                 taken = 0;              // Its dots so far
    bit                 known = 1'b0;           // What it has to be is known
    int                 lates = 0, lines = 0, swaps = 0, pictures = 0, planes = 0, stats_lates = 0;
    logic [15:0]        slowest = '0, stats_slowest = '0;
    longint             all_dots = 0;
    longint             fogged = 0, shining = 0;    // Dots on their way with fog in front of them, and such that it doesn't cover though it would
    int                 corners = 0, placed = 0, held = 0;      // Turned, of those with a place, and clocks that one waited for the program
    int                 judged [0:3] = '{0, 0, 0, 0};           // Triangles to setup, outside, on the list, lost
    localparam int      SLACK = 48;             // A line's last dots on their way out, and a few clocks that the model doesn't count
    // The clocks of the lines in which no dot waited
    int                 excess = -1000, free_lines = 0; // More than the model counts: the most, and in how many lines
    longint             all_passed = 0;
    longint             took = 0, expected = 0;
    always @(posedge clk) if (rst_n) begin : COMPARE
        int           width, n;
        longint       mask;
        bit           late;
        width = triangle_engine_width();
        // The geometry unit: every corner it turns, every word it writes, and what becomes of every triangle
        if (dut.w_geo_flags_wr) begin
            corners++;
            check(32'(dut.w_geo_adr[12:2]) == triangle_engine_turned(0), "a corner out of turn", 64'(dut.w_geo_adr[12:2]), 64'(triangle_engine_turned(0)));
            check(32'(dut.w_geo_flags) == triangle_engine_turned(1), $sformatf("corner %0d, what it is outside of", dut.w_geo_adr[12:2]), 64'(dut.w_geo_flags), 64'(triangle_engine_turned(1)));
            check(dut.w_geo_wr == !dut.w_geo_flags[5], "whether a corner gets a place", 64'(dut.w_geo_wr), 64'(!dut.w_geo_flags[5]));
            if (dut.w_geo_wr) check((dut.w_geo_dat == triangle_engine_turned(2)) && (dut.w_geo_adr[1:0] == 2'd0), $sformatf("corner %0d, X and Y", dut.w_geo_adr[12:2]), 64'(dut.w_geo_dat), 64'(triangle_engine_turned(2)));
            else void'(triangle_engine_turned(4));
        end
        else if (dut.w_geo_wr) begin
            placed++;
            check((dut.w_geo_dat == triangle_engine_turned(3)) && (32'(dut.w_geo_adr) == triangle_engine_turned(0) * 4 + 1), $sformatf("corner %0d, W", dut.w_geo_adr[12:2]), 64'(dut.w_geo_dat), 64'(triangle_engine_turned(3)));
            void'(triangle_engine_turned(4));
        end
        if (dut.w_corner_wr && dut.u_geometry.rp_on && (dut.u_geometry.c_place || dut.u_geometry.c_depth)) held++;
        if (dut.u_gate.c_decide) begin
            n = dut.u_gate.c_outside ? 1 : dut.u_gate.c_list ? 2 : dut.w_cut_over ? 3 : 0;
            judged[n]++;
            check((32'(n) == triangle_engine_judged(0)) && (dut.u_gate.c_queue == (n == 0)), "what becomes of a triangle", 64'(n), 64'(triangle_engine_judged(0)));
            check({dut.u_gate.r_a, dut.u_gate.r_b} == {triangle_engine_judged(1), triangle_engine_judged(2)}, "a triangle out of turn", {dut.u_gate.r_a, dut.u_gate.r_b}, {triangle_engine_judged(1), triangle_engine_judged(2)});
            void'(triangle_engine_judged(3));
        end
        // READY: nothing is still to come
        if (dut.u_regs.c_done) check((triangle_engine_to_come() == 0) && (int'(dut.w_kept) == triangle_engine_kept()), "READY too early", 64'(dut.w_kept), 64'(triangle_engine_kept()));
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
            if (!dut.w_late) check(!dut.u_line.r1_valid && !dut.u_line.rm_valid && (order.size() == 0), "a line is called finished with dots still on their way", 0, 0);
            if (!dut.w_late && (waits == 0)) begin
                n = triangle_engine_expected(drawn_line, -1);
                check(int'(dut.w_clocks) <= n + SLACK, "the line took longer than the model says", 64'(dut.w_clocks), 64'(n));
                free_lines++;
                took     += 64'(dut.w_clocks);
                expected += 64'(n);
                if (int'(dut.w_clocks) - n > excess) excess = int'(dut.w_clocks) - n;
            end
            // With waits the depths come later, at worst too late for any dot to be passed over
            if (!dut.w_late && (waits != 0)) check(int'(dut.w_clocks) <= triangle_engine_expected(drawn_line, 1 << 30) + waits + SLACK, "the line took too long", 64'(dut.w_clocks), 64'(waits));
        end
        // A dot is known by its number on the line: hidden ones and those of texel 0 end on the way, all others are written
        if (leaving[11] != 0) dots = leaving[11];
        check((leaving[11] != 0) || !dut.u_line.r2_valid, "a dot is written that hasn't left", 0, 0);
        for (int i = 11; i > 0; i--) leaving[i] = leaving[i-1];
        leaving[0] = 0;
        if (dut.u_texture.c_leave) begin
            check(order.size() != 0, "a dot leaves that hasn't come", 0, 0);
            if (order.size() != 0) leaving[0] = order.pop_front();
        end
        if (dut.u_texture.c_pass) order.push_back(coming);
        coming = walked;                                        // The dot that comes in the next clock, if one does
        if (dut.w_dot_valid) begin
            check(dut.u_texture.r_room != 0, "a dot comes for which there is no room", 0, 0);
        end
        // The walk's groups come in time and in turn
        if (dut.u_walk.c_pop) check(dut.u_walk.r_wait != 0, "the look ahead is late", 0, 0);
        if (dut.u_walk.c_load) check(!dut.u_walk.r_on || dut.u_walk.c_done, "a triangle is cut short", 0, 0);
        if (dut.u_walk.r_on && dut.w_tex_ready) begin
            n = !dut.u_walk.r_pass ? 1 : dut.u_walk.r_final ? int'(dut.u_walk.r_last) + 1 : 4;
            walked += n;
            if (dut.u_walk.r_pass && !dut.c_stop) passed += n;
        end
        if ((dut.u_texture.rh_valid && !dut.u_texture.c_leave) || (dut.u_texture.rk_valid && !dut.u_texture.c_go)) waits++;
        if (dut.w_fetch) fetched++;
        if (dut.w_tex_valid && dut.u_fog.r_part != 0) fogged++;
        if (dut.u_texture.r_out_on[0] && dut.w_early_through && !dut.u_fog.c_deep[20]) shining++;
        if (dut.c_stop) begin
            late  = (drawn_line >= 0) && dut.u_line.r_drawing && dut.w_late;
            known = (drawn_line >= 0) && !(late && dut.w_hold);
            if (drawn_line >= 0) begin
                lines++;
                n = triangle_engine_line(drawn_line, late ? dots : -1);
                check(n == (late ? dots : walked), $sformatf("dots drawn on line %0d", drawn_line), 64'(late ? dots : walked), 64'(n));
            end
            if (late) begin
                lates++;
                stats_lates++;
            end
            dots       = 0;
            walked     = 0;
            waits      = 0;
            order.delete();
            for (int i = 0; i <= 11; i++) leaving[i] = 0;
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
            last_fetched  = fetched;
            last_passed   = passed;
            passed        = 0;
            fetched       = 0;
            stats_slowest = '0;
            triangle_engine_frame_go(int'(dut.w_swap));
        end
    end : COMPARE
