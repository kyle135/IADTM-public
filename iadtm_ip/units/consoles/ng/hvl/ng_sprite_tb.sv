// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ng_sprite (Gate 6). The bench is the raster, both VRAMs
//  (the slow one's read port shared with a fix layer that takes it at random) and the
//  C ROM, and it holds a reference written from MAME's parse_sprites and draw_sprites
//  (src/mame/snk/neogeo_spr.cpp), drawing all 96 slots of a line as the hardware does.
//  Its LO table is built the way ngdevkit's zoom-rom.py builds it and its pixels are
//  decoded with the byte layout of MAME's neosprite_regular_device::draw_pixel, from
//  128-byte tiles that the C ROM port also serves, packed as ng_sprite's port says.
//  Each frame has its own VRAM contents, set in V-blank. Named checks:
//    spr_pixels  every active pixel equals the reference: sprites, chains, shrink at
//                every level, flips, auto-animation of 4 and 8 frames and stopped,
//                sizes 0, 32 and 33-63 with the wrap, the inverted half past line 256,
//                X wrap and the skipped X range, more than 96 sprites a line, and
//                random frames
//    spr_slots   one C ROM request for each slot the reference draws on each line: none
//                for the skipped X range, sprites off the line or the empty slots that
//                fall there; the empty slots drawing sticky sprite 0
//    spr_full    a frame with 96 drawn slots on every line, every C ROM read at the
//                budget: no line late
//    spr_port    one C ROM request outstanding; each answered after a random 1 to
//                CROM_MAX_LAT clocks (+CROM_LAT=<n> fixes it), junk on the bus
//                otherwise; every latency seen; no line late
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ng_sprite_tb;

    localparam int CROM_MAX_LAT = 12;           // C ROM latency budget (clocks)
    localparam int N_RANDOM     = 6;            // Random frames

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ce = 1'b0;
    logic [ 8:0] hcnt = 9'd0;
    logic [ 8:0] line = 9'h0F8;
    logic [ 2:0] aa = 3'd0;
    logic        aa_off = 1'b0;
    logic [10:0] vf_adr;
    logic [15:0] vf_dat = 16'd0;
    logic [14:0] vs_adr;
    logic        vs_gnt = 1'b1;
    logic [15:0] vs_dat = 16'd0;
    logic        crom_req, crom_ack = 1'b0;
    logic [23:0] crom_adr;
    logic [63:0] crom_dat = 64'd0;
    logic        de, opaque, late;
    logic [11:0] idx;

    always #20.69 clk = ~clk;

    ng_sprite dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce_pix ( ce ),
        .i_hcnt ( hcnt ), .i_line ( line ), .i_auto_anim ( aa ), .i_auto_anim_off ( aa_off ),
        .o_vf_adr ( vf_adr ), .i_vf_dat ( vf_dat ),
        .o_vs_adr ( vs_adr ), .i_vs_gnt ( vs_gnt ), .i_vs_dat ( vs_dat ),
        .o_crom_req ( crom_req ), .o_crom_adr ( crom_adr ), .i_crom_ack ( crom_ack ),
        .i_crom_dat ( crom_dat ),
        .o_de ( de ), .o_opaque ( opaque ), .o_idx ( idx ), .o_late ( late ));

    int failures = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[ng_sprite_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom; a cast of this wrapper's result is safe.
    function automatic logic [31:0] urand();
        return $urandom;
    endfunction

    //-----------------------------------------------------------------------------------
    // Memories
    //-----------------------------------------------------------------------------------
    logic [15:0] slow [0:32767];
    logic [15:0] fast [0:2047];

    `define NG_SPR_SLOW(a) slow[a]
    `define NG_SPR_FAST(a) fast[a]
    `define NG_SPR_AA      aa
    `define NG_SPR_AA_OFF  aa_off
    `include "ng_spr_ref.svh"

    //-----------------------------------------------------------------------------------
    // Raster: master / 4 pixel enables, 384 pixels, lines $F8-$1FF.
    //-----------------------------------------------------------------------------------
    int ph = 0;
    always @(negedge clk) begin : CE_GEN
        ce = rst_n && (ph == 0);
        ph = (ph == 3) ? 0 : ph + 1;
    end : CE_GEN

    always @(posedge clk) begin : RASTER
        if (rst_n && ce) begin
            if (hcnt == 9'd383) begin
                hcnt <= 9'd0;
                line <= (line == 9'h1FF) ? 9'h0F8 : line + 9'd1;
            end
            else
                hcnt <= hcnt + 9'd1;
        end
    end : RASTER

    //-----------------------------------------------------------------------------------
    // VRAM read ports. The fix layer takes the slow port in a random clock of 8; the
    // word after such a clock is junk to ng_sprite.
    //-----------------------------------------------------------------------------------
    int deny_den = 8;
    always @(posedge clk) begin : VRAM
        bit g;
        vf_dat <= fast[vf_adr];
        vs_dat <= vs_gnt ? slow[vs_adr] : 16'(urand());
        g = (deny_den == 0) || (urand() % deny_den != 0);
        vs_gnt <= g;
    end : VRAM

    //-----------------------------------------------------------------------------------
    // C ROM port: a random 1 to max_lat clocks (a third at 1), or +CROM_LAT; junk on
    // the bus except in the acknowledge clock.
    //-----------------------------------------------------------------------------------
    int          lat_fixed = 0, max_lat = CROM_MAX_LAT;
    int          crom_left = 0, n_req = 0, n_late = 0;
    logic [63:0] crom_q = 64'd0;
    bit          lat_seen [1:64];

    always @(posedge clk) begin : CROM
        int lat;
        bit ack_next;
        logic [63:0] dat_next;
        ack_next = 1'b0;
        dat_next = {urand(), urand()};
        if (rst_n) begin
            if (late) n_late++;
            if (crom_req) begin
                check(crom_left == 0, "spr_port", "a request before the last one's acknowledge");
                if (lat_fixed != 0)        lat = lat_fixed;
                else if (urand() % 3 == 0) lat = 1;
                else                       lat = $urandom_range(1, max_lat);
                lat_seen[lat] = 1;
                crom_left = lat;
                crom_q = crom_row(crom_adr);
                n_req++;
            end
            if (crom_left != 0) begin
                crom_left--;
                if (crom_left == 0) begin
                    ack_next = 1'b1;
                    dat_next = crom_q;
                end
            end
        end
        crom_ack <= ack_next;
        crom_dat <= dat_next;
    end : CROM

    //-----------------------------------------------------------------------------------
    // Frames
    //-----------------------------------------------------------------------------------
    task automatic clear_vram();
        for (int i = 0; i < 32768; i++) slow[i] = 16'd0;
        for (int i = 0; i < 2048; i++)  fast[i] = 16'd0;
    endtask

    // One sprite: start scanline ys (Y' = ys), size, sticky, X, shrinks; random tiles.
    task automatic put(input int n, input int ys, input int size, input bit sticky,
                       input int xp, input int zx, input int zy, input logic [15:0] amask);
        fast[11'h200 + n] = 16'(((('h200 - ys) & 'h1FF) << 7) | (size & 'h3F)) | (sticky ? 16'h0040 : 16'h0000);
        fast[11'h000 + n] = 16'(((zx & 'hF) << 8) | (zy & 'hFF));
        fast[11'h400 + n] = 16'((xp & 'h1FF) << 7);
        for (int t = 0; t < 32; t++) begin
            slow[(n << 6) | (t << 1)]     = 16'(urand());
            slow[(n << 6) | (t << 1) | 1] = 16'(urand()) & amask;
        end
    endtask

    // Random bits in every SCB word, sizes spread over 0, 1-31, 32 and 33-63.
    task automatic random_frame();
        int size, r;
        for (int i = 0; i < 'h6000; i++) slow[i] = 16'(urand());
        for (int n = 0; n < 512; n++) begin
            r = int'(urand() % 16);
            size = (r == 0) ? 0 : (r < 11) ? 1 + int'(urand() % 31) : (r < 13) ? 32 : 33 + int'(urand() % 31);
            fast[11'h200 + n] = 16'((urand() & 'hFF80) | size) | ((urand() % 10 < 3) ? 16'h0040 : 16'h0000);
            fast[11'h000 + n] = 16'(urand());
            fast[11'h400 + n] = 16'(urand());
        end
    endtask

    int frame_kind = 0;
    string frame_name;

    task automatic set_frame(input int f);
        aa     = 3'(urand());
        aa_off = (urand() % 4 == 0);
        clear_vram();
        case (f)
            0: frame_name = "empty";
            1: begin
                frame_name = "basic";
                for (int i = 1; i <= 12; i++)
                    put(i, 16 + 17*i, 1 + i % 4, 0, 6 + 25*i, 15, 255, 16'hFF0F);
                // Sprite 0 sticky: never listed, but drawn in every empty slot, each
                // time 16 pixels right of the last.
                put(0, 0, 0, 1, 0, 15, 255, 16'hFF0F);
            end
            2: begin
                frame_name = "chains and shrink";
                for (int b = 0; b < 8; b++)
                    for (int i = 0; i < 6; i++)
                        put(20 + 6*b + i, 20 + 26*b, 2 + b % 3, i != 0, 40*b, int'(urand() % 16),
                            (b < 4) ? int'(urand() % 256) : 255 - 16*b, 16'hFF0F);
            end
            3: begin
                frame_name = "tall, wrap and auto-animation";
                put(100, 16, 32, 0, 10, 15, 255, 16'hFFFF);
                put(101, 30, 33, 0, 40, 15, 16, 16'hFFFF);
                put(102, 200, 33, 0, 70, 12, 127, 16'hFFFF);
                put(103, 100, 40, 0, 100, 15, 255, 16'hFFFF);
                put(104, 400, 63, 0, 130, 7, 3, 16'hFFFF);
                put(105, 300, 20, 0, 160, 15, 200, 16'hFFFF);      // past line 256
                put(106, 460, 10, 0, 190, 15, 255, 16'hFFFF);      // wraps to the top
                put(107, 16, 33, 0, 220, 15, 0, 16'hFFFF);
                put(108, 50, 34, 0, 250, 15, 1, 16'hFFFF);
                put(109, 0, 0, 0, 280, 15, 255, 16'hFFFF);         // size 0
            end
            4: begin
                frame_name = "X wrap and the skipped range";
                put(150, 20, 8, 0, 'h1F1, 15, 255, 16'hFF0F);
                put(151, 40, 8, 0, 'h1F8, 10, 255, 16'hFF0F);
                put(152, 60, 8, 0, 'h1FF, 15, 255, 16'hFF0F);
                put(153, 80, 8, 0, 'h13F, 15, 255, 16'hFF0F);
                put(154, 100, 8, 0, 'h140, 15, 255, 16'hFF0F);
                put(155, 120, 8, 0, 'h1F0, 15, 255, 16'hFF0F);
                put(156, 140, 8, 0, 'h130, 15, 255, 16'hFF0F);     // a chain through $140
                for (int i = 157; i < 163; i++) put(i, 0, 0, 1, 0, 15, 0, 16'hFF0F);
                put(163, 160, 8, 0, 'h1E0, 15, 255, 16'hFF0F);     // a chain out of the range
                for (int i = 164; i < 170; i++) put(i, 0, 0, 1, 0, 15, 0, 16'hFF0F);
            end
            5: begin
                frame_name = "96 drawn slots a line";
                for (int i = 1; i <= 120; i++)
                    put(i, 16, 32, 0, (i * 3) % 300, 15, 255, 16'hFFFF);
            end
            default: begin
                frame_name = "random";
                random_frame();
            end
        endcase
    endtask

    //-----------------------------------------------------------------------------------
    // Pixel check: each enable registers the pixel at (line, hcnt); compare it at the
    // next negative edge.
    //-----------------------------------------------------------------------------------
    int          n_pix = 0, n_opaque = 0, bad_pix = 0, max_drawn = 0, full_lines = 0;
    int          frame_late = 0;
    logic [8:0]  q_line, q_hcnt;
    bit          q_v = 0;

    // C ROM requests during line L - 1 are line L's: one for each slot drawn.
    int          req_line = 0, req_done = 0, bad_slots = 0;
    always @(posedge clk) begin : REQ_COUNT
        if (rst_n && ce && hcnt == 9'd383) begin
            req_done = req_line + int'(crom_req);
            req_line = 0;
        end
        else if (crom_req) req_line++;
    end : REQ_COUNT

    always @(posedge clk) begin : SAMPLE_POS
        q_v    <= rst_n && ce;
        q_line <= line;
        q_hcnt <= hcnt;
    end : SAMPLE_POS

    always @(negedge clk) begin : PIX_CHECK
        bit exp_de, exp_op;
        logic [11:0] exp_idx;
        int x;
        if (q_v) begin
            if (q_hcnt == 9'd0 && q_line >= 9'h110 && q_line <= 9'h1EF) begin
                ref_line(int'(q_line) - 'h100);
                if (req_done != ref_drawn) begin
                    bad_slots++;
                    check(0, "spr_slots", $sformatf("%s frame, line %h: %0d C ROM requests, want %0d",
                          frame_name, q_line, req_done, ref_drawn));
                end
                if (ref_drawn > max_drawn) max_drawn = ref_drawn;
                if (ref_drawn == 96) full_lines++;
            end
            exp_de = (q_line >= 9'h110) && (q_line <= 9'h1EF) && (q_hcnt >= 9'd30) && (q_hcnt <= 9'd349);
            x      = int'(q_hcnt) - 30;
            exp_op = exp_de && (ref_buf[x][3:0] != 4'd0);
            exp_idx = exp_op ? ref_buf[x] : 12'd0;
            if (exp_de) n_pix++;
            if (exp_op) n_opaque++;
            if (de !== exp_de || opaque !== exp_op || (exp_op && idx !== exp_idx)) begin
                bad_pix++;
                check(0, "spr_pixels", $sformatf("%s frame, line %h x %0d: de %b opaque %b idx %h, want %b %b %h",
                      frame_name, q_line, x, de, opaque, idx, exp_de, exp_op, exp_idx));
            end
        end
    end : PIX_CHECK

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : RUN
        int n_frames, lat_n;
        build_lo();
        clear_vram();
        if ($value$plusargs("CROM_LAT=%d", lat_fixed)) max_lat = lat_fixed;
        n_frames = 6 + N_RANDOM;
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        for (int f = 0; f < n_frames; f++) begin
            // Set the frame in V-blank: the last line drawn ($1EF) is done and the first
            // list ($110) is parsed at line $10E.
            wait (line == 9'h1F0 && hcnt == 9'd0);
            @(negedge clk);
            set_frame(f);
            if (f == 5) begin
                max_lat   = (lat_fixed != 0) ? lat_fixed : CROM_MAX_LAT;
                lat_fixed = max_lat;            // spr_full: every read at the budget
            end
            else if (f == 6) begin
                lat_fixed = 0;
                void'($value$plusargs("CROM_LAT=%d", lat_fixed));
            end
            frame_late = n_late;
            wait (line == 9'h1EF);
            wait (line == 9'h1F0);
            if (f == 5)
                check(n_late == frame_late, "spr_full",
                      $sformatf("%0d lines late with every C ROM read at %0d clocks", n_late - frame_late, max_lat));
            $display("[ng_sprite_tb] frame %0d (%s): %0d late lines so far", f, frame_name, n_late);
        end
        lat_n = 0;
        for (int l = 1; l <= max_lat; l++) if (lat_seen[l]) lat_n++;
        check(n_late == 0, "spr_port", $sformatf("%0d lines late", n_late));
        check(lat_fixed != 0 || lat_n == max_lat, "spr_port",
              $sformatf("%0d of %0d latencies seen", lat_n, max_lat));
        check(full_lines >= 224, "spr_full", $sformatf("only %0d lines with 96 drawn slots", full_lines));
        $display("[ng_sprite_tb] check spr_pixels: %0d pixels, %0d opaque, %0d wrong; up to %0d drawn slots a line",
                 n_pix, n_opaque, bad_pix, max_drawn);
        $display("[ng_sprite_tb] check spr_slots: %0d lines with the wrong number of C ROM requests", bad_slots);
        $display("[ng_sprite_tb] check spr_full: %0d lines with 96 drawn slots", full_lines);
        $display("[ng_sprite_tb] check spr_port: %0d C ROM requests, %0d of %0d latencies seen, %0d lines late",
                 n_req, lat_n, max_lat, n_late);
        if (failures == 0) $display("[ng_sprite_tb] PASS: spr_pixels, spr_slots, spr_full, spr_port");
        else $fatal(1, "[ng_sprite_tb] %0d failures", failures);
        $finish;
    end : RUN

    `undef NG_SPR_SLOW
    `undef NG_SPR_FAST
    `undef NG_SPR_AA
    `undef NG_SPR_AA_OFF

endmodule : ng_sprite_tb
`default_nettype wire
