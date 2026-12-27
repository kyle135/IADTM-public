//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp2_mem_tb.sv
//  Module:      ss_vdp2_mem_tb
//  Description:
//      VDP2's VRAM and colour RAM from the B-bus (Gate 5 step 2, doc/SS_GATE5.md), on
//      ss_vdp2 with its own display timing. Random reads and writes of every size, in
//      and out of the picture, under random screen modes, cycle patterns, bank splits
//      and planes, against:
//        vdp2_data   a copy of both memories kept by the bench: every read, then a sweep
//                    of every longword at the end
//        vdp2_slots  the bench's own list, worked out dot by dot from the manual's
//                    rules (3.3, 4.1, 4.5, table 5.2), of when each half of VRAM may be
//                    used: no word is moved outside it or twice in a dot, and none
//                    waits through a dot it could have had
//        vdp2_wbuf   a write never waits while the two-word buffer has room
//        vdp2_cram   colour RAM never waits, in or out of the picture; mode 0's copy
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_vdp2_mem_tb;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int errors = 0;
    task automatic fail(input string what);
        errors++;
        if (errors < 20) $display("FAIL %s (time %0t, line %0d dot %0d)", what, $time, line, dot);
    endtask

    // The dot clock: every 8 clocks, or 4 to 12 at random
    logic ce_dot = 1'b0, jitter = 1'b0;
    int   to_dot = 8;
    always @(posedge clk) begin
        ce_dot <= (to_dot == 1);
        to_dot <= (to_dot == 1) ? (jitter ? $urandom_range(4, 12) : 8) : to_dot - 1;
    end

    logic        req = 1'b0, we = 1'b0, ready;
    logic [1:0]  sel = '0;
    logic [18:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;

    /* verilator lint_off PINCONNECTEMPTY */
    ss_vdp2 dut (
        .i_clk(clk), .i_ce_dot(ce_dot), .i_rst_n(rst_n),
        .i_b_req(req), .i_b_sel(sel), .i_b_ofs(ofs), .i_b_we(we), .i_b_be(be),
        .i_b_wdat(wdat), .o_b_ready(ready), .o_b_rdat(rdat),
        .o_spr_load(), .o_spr_turn(), .o_spr_beg(), .o_spr_stp(), .o_spr_line(), .o_spr_half(), .o_spr_x(), .o_spr_fine(), .i_spr_dat(16'd0), .i_spr_b8(1'b0),
        .o_vblank_in(), .o_vblank_out(), .o_hblank_in(), .o_vblank(), .o_hres352(),
        .o_pix_ce(), .o_r(), .o_g(), .o_b(), .o_hs(), .o_vs(), .o_de());
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // The screen position, counted here from reset
    //-----------------------------------------------------------------------------------
    int dot = 0, line = 0;
    logic [15:0] tvmd = '0, ramctl = '0, bgon = '0, chctla = '0, zmctl = '0;
    logic [3:0]  cyc [4][8];                    // [bank][slot]

    always @(posedge clk) if (rst_n && ce_dot) begin
        if (dot >= (tvmd[0] ? 454 : 426)) begin
            dot  <= 0;
            line <= (line >= 262) ? 0 : line + 1;
        end else dot <= dot + 1;
    end

    // May the B-bus use half h (0 VRAM-A, 1 VRAM-B) in this dot?
    function automatic logic shown(input int n);
        int c0, c1;
        c0 = int'(chctla[6:4]); c1 = int'(chctla[13:12]);
        if (!bgon[n]) return 1'b0;
        case (n)
            0: return c0 <= 4;
            1: return !(bgon[0] && c0 == 4);
            2: return !(bgon[0] && c0 <= 4 && (c0 >= 2 || zmctl[1] || (zmctl[0] && c0 == 1)));
            default:
                return !(bgon[0] && c0 == 4) &&
                       !(shown(1) && (c1 >= 2 || zmctl[9] || (zmctl[8] && c1 == 1)));
        endcase
    endfunction

    function automatic logic cpu_cmd(input logic [3:0] c);
        if (c == 4'hE) return 1'b1;
        if (c < 4'd8) return !shown(int'(c) % 4);
        return 1'b0;
    endfunction

    function automatic logic allowed(input int h, output logic open);
        int total, act, vact, slot;
        logic pic;
        total = tvmd[0] ? 455 : 427;
        act   = tvmd[0] ? 352 : 320;
        vact  = (tvmd[5:4] == 2'd1) ? 240 : 224;
        pic   = 1'b0;
        slot  = 0;
        if (dot < act && line < vact) begin pic = 1'b1; slot = dot % 8; end
        if (dot >= total - 24 && (line + 1) % 263 < vact) begin
            pic = 1'b1; slot = (dot - (total - 24)) % 8;
        end
        open = !tvmd[15] || !pic;
        if (open) return 1'b1;
        if (!ramctl[8 + h]) return cpu_cmd(cyc[2*h][slot]) || cyc[2*h][slot] == 4'hF;
        return cpu_cmd(cyc[2*h][slot]) && cpu_cmd(cyc[2*h + 1][slot]);
    endfunction

    // Every word the device moves, and every word that waits
    // The half of each word still to move, in the order the bench asked for them
    int   halves [$];
    int   n_slot = 0, n_open = 0, n_held = 0, moved = 0;
    logic waiting = 1'b0, half_w = 1'b0;        // a word was there at the dot's 1st clock
    logic first = 1'b1;
    always @(posedge clk) if (rst_n) begin
        automatic logic open, ok, busy;
        automatic int m;
        busy = dut.u_mem.w_wr_op || dut.u_mem.w_rd_op;
        if (busy && halves.size() == 0) fail("vdp2_slots: a word nobody asked for");
        ok   = allowed(halves.size() != 0 ? halves[0] : 0, open);
        m    = first ? 0 : moved;
        if (first) begin waiting = busy; half_w = halves.size() != 0 && halves[0] == 1; end
        if (dut.u_mem.w_go) begin
            if (!ok) fail("vdp2_slots: a word moved outside its slot");
            if (!open && m != 0) fail("vdp2_slots: two words in one dot");
            if (open) n_open++; else n_slot++;
            m++;
            if (halves.size() != 0) void'(halves.pop_front());
        end else if (busy && open) fail("vdp2_slots: a word waited outside the picture");
        else if (busy) n_held++;
        if (ce_dot && waiting && m == 0) begin
            void'(allowed(int'(half_w), open));
            if (allowed(int'(half_w), open)) fail("vdp2_slots: a word waited through its slot");
        end
        moved <= m;
        first <= ce_dot;
    end

    //-----------------------------------------------------------------------------------
    // The bus
    //-----------------------------------------------------------------------------------
    logic [7:0] vram [524288];
    logic [7:0] cram [4096];
    int         took;                           // clocks of the last cycle

    task automatic cycle(input logic [1:0] s, input logic [18:0] a, input logic w,
                         input logic [3:0] b, input logic [31:0] d, output logic [31:0] q);
        if (s == 2'd0) repeat ((int'(|b[3:2]) + int'(|b[1:0]))) halves.push_back(int'(a[18]));
        req <= 1'b1; sel <= s; ofs <= a; we <= w; be <= b; wdat <= d;
        took = 0;
        do begin @(posedge clk); took++; end while (!ready && took < 3_000_000);
        if (!ready) begin fail("no answer"); $fatal(1, "ss_vdp2_mem_tb: hung"); end
        q = rdat;
        req <= 1'b0;
        @(posedge clk);
    endtask

    task automatic reg16(input logic [8:0] a, input logic [15:0] d);
        logic [31:0] q;
        cycle(2'd2, {10'd0, a}, 1'b1, a[1] ? 4'b0011 : 4'b1100, {d, d}, q);
    endtask

    task automatic drain();                     // until no write waits
        while (dut.u_mem.r_n != 0) @(posedge clk);
        repeat (6) @(posedge clk);
    endtask

    int n_rd = 0, n_wr = 0, n_crd = 0, n_cwr = 0, n_long = 0;
    task automatic access(input logic c, input logic [18:0] a, input logic w, input logic [3:0] b,
                          input logic [31:0] d);
        logic [31:0] q, want;
        int waiting_words;
        waiting_words = int'(dut.u_mem.r_n);
        cycle({1'b0, c}, a, w, b, d, q);
        for (int k = 0; k < 4; k++) begin
            automatic logic [18:0] at = {a[18:2], 2'(k)};
            if (w && b[3-k]) begin
                if (c) begin
                    cram[at[11:0]] = d[31-8*k -: 8];
                    if (ramctl[13:12] == 0 && !at[11]) cram[at[11:0] + 12'h800] = d[31-8*k -: 8];
                end else vram[at] = d[31-8*k -: 8];
            end
            want[31-8*k -: 8] = c ? cram[at[11:0]] : vram[at];
        end
        if (!w) for (int k = 0; k < 4; k++)
            if (b[k] && q[8*k +: 8] !== want[8*k +: 8])
                fail($sformatf("%s: read %05x be %b got %08x want %08x",
                               c ? "vdp2_cram" : "vdp2_data", a, b, q, want));
        if (c && took > 5) fail($sformatf("vdp2_cram: %0d clocks", took));
        if (!c && w && waiting_words + int'(|b[3:2]) + int'(|b[1:0]) <= 2 && took > 2)
            fail($sformatf("vdp2_wbuf: a write with room took %0d clocks", took));
        if (!c && took > 100) n_long++;
        case ({c, w}) 2'b00: n_rd++; 2'b01: n_wr++; 2'b10: n_crd++; default: n_cwr++; endcase
    endtask

    function automatic logic [3:0] size();
        case ($urandom_range(0, 7))
            0: return 4'b1000; 1: return 4'b0100; 2: return 4'b0010; 3: return 4'b0001;
            4: return 4'b1100; 5: return 4'b0011; default: return 4'b1111;
        endcase
    endfunction

    task automatic configure(input int k);
        logic [15:0] mode;
        drain();
        reg16(9'h000, 16'h0000); tvmd = 16'h0000;
        jitter = k[0];
        ramctl = {2'b00, 2'($urandom_range(0, 2)), 2'b00, 2'($urandom), 8'h00};
        // every limit on which planes are shown together, all four switched on; then
        // any planes
        bgon = (k < 12) ? 16'h000F : {12'h0, 4'($urandom)};
        case (k % 12)
            0:  begin chctla = 16'h0000; zmctl = 16'h0000; end
            1:  begin chctla = 16'h0040; zmctl = 16'h0000; end  // NBG0 16.77 M: 1-3 off
            2:  begin chctla = 16'h0000; zmctl = 16'h0200; end  // NBG1 to 1/4: 3 off
            3:  begin chctla = 16'h0050; zmctl = 16'h0000; end  // NBG0 prohibited
            4:  begin chctla = 16'h0020; zmctl = 16'h0000; end  // NBG0 2048: 2 off
            5:  begin chctla = 16'h3000; zmctl = 16'h0000; end  // NBG1 32768: 3 off
            6:  begin chctla = 16'h1010; zmctl = 16'h0000; end  // 256 colours: all shown
            7:  begin chctla = 16'h0010; zmctl = 16'h0001; end  // NBG0 256 to 1/2: 2 off
            8:  begin chctla = 16'h1000; zmctl = 16'h0100; end  // NBG1 256 to 1/2: 3 off
            9:  begin chctla = 16'h0000; zmctl = 16'h0101; end  // 16 to 1/2: all shown
            10: begin chctla = 16'h0000; zmctl = 16'h0002; end  // NBG0 to 1/4: 2 off
            default: begin
                chctla = {2'b00, 2'($urandom), 5'd0, 3'($urandom_range(0, 5)), 4'd0};
                zmctl  = {6'd0, 2'($urandom), 6'd0, 2'($urandom)};
            end
        endcase
        for (int b = 0; b < 4; b++) for (int t = 0; t < 8; t++)
            case ($urandom_range(0, 5))
                0, 1:    cyc[b][t] = 4'hE;
                2:       cyc[b][t] = 4'hF;
                3:       cyc[b][t] = 4'($urandom);
                default: cyc[b][t] = 4'($urandom_range(0, 7));
            endcase
        if (k % 5 == 4) for (int t = 0; t < 8; t++) cyc[2][t] = 4'h8;   // VRAM-B never
        for (int b = 0; b < 4; b++) begin
            reg16(9'h010 + 9'(4*b), {cyc[b][0], cyc[b][1], cyc[b][2], cyc[b][3]});
            reg16(9'h012 + 9'(4*b), {cyc[b][4], cyc[b][5], cyc[b][6], cyc[b][7]});
        end
        reg16(9'h00E, ramctl); reg16(9'h020, bgon);
        reg16(9'h028, chctla); reg16(9'h098, zmctl);
        // the mode changes outside a line's end, where the two counts could differ
        while (dot > 300) @(posedge clk);
        mode = {10'd0, 2'($urandom_range(0, 1)), 3'b000, 1'(k >> 1)};
        reg16(9'h000, mode); tvmd = mode;
        for (int n = line; n == line; ) @(posedge clk);     // the line's reads are set at
        for (int n = line; n == line; ) @(posedge clk);     // its start
        while (dot > 300) @(posedge clk);
        reg16(9'h000, {1'b1, mode[14:0]}); tvmd = {1'b1, mode[14:0]};
    endtask

    int frames = 24;
    logic [31:0] q;
    initial begin
        void'($value$plusargs("CONFIGS=%d", frames));
        for (int k = 0; k < 524288; k++) vram[k] = '0;
        for (int k = 0; k < 4096; k++) cram[k] = '0;
        for (int b = 0; b < 4; b++) for (int t = 0; t < 8; t++) cyc[b][t] = '0;
        repeat (8) @(posedge clk);
        @(negedge clk) rst_n = 1'b1;
        while (line == 0) @(posedge clk);       // the first line after reset is not fetched
        for (int k = 0; k < frames; k++) begin
            configure(k);
            for (int n = 0; n < 1500; n++) begin
                automatic logic        c = ($urandom_range(0, 9) == 0);
                automatic logic [18:0] a = 19'($urandom);
                if ($urandom_range(0, 1) == 0) a = {a[18:17], 12'h3A5, a[4:0]};  // collisions
                access(c, c ? {7'd0, a[11:0]} : a, 1'($urandom), size(), $urandom);
                if ($urandom_range(0, 3) == 0) repeat ($urandom_range(1, 60)) @(posedge clk);
                if (n % 500 == 499)             // on to another part of the frame
                    repeat ($urandom_range(10_000, 90_000)) @(posedge clk);
            end
        end
        drain();
        reg16(9'h000, 16'h0000); tvmd = 16'h0000;
        for (int a = 0; a < 524288; a += 4) access(1'b0, 19'(a), 1'b0, 4'b1111, '0);
        for (int a = 0; a < 4096; a += 4) access(1'b1, 19'(a), 1'b0, 4'b1111, '0);
        $display("check vdp2_data: %0d reads and %0d writes of VRAM, every longword swept", n_rd, n_wr);
        $display("check vdp2_slots: %0d words in CPU slots, %0d outside the picture, %0d clocks held, %0d cycles over 100 clocks",
                 n_slot, n_open, n_held, n_long);
        $display("check vdp2_cram: %0d reads, %0d writes", n_crd, n_cwr);
        if (n_slot < 5000 || n_held < 10000 || n_long < 100) fail("too little of it was in the picture");
        if (errors != 0) $fatal(1, "ss_vdp2_mem_tb: %0d failures", errors);
        $display("ss_vdp2_mem_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
