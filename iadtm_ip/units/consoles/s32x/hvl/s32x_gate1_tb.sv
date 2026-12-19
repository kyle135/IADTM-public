// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for the 32X's Gate 1: md, s32x_md_map on its ports, a cartridge with
//  64 KiB of RAM at $200000, and stand-ins for the registers, palette and frame buffer
//  (memories; the settings are $A15100 D0, $A15104 D1-D0 and $A15106 D0). The 68000 runs
//  sw/s32x_gate1.s twice: with nothing waiting, then with the cartridge and the stand-ins
//  ready after random delays. A monitor compares every 68000-bus cycle and every DMA read
//  with s32x_map_ref.svh and the memories. Named checks:
//    g1_program   the program reaches its end in both runs, tests in order, no failure
//                 reported
//    g1_bus       every cycle of the 68000 and the Z80: the data of a read, and the one
//                 write pulse of a write, at the right memory and address, or none
//    g1_dma       every word the Mega Drive VDP reads
//    g1_cover     each new region read by each of the three masters, and written by the
//                 68000 and the Z80 where it can be; all four banks
//    g1_wait      nothing waits in the first run; every region does in the second
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_gate1_tb;

    `include "s32x_map_ref.svh"

    localparam int BENCH_TEST = 'hBFFFF0;
    localparam int BENCH_FAIL = 'hBFFFF4;
    localparam int LAST_TEST  = 11;
    localparam int MAX_CLOCKS = 12000000;       // A run
    localparam int ROM_WORDS  = 1 << 21;
    localparam int RAM_LO = 'h200000, RAM_HI = 'h210000;    // The cartridge's RAM, bytes
    localparam int M_68K = 0, M_Z80 = 1, M_DMA = 2;
    localparam string MNAME [3] = '{"68000", "Z80", "DMA"};

    logic        clk = 1'b0, rst_n = 1'b0;
    always #9.312 clk = ~clk;                   // 53.693175 MHz

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        ce_68k, as_n, rd_wr_n, uds_n, lds_n, halted;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] dat;
    logic        cart_rd, cart_wr, cart_ready, exp_mem_en, exp_reg_en, exp_rd, exp_wr, exp_ready;
    logic [15:0] cart_dat, time_dat, exp_dat, wdat;
    logic [23:1] exp_adr;
    logic [ 1:0] be;
    logic        rom_rd, rom_wr, rom_ready, sys_sel, vdp_sel, pal_sel, fb_sel, fb_over;
    logic        dev_rd, dev_wr, dev_ready;
    logic [21:1] rom_adr;
    logic [16:1] dev_adr;
    logic [15:0] rom_dat, dev_dat;
    logic        aden, rv;
    logic [ 1:0] bank;

    /* verilator lint_off PINCONNECTEMPTY */
    md dut (
        .i_clk         ( clk        ), .i_rst_n       ( rst_n     ),
        .o_ce_68k      ( ce_68k     ), .o_ce_fm       (           ),
        .o_ce_z80      (            ), .o_ce_psg      (           ),
        .o_cart_rd     ( cart_rd    ), .o_cart_wr     ( cart_wr   ),
        .o_cart_adr    (            ), .i_cart_dat    ( cart_dat  ),
        .i_cart_ready  ( cart_ready ),
        .o_dev_sel     (            ), .o_dev_rd      (           ), .o_dev_wr (        ),
        .o_dev_adr     (            ), .o_dev_be      ( be        ), .o_dev_dat ( wdat  ),
        .i_dev_ready   ( 1'b1       ), .i_time_dat    ( time_dat  ),
        .i_exp_mem_en  ( exp_mem_en ), .i_exp_reg_en  ( exp_reg_en ),
        .o_exp_rd      ( exp_rd     ), .o_exp_wr      ( exp_wr    ), .o_exp_adr ( exp_adr ),
        .i_exp_dat     ( exp_dat    ), .i_exp_ready   ( exp_ready ), .o_bd ( ),
        .o_pix_ce      (            ), .o_hsync_n     (           ), .o_vsync_n (       ),
        .o_de          (            ), .o_h40         (           ),
        .o_r           (            ), .o_g           (           ), .o_b       (       ),
        .o_psg_wr      (            ), .o_psg_dat     (           ),
        .o_snd_tick    (            ), .o_snd_l       (           ), .o_snd_r   (       ),
        .i_pad1_type   ( 2'd0       ), .i_pad1        ( 12'h000   ),
        .i_pad2_type   ( 2'd0       ), .i_pad2        ( 12'h000   ), .i_th ( 3'b111     ),
        .o_mon_as_n    ( as_n       ), .o_mon_rd_wr_n ( rd_wr_n   ),
        .o_mon_uds_n   ( uds_n      ), .o_mon_lds_n   ( lds_n     ),
        .o_mon_adr     ( adr        ), .o_mon_fc      ( fc        ), .o_mon_dat ( dat   ),
        .o_mon_dtack_n (            ), .o_mon_region  (           ), .o_mon_ipl_n (     ),
        .o_halted      ( halted     )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    s32x_md_map u_map (
        .i_clk        ( clk        ), .i_rst_n      ( rst_n      ),
        .i_vec_wr     ( 1'b0       ), .i_vec_adr    ( 7'd0       ), .i_vec_dat  ( 16'h0000 ),
        .i_aden       ( aden       ), .i_rv         ( rv         ), .i_bank     ( bank     ),
        .i_adr        ( exp_adr    ), .i_be         ( be         ), .i_dat      ( wdat     ),
        .i_cart_rd    ( cart_rd    ), .i_cart_wr    ( cart_wr    ),
        .o_cart_dat   ( cart_dat   ), .o_cart_ready ( cart_ready ), .o_time_dat ( time_dat ),
        .o_exp_mem_en ( exp_mem_en ), .o_exp_reg_en ( exp_reg_en ),
        .i_exp_rd     ( exp_rd     ), .i_exp_wr     ( exp_wr     ),
        .o_exp_dat    ( exp_dat    ), .o_exp_ready  ( exp_ready  ),
        .o_rom_rd     ( rom_rd     ), .o_rom_wr     ( rom_wr     ), .o_rom_adr  ( rom_adr  ),
        .i_rom_dat    ( rom_dat    ), .i_rom_ready  ( rom_ready  ),
        .o_sys_sel    ( sys_sel    ), .o_vdp_sel    ( vdp_sel    ), .o_pal_sel  ( pal_sel  ),
        .o_fb_sel     ( fb_sel     ), .o_fb_over    ( fb_over    ),
        .o_dev_rd     ( dev_rd     ), .o_dev_wr     ( dev_wr     ), .o_dev_adr  ( dev_adr  ),
        .i_dev_dat    ( dev_dat    ), .i_dev_ready  ( dev_ready  )
    );

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int failures = 0, test_id = 0, run_no = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[s32x_gate1_tb] FAIL %s: %s (t=%0t, run %0d, test %0d)",
                                        name, msg, $time, run_no, test_id);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The cartridge and the stand-ins: registered reads
    //-----------------------------------------------------------------------------------
    logic [15:0] m_rom [0:ROM_WORDS-1];
    logic [15:0] m_sys [0:63], m_vdp [0:63], m_pal [0:255], m_fb [0:65535];

    initial begin : LOAD
        for (int i = 0; i < ROM_WORDS; i++) m_rom[i] = 16'(i) ^ 16'(((i >> 16) & 31) << 11);
        $readmemh("sw/out/s32x_gate1.hex", m_rom);
    end : LOAD

    function automatic logic [15:0] merge(input logic [15:0] o, input logic [15:0] n, input logic [1:0] e);
        return {e[1] ? n[15:8] : o[15:8], e[0] ? n[7:0] : o[7:0]};
    endfunction

    assign aden = m_sys[0][0];
    assign bank = m_sys[2][1:0];
    assign rv   = m_sys[3][0];

    always @(posedge clk) begin : MEMORIES
        rom_dat <= m_rom[rom_adr];
        dev_dat <= sys_sel ? m_sys[dev_adr[6:1]] : vdp_sel ? m_vdp[dev_adr[6:1]] :
                   pal_sel ? m_pal[dev_adr[8:1]] : m_fb[dev_adr];
        if (rom_wr && {rom_adr, 1'b0} >= RAM_LO && {rom_adr, 1'b0} < RAM_HI)
            m_rom[rom_adr] <= merge(m_rom[rom_adr], wdat, be);
        if (!rst_n)
            for (int i = 0; i < 64; i++) m_sys[i] <= 16'h0000;
        else if (dev_wr && sys_sel) m_sys[dev_adr[6:1]] <= merge(m_sys[dev_adr[6:1]], wdat, be);
        if (dev_wr && vdp_sel) m_vdp[dev_adr[6:1]] <= merge(m_vdp[dev_adr[6:1]], wdat, be);
        if (dev_wr && pal_sel) m_pal[dev_adr[8:1]] <= merge(m_pal[dev_adr[8:1]], wdat, be);
        // The overwrite image takes no zero byte.
        if (dev_wr && fb_sel)
            m_fb[dev_adr] <= merge(m_fb[dev_adr], wdat,
                                   be & ~(fb_over ? {wdat[15:8] == 8'h00, wdat[7:0] == 8'h00} : 2'b00));
    end : MEMORIES

    // Ready: in run 2 a read's word comes 1 to 24 clocks after its address, and a write can
    // be taken on random clocks only.
    int          rom_cnt = 0, rom_dly = 0, dev_cnt = 0, dev_dly = 0;
    logic        rom_q = 0, dev_q = 0, wr_ok = 1;
    logic [21:1] rom_aq;
    logic [16:1] dev_aq;
    always @(posedge clk) begin : DELAYS
        rom_q  <= rom_rd;  rom_aq <= rom_adr;
        dev_q  <= dev_rd;  dev_aq <= dev_adr;
        // One assignment each: Questa 2021.1 lost the second of two to rom_cnt.
        rom_cnt <= (!rom_q || rom_aq != rom_adr) ? 0 : rom_cnt + 1;
        dev_cnt <= (!dev_q || dev_aq != dev_adr) ? 0 : dev_cnt + 1;
        if (!rom_q || rom_aq != rom_adr) rom_dly <= $urandom_range(0, 23);
        if (!dev_q || dev_aq != dev_adr) dev_dly <= $urandom_range(0, 23);
        wr_ok <= ($urandom_range(0, 15) == 0);
    end : DELAYS
    assign rom_ready = (run_no != 2) || (rom_rd && rom_q && rom_aq == rom_adr && rom_cnt >= rom_dly);
    assign dev_ready = (run_no != 2) || (dev_rd ? (dev_q && dev_aq == dev_adr && dev_cnt >= dev_dly) : wr_ok);

    //-----------------------------------------------------------------------------------
    // The monitor's view of the memories
    //-----------------------------------------------------------------------------------
    logic [31:0] hint = 32'h008802A2;
    int          cov [NKIND][3][2];             // kind, master, write
    int          n_bank [4];
    int          n_waited [NKIND];
    int          n_cyc = 0, n_dma = 0;

    function automatic logic [15:0] ref_read(input s32x_t e);
        case (e.kind)
            K_CART, K_LOW, K_FIX, K_BANK: return m_rom[e.off >> 1];
            K_VEC:         return ref_vector(e.off, hint);
            K_MARS:        return e.off == 0 ? 16'h4D41 : 16'h5253;
            K_FB, K_OVER:  return m_fb[e.off >> 1];
            K_SYS:         return m_sys[e.off >> 1];
            K_VDPR:        return m_vdp[e.off >> 1];
            K_PAL:         return m_pal[e.off >> 1];
            default:       return 16'hFFFF;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // 68000-bus cycles, the 68000's and the Z80's
    //-----------------------------------------------------------------------------------
    int          len = 0, c_adr, c_master, n_rom_wr = 0, n_dev_wr = 0, wr_at = 0;
    bit          c_rd;
    logic [ 2:0] c_fc;
    logic [ 1:0] c_be;
    logic [15:0] c_dat, c_want;
    s32x_t       c_ref;

    always @(posedge clk) begin : MONITOR
        if (!rst_n) begin
            len = 0; n_rom_wr = 0; n_dev_wr = 0;
            hint = 32'h008802A2;
        end
        else begin
            if (rom_wr) begin n_rom_wr++; wr_at = int'({rom_adr, 1'b0}); end
            if (dev_wr) begin
                n_dev_wr++;
                wr_at = fb_sel ? int'({dev_adr, 1'b0}) : pal_sel ? int'({dev_adr[8:1], 1'b0}) :
                                                                 int'({dev_adr[6:1], 1'b0});
            end
            if (!as_n && ce_68k) begin
                if (len == 0) begin
                    c_adr = int'({adr, 1'b0}); c_fc = fc; c_be = 2'b00;
                    c_master = dut.w_m_own ? M_Z80 : M_68K;
                    c_ref = ref_s32x(c_adr, aden, rv, int'(bank));
                end
                c_rd = rd_wr_n;
                c_dat = dat;
                c_be |= {!uds_n, !lds_n};
                if (c_rd) c_want = ref_read(c_ref);
                len++;
            end
            else if (as_n && len > 0 && ce_68k) begin
                if (c_fc != 3'b111) end_cycle();
                len = 0; n_rom_wr = 0; n_dev_wr = 0;
            end
        end
    end : MONITOR

    task automatic end_cycle;
        string w;
        w = $sformatf("%s %s $%06h (%s)", MNAME[c_master], c_rd ? "read" : "write", c_adr, KNAME[c_ref.kind]);
        if (!c_rd && c_adr == BENCH_TEST) begin
            check(int'(c_dat) == test_id + 1, "g1_program", $sformatf("test %0d after test %0d", c_dat, test_id));
            test_id = int'(c_dat);
        end
        if (!c_rd && c_adr == BENCH_FAIL)
            $fatal(1, "[s32x_gate1_tb] FAIL g1_program: the program reports %0h in test %0d, run %0d",
                   c_dat, test_id, run_no);
        n_cyc++;
        if (c_rd) begin
            if (c_ref.kind != K_MD)
                check(((c_dat ^ c_want) & {{8{c_be[1]}}, {8{c_be[0]}}}) == 0, "g1_bus",
                      $sformatf("%s: %h, want %h", w, c_dat, c_want));
            check(n_rom_wr + n_dev_wr == 0, "g1_bus", {w, ": a write pulse"});
        end
        else begin
            check(n_rom_wr == (is_rom(c_ref.kind) ? 1 : 0) && n_dev_wr == (is_dev(c_ref.kind) ? 1 : 0), "g1_bus",
                  $sformatf("%s: %0d cartridge and %0d device write pulses", w, n_rom_wr, n_dev_wr));
            if (n_rom_wr + n_dev_wr == 1)
                check(wr_at == c_ref.off, "g1_bus", $sformatf("%s: at $%06h, want $%06h", w, wr_at, c_ref.off));
            if (c_ref.kind == K_VEC && c_ref.off == 'h70) hint[31:16] = merge(hint[31:16], c_dat, c_be);
            if (c_ref.kind == K_VEC && c_ref.off == 'h72) hint[15:0]  = merge(hint[15:0],  c_dat, c_be);
        end
        cov[c_ref.kind][c_master][c_rd ? 0 : 1]++;
        if (c_ref.kind == K_BANK) n_bank[c_ref.off >> 20]++;
        // /AS is low for 5 bus states in a cycle with no wait (S2-S6).
        if (c_ref.kind != K_MD && len > 5) begin
            n_waited[c_ref.kind]++;
            check(run_no == 2 || c_master == M_Z80, "g1_wait", $sformatf("%s: %0d states", w, len));
        end
    endtask

    //-----------------------------------------------------------------------------------
    // DMA reads: the word on the bus when the VDP ends the read
    //-----------------------------------------------------------------------------------
    logic        d_rd = 0;
    logic [23:1] d_adr;
    logic [15:0] d_dat;
    always @(posedge clk) begin : DMA
        if (rst_n && d_rd && !dut.w_dma_rd) begin
            s32x_t e;
            e = ref_s32x(int'({d_adr, 1'b0}), aden, rv, int'(bank));
            n_dma++;
            cov[e.kind][M_DMA][0]++;
            if (e.kind != K_MD)
                check(d_dat == ref_read(e), "g1_dma", $sformatf("$%06h (%s): %h, want %h", {d_adr, 1'b0},
                                                                KNAME[e.kind], d_dat, ref_read(e)));
        end
        d_rd  <= dut.w_dma_rd;
        d_adr <= dut.w_dma_adr;
        d_dat <= dut.w_dma_dat;
    end : DMA

    //-----------------------------------------------------------------------------------
    // The two runs
    //-----------------------------------------------------------------------------------
    initial begin : MAIN
        int clocks;
        for (int r = 1; r <= 2; r++) begin
            rst_n = 0;
            repeat (20) @(negedge clk);
            run_no = r;
            test_id = 0;
            rst_n = 1;
            clocks = 0;
            while (test_id < LAST_TEST && clocks < MAX_CLOCKS && !halted) begin
                @(negedge clk);
                clocks++;
            end
            check(test_id == LAST_TEST, "g1_program", $sformatf("run %0d stopped in test %0d%s", r, test_id,
                                                                halted ? ", the 68000 halted" : ""));
            $display("[s32x_gate1_tb] check g1_program: run %0d ended in test %0d after %0d clocks", r, test_id, clocks);
        end
        $display("[s32x_gate1_tb] check g1_bus: %0d cycles; g1_dma: %0d words", n_cyc, n_dma);
        for (int k = 1; k < NKIND; k++) begin
            $display("[s32x_gate1_tb]   %-31s 68000 %6d/%4d  Z80 %5d/%3d  DMA %4d  waited %5d", KNAME[k],
                     cov[k][0][0], cov[k][0][1], cov[k][1][0], cov[k][1][1], cov[k][2][0], n_waited[k]);
            check(cov[k][M_68K][0] > 0, "g1_cover", {KNAME[k], " not read by the 68000"});
            if (k == K_CART || k == K_ROFF) continue;   // ADEN = 0: the Mega Drive's own benches
            check(cov[k][M_Z80][0] > 0, "g1_cover", {KNAME[k], " not read by the Z80"});
            // The VDP's DMA does not read /TIME ($A130EC), on the Mega Drive either.
            check(cov[k][M_DMA][0] > 0 || k == K_MARS, "g1_cover", {KNAME[k], " not read by DMA"});
            check(cov[k][M_68K][1] > 0 || k == K_MARS, "g1_cover", {KNAME[k], " not written by the 68000"});
            if (is_dev(k) || k == K_BANK)
                check(cov[k][M_Z80][1] > 0, "g1_cover", {KNAME[k], " not written by the Z80"});
            if (is_dev(k) || is_rom(k))
                check(n_waited[k] > 0, "g1_wait", {KNAME[k], " never waited"});
        end
        for (int b = 0; b < 4; b++) check(n_bank[b] > 0, "g1_cover", $sformatf("bank %0d not used", b));
        if (failures != 0) $fatal(1, "[s32x_gate1_tb] FAIL: %0d check(s) failed", failures);
        $display("[s32x_gate1_tb] PASS: g1_program, g1_bus, g1_dma, g1_cover, g1_wait");
        $finish;
    end : MAIN

endmodule : s32x_gate1_tb
`default_nettype wire
