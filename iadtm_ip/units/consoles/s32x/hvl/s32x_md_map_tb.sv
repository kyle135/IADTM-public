// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for s32x_md_map: the adapter's 68000-side map alone, driven
//  as md drives it (which of its ports a cycle is on comes from md's own decode) and
//  compared with s32x_map_ref.svh. Named checks:
//    map_sweep    reads and writes at both sides of every 64 KiB page and every region
//                 edge, under all 16 settings of ADEN, RV and the bank: the cartridge's
//                 read, write and address, the device selects, their address, the data
//                 that comes back, and that the enables follow ADEN
//    map_ready    each access waits for its own ready input and no other
//    map_vector   all 64 vectors; writes reach the H-interrupt's alone, by byte; reset
//                 restores it
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_md_map_tb;

    `include "s32x_map_ref.svh"

    logic        clk = 1'b0, rst_n = 1'b0;
    logic        aden = 0, rv = 0;
    logic [ 1:0] bank = 0, be = 2'b11;
    logic [23:1] adr = 0;
    logic [15:0] wdat = 0;
    logic        cart_rd = 0, cart_wr = 0, exp_rd = 0, exp_wr = 0;
    logic [15:0] cart_dat, time_dat, exp_dat;
    logic        cart_ready, mem_en, reg_en, exp_ready;
    logic        rom_rd, rom_wr, rom_ready = 1, dev_ready = 1;
    logic [21:1] rom_adr;
    logic        sys_sel, vdp_sel, pal_sel, fb_sel, fb_over, dev_rd, dev_wr;
    logic [16:1] dev_adr;

    always #9.312 clk = ~clk;

    s32x_md_map dut (
        .i_clk        ( clk        ), .i_rst_n      ( rst_n      ),
        .i_vec_wr     ( 1'b0       ), .i_vec_adr    ( 7'd0       ), .i_vec_dat  ( 16'h0000 ),
        .i_aden       ( aden       ), .i_rv         ( rv         ), .i_bank     ( bank     ),
        .i_adr        ( adr        ), .i_be         ( be         ), .i_dat      ( wdat     ),
        .i_cart_rd    ( cart_rd    ), .i_cart_wr    ( cart_wr    ),
        .o_cart_dat   ( cart_dat   ), .o_cart_ready ( cart_ready ), .o_time_dat ( time_dat ),
        .o_exp_mem_en ( mem_en     ), .o_exp_reg_en ( reg_en     ),
        .i_exp_rd     ( exp_rd     ), .i_exp_wr     ( exp_wr     ),
        .o_exp_dat    ( exp_dat    ), .o_exp_ready  ( exp_ready  ),
        .o_rom_rd     ( rom_rd     ), .o_rom_wr     ( rom_wr     ), .o_rom_adr  ( rom_adr  ),
        .i_rom_dat    ( 16'h1000 ^ rom_adr[16:1] ), .i_rom_ready ( rom_ready ),
        .o_sys_sel    ( sys_sel    ), .o_vdp_sel    ( vdp_sel    ), .o_pal_sel  ( pal_sel  ),
        .o_fb_sel     ( fb_sel     ), .o_fb_over    ( fb_over    ),
        .o_dev_rd     ( dev_rd     ), .o_dev_wr     ( dev_wr     ), .o_dev_adr  ( dev_adr  ),
        .i_dev_dat    ( 16'h8421 ^ dev_adr ), .i_dev_ready ( dev_ready )
    );

    int          failures = 0, n_acc = 0;
    int          n_kind [NKIND];
    logic [31:0] hint = 32'h008802A2;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[s32x_md_map_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // One access at byte address a, held for a clock.
    task automatic access(input int a, input bit rd, input string name);
        s32x_t       e;
        bit          on_cart, on_exp, on_time, rom, dev, waits;
        logic [15:0] got, want;
        string       w;
        e = ref_s32x(a, aden, rv, int'(bank));
        on_cart = (a < 'h400000);
        on_exp  = (aden && a >= 'h800000 && a < 'hA00000) || (a >= 'hA15100 && a < 'hA15400);
        on_time = (a >= 'hA13000 && a < 'hA13100);
        rom = is_rom(e.kind);
        dev = is_dev(e.kind);
        w = $sformatf("$%06h %s ADEN %0d RV %0d bank %0d (%s)", a, rd ? "read" : "write", aden, rv,
                      bank, KNAME[e.kind]);
        @(negedge clk);
        adr = 23'(a >> 1);
        cart_rd = on_cart && rd; cart_wr = on_cart && !rd;
        exp_rd  = on_exp && rd;  exp_wr  = on_exp && !rd;
        #1;
        check(mem_en == aden && reg_en, name, {w, ": port enables"});
        check(rom_rd == (rom && rd) && rom_wr == (rom && !rd), name,
              $sformatf("%s: cartridge read %0d write %0d", w, rom_rd, rom_wr));
        if (rom) check(int'({rom_adr, 1'b0}) == e.off, name,
                       $sformatf("%s: cartridge $%06h, want $%06h", w, {rom_adr, 1'b0}, e.off));
        check(dev_rd == (dev && rd) && dev_wr == (dev && !rd), name,
              $sformatf("%s: device read %0d write %0d", w, dev_rd, dev_wr));
        if (dev) begin
            check({sys_sel, vdp_sel, pal_sel, fb_sel} == {e.kind == K_SYS, e.kind == K_VDPR,
                  e.kind == K_PAL, e.kind == K_FB || e.kind == K_OVER}, name, {w, ": device select"});
            if (fb_sel) check(fb_over == (e.kind == K_OVER) && int'({dev_adr, 1'b0}) == e.off, name,
                              {w, ": frame buffer address"});
            else        check(int'({dev_adr, 1'b0}) % (pal_sel ? 512 : 128) == e.off, name,
                              {w, ": register address"});
        end
        if (rd && (on_cart || on_exp || on_time)) begin
            got = on_cart ? cart_dat : on_exp ? exp_dat : time_dat;
            want = rom                ? 16'h1000 ^ 16'(e.off / 2) :
                   dev                ? 16'h8421 ^ 16'((a % 'h20000) / 2) :
                   (e.kind == K_VEC)  ? ref_vector(e.off, hint) :
                   (e.kind == K_MARS) ? (e.off == 0 ? 16'h4D41 : 16'h5253) : 16'hFFFF;
            check(got == want, name, $sformatf("%s: %h, want %h", w, got, want));
        end
        // Ready: a cartridge read waits for the cartridge, a device access for the device.
        if (on_cart || on_exp) begin
            for (int r = 0; r < 4; r++) begin
                {rom_ready, dev_ready} = 2'(r);
                #0.1;
                waits = (rom && rd && !rom_ready) || (dev && !dev_ready);
                check((on_cart ? cart_ready : exp_ready) == !waits || (on_cart && !rd), "map_ready",
                      $sformatf("%s: ready %0d, cartridge %0d device %0d", w,
                                on_cart ? cart_ready : exp_ready, rom_ready, dev_ready));
            end
        end
        n_acc++;
        n_kind[e.kind]++;
        @(posedge clk);
        #1 {cart_rd, cart_wr, exp_rd, exp_wr} = '0;
    endtask

    int edges [28] = '{'h000000, 'h0000FE, 'h000100, 'h1FFFFE, 'h200000, 'h3FFFFE, 'h83FFFE, 'h840000,
                       'h85FFFE, 'h860000, 'h87FFFE, 'h880000, 'h8FFFFE, 'h900000, 'h97FFFE, 'h980000,
                       'h9FFFFE, 'hA13000, 'hA130EA, 'hA130EC, 'hA130EE, 'hA130F0, 'hA15100, 'hA1517E,
                       'hA15180, 'hA151FE, 'hA15200, 'hA153FE};

    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1;
        for (int s = 0; s < 16; s++) begin
            {aden, rv, bank} = 4'(s);
            for (int p = 0; p < 'hA0; p++) begin
                access(p << 16 | 'h0200, 1, "map_sweep");
                access(p << 16 | 'hFFFE, 0, "map_sweep");
            end
            foreach (edges[i]) begin
                access(edges[i], 1, "map_sweep");
                if (edges[i] >= 'h100) access(edges[i], 0, "map_sweep");
            end
        end
        for (int k = 1; k < NKIND; k++)
            check(n_kind[k] > 0, "map_sweep", {KNAME[k], " not reached"});
        $display("[s32x_md_map_tb] check map_sweep, map_ready done: %0d accesses", n_acc);

        aden = 1; rv = 0;
        for (int o = 0; o < 'h100; o += 2) access(o, 1, "map_vector");
        for (int b = 0; b < 4; b++)                     // Every word, each byte lane pattern
            for (int o = 0; o < 'h100; o += 2) begin
                be = 2'(b); wdat = 16'(o * 'h1357 + b * 'h2468 + 'h0B0B);
                access(o, 0, "map_vector");
                if (o == 'h70) hint[31:16] = {b[1] ? wdat[15:8] : hint[31:24], b[0] ? wdat[7:0] : hint[23:16]};
                if (o == 'h72) hint[15:0]  = {b[1] ? wdat[15:8] : hint[15:8],  b[0] ? wdat[7:0] : hint[7:0]};
                access(o, 1, "map_vector");
            end
        for (int o = 0; o < 'h100; o += 2) access(o, 1, "map_vector");
        aden = 0; be = 2'b11;                           // Not the vector ROM now
        access('h70, 0, "map_vector");
        aden = 1;
        access('h70, 1, "map_vector");
        @(negedge clk) rst_n = 0;
        @(negedge clk) rst_n = 1;
        hint = 32'h008802A2;
        access('h70, 1, "map_vector");
        access('h72, 1, "map_vector");
        $display("[s32x_md_map_tb] check map_vector done");

        if (failures != 0) $fatal(1, "[s32x_md_map_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_md_map_tb] PASS: map_sweep, map_ready, map_vector (%0d accesses)", n_acc);
        $finish;
    end

endmodule : s32x_md_map_tb
`default_nettype wire
