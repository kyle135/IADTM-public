// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for the 32X's Gate 2: the whole s32x, a cartridge, and the Saturn's model
//  of the PS DDR behind the SDRAM port at the latency measured on the ZedBoard (14 clocks
//  to the first beat, 8 for a write). It runs sw/s32x_gate2.s and sw/s32x_gate2_sh2.c,
//  whose comments list what they test. With WAITS = 1 (s32x_gate2w_tb) the cartridge
//  answers after random delays, the DDR varies by up to 13 clocks (the board's worst), and
//  the three boot ROMs are first overwritten and then loaded through i_rom_wr.
//  Named checks:
//    g2_program   the cartridge reaches its end, tests in order, no failure reported
//    g2_irq       each SH-2 cleared each of the five interrupts, as the registers see it
//    g2_boot      at "M_OK" the DDR holds the program from the cartridge, and zeros after it
//    g2_cart      every word an SH-2 reads from the cartridge
//    g2_time      no SH-2 cycle is shorter than the manual's, and without waits the
//                 shortest is the manual's
//    g2_ddr       no AXI error, no request the PS would refuse
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_gate2_tb
#(  parameter bit    WAITS = 1'b0,
    parameter string NAME  = "s32x_gate2_tb"
);
    `include "s32x_map_ref.svh"
    `include "s32x_boot_rom.svh"

    localparam int BENCH_TEST = 'hBFFFF0, BENCH_BTN = 'hBFFFF2, BENCH_FAIL = 'hBFFFF4;
    localparam int LAST_TEST  = 14;
    localparam int MAX_CLOCKS = 16000000;
    localparam int ROM_WORDS  = 1 << 21;
    localparam int IMAGE      = 'h1800;         // sh2_image in the cartridge
    localparam logic [31:0] DDR_BASE = 32'h0180_0000;

    logic clk = 1'b0, rst_n = 1'b0, btn = 1'b0;
    always #9.312 clk = ~clk;                   // 53.693175 MHz

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    logic        rom_wr = 0;
    logic [11:1] rom_adr = 0;
    logic [15:0] rom_dat = 0;
    logic        cart_rd, cart_wr, cart_ready, ddr_err, aden, halted;
    logic [21:1] cart_adr;
    logic [ 1:0] cart_be, retire;
    logic [15:0] cart_wdat, cart_dat;
    logic [31:0] pc [2];
    logic [31:0] araddr, awaddr;
    logic [ 3:0] arlen;
    logic        arvalid, arready, rvalid, rready, rlast, awvalid, awready, wvalid, wready, bvalid, bready;
    logic [63:0] rdata, wdata;
    logic [ 7:0] wstrb;
    logic [ 1:0] rresp, bresp;

    /* verilator lint_off PINCONNECTEMPTY */
    s32x #( .SDRAM_BASE ( DDR_BASE ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_reset_btn ( btn ),
        .i_rom_wr ( rom_wr ), .i_rom_adr ( rom_adr ), .i_rom_dat ( rom_dat ),
        .i_cart_n ( 1'b0 ), .o_cart_rd ( cart_rd ), .o_cart_wr ( cart_wr ), .o_cart_adr ( cart_adr ),
        .o_cart_be ( cart_be ), .o_cart_dat ( cart_wdat ), .i_cart_dat ( cart_dat ), .i_cart_ready ( cart_ready ),
        .o_time_wr ( ), .o_time_adr ( ), .o_time_be ( ), .o_time_dat ( ),
        .i_ddr_rst_n ( rst_n ), .o_ddr_err ( ddr_err ),
        .o_araddr ( araddr ), .o_arvalid ( arvalid ), .i_arready ( arready ), .o_arlen ( arlen ),
        .i_rdata ( rdata ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wstrb ( wstrb ), .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ),
        .o_pix_ce ( ), .o_hsync_n ( ), .o_vsync_n ( ), .o_de ( ), .o_h40 ( ), .o_r ( ), .o_g ( ), .o_b ( ),
        .o_snd_tick ( ), .o_snd_l ( ), .o_snd_r ( ),
        .i_pad1_type ( 2'd0 ), .i_pad1 ( 12'h000 ), .i_pad2_type ( 2'd0 ), .i_pad2 ( 12'h000 ), .i_th ( 3'b111 ),
        .o_aden ( aden ), .o_sh2_retire ( retire ), .o_sh2_pc ( pc ), .o_halted ( halted )
    );

    ss_axi_ddr_model #( .BASE ( DDR_BASE ), .BYTES ( 1 << 18 ), .RLAT ( 14 ), .RGAP ( 1 ), .WLAT ( 8 ),
                        .JITTER ( WAITS ? 13 : 0 ) ) u_ddr (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_araddr ( araddr ), .i_arid ( 6'd0 ), .i_arlen ( arlen ), .i_arsize ( 2'b11 ), .i_arburst ( 2'b01 ),
        .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( 6'd0 ), .i_awlen ( 4'd0 ), .i_awsize ( 2'b11 ), .i_awburst ( 2'b01 ),
        .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( 6'd0 ), .i_wstrb ( wstrb ), .i_wlast ( 1'b1 ), .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ) );
    /* verilator lint_on PINCONNECTEMPTY */

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int failures = 0, test_id = 0, clocks = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[%s] FAIL %s: %s (t=%0t, test %0d)", NAME, name, msg, $time, test_id);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The cartridge: a registered read; with WAITS, 1 to 24 clocks after its address, and
    // wrong data until then
    //-----------------------------------------------------------------------------------
    logic [15:0] m_rom [0:ROM_WORDS-1];
    initial begin : LOAD
        for (int i = 0; i < ROM_WORDS; i++) m_rom[i] = 16'(i * 7);
        $readmemh("sw/out/s32x_gate2.hex", m_rom);
    end : LOAD

    logic [15:0] rom_dat_q;
    logic        rom_q = 0;
    logic [21:1] rom_aq = 0;
    int          rom_cnt = 0, rom_dly = 0;
    always @(posedge clk) begin : CARTRIDGE
        rom_dat_q <= m_rom[cart_adr];
        rom_q    <= cart_rd;
        rom_aq   <= cart_adr;
        rom_cnt  <= (!rom_q || rom_aq != cart_adr) ? 0 : rom_cnt + 1;
        if (!rom_q || rom_aq != cart_adr) rom_dly <= $urandom_range(0, 23);
    end : CARTRIDGE
    assign cart_ready = !WAITS || (cart_rd && rom_q && rom_aq == cart_adr && rom_cnt >= rom_dly);
    assign cart_dat   = cart_ready ? rom_dat_q : ~rom_dat_q;

    //-----------------------------------------------------------------------------------
    // The 68000's bench port, read off its bus
    //-----------------------------------------------------------------------------------
    logic        wr_q = 0;
    wire         mon_wr = !dut.u_md.o_mon_as_n && !dut.u_md.o_mon_rd_wr_n && !dut.u_md.o_mon_lds_n;
    int          btn_left = 0;
    always @(posedge clk) begin : PORT
        int a, d;
        a = int'({dut.u_md.o_mon_adr, 1'b0});
        d = int'(dut.u_md.o_mon_dat);
        wr_q <= mon_wr;
        if (rst_n && mon_wr && !wr_q) begin
            if (a == BENCH_TEST) begin
                check(d == test_id + 1, "g2_program", $sformatf("test %0d after test %0d", d, test_id));
                $display("[%s]   test %0d at clock %0d", NAME, d, clocks);
                test_id = d;
            end
            if (a == BENCH_FAIL)
                $fatal(1, "[%s] FAIL g2_program: the program reports %0h in test %0d (results %h %h, done %h %h, command %h %h; SH-2 PCs %h %h)",
                       NAME, d, test_id, dut.u_sys.r_comm[6], dut.u_sys.r_comm[7], dut.u_sys.r_comm[4], dut.u_sys.r_comm[5],
                       dut.u_sys.r_comm[0], dut.u_sys.r_comm[1], pc[0], pc[1]);
            if (a == BENCH_BTN) btn_left = 3000;
        end
        if (btn_left > 0) btn_left--;
        btn <= (btn_left > 0) || (dut.i_rom_wr);
    end : PORT

    //-----------------------------------------------------------------------------------
    // Interrupts cleared, the SH-2s' cartridge reads, the boot
    //-----------------------------------------------------------------------------------
    int  n_clr [2][5];                          // VRES, V, H, CMD, PWM
    int  n_cart = 0, n_boots = 0, n_instr [2];
    int  res_at = 0;
    logic res_q = 0;
    always @(posedge clk) begin : WATCH
        if (rst_n) begin
            if (dut.u_sys.i_s_wr && dut.u_sys.i_s_adr >= 7'h0A && dut.u_sys.i_s_adr <= 7'h0E)
                n_clr[dut.u_sys.i_s_cpu][int'(dut.u_sys.i_s_adr) - 'h0A]++;
            if (dut.u_cart.o_s_ready && !dut.u_cart.i_s_we) begin
                n_cart++;
                check(dut.u_cart.o_s_dat === m_rom[dut.u_cart.i_s_adr], "g2_cart",
                      $sformatf("%06h: %h, want %h", {dut.u_cart.i_s_adr, 1'b0}, dut.u_cart.o_s_dat, m_rom[dut.u_cart.i_s_adr]));
                check(!dut.u_cart.i_rv, "g2_cart", "a read with RV = 1");
            end
            for (int c = 0; c < 2; c++) if (retire[c]) n_instr[c]++;
            res_q <= dut.u_sys.o_res_n;
            if (dut.u_sys.o_res_n && !res_q) res_at = clocks;
            if (dut.u_sys.i_s_wr && dut.u_sys.i_s_adr == 7'h11 && !dut.u_sys.i_s_cpu &&
                {dut.u_sys.r_comm[0], dut.u_sys.i_s_dat} == "M_OK") begin
                n_boots++;
                $display("[%s]   boot %0d: \"M_OK\" %0d clocks (%0d us) after RES", NAME, n_boots, clocks - res_at,
                         (clocks - res_at) / 54);
                check_boot();
            end
        end
    end : WATCH

    task automatic check_boot;                  // The write buffer has had time to empty
        int len;
        len = int'({m_rom['h1EE], m_rom['h1EF]});
        for (int i = 0; i < (1 << 18); i += 2) begin
            logic [15:0] want;
            want = (i < len) ? m_rom[(IMAGE + i) / 2] : 16'h0000;
            if ({u_ddr.mem[i], u_ddr.mem[i + 1]} !== want) begin
                check(0, "g2_boot", $sformatf("SDRAM %05h: %h%h, want %h", i, u_ddr.mem[i], u_ddr.mem[i + 1], want));
                return;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Clocks of the SH-2s' cycles, from the enabled clock that sets the request to the one
    // that takes the answer; line fills counted whole
    //-----------------------------------------------------------------------------------
    localparam int NT = 8;
    localparam string TNAME [NT] = '{"boot ROM line", "register word", "register longword",
                                     "cartridge word", "cartridge line", "SDRAM read", "SDRAM longword write",
                                     "SDRAM word write"};
    localparam int TWANT [NT] = '{24, 3, 6, 8, 64, 12, 4, 2};
    int t_min [NT], t_sum [NT], t_n [NT], t_cnt [2], t_beat [2];
    initial for (int k = 0; k < NT; k++) t_min[k] = 1000;

    always @(posedge clk) begin : TIMES
        if (dut.c_ce) for (int c = 0; c < 2; c++) begin
            int k;
            logic [3:0] be;
            bit         one;
            if (!dut.u_sh2.c_m_req[c]) begin t_cnt[c] = 0; t_beat[c] = 0; end
            else begin
                t_cnt[c]++;
                if (dut.u_sh2.c_ready[c]) begin
                    t_beat[c]++;
                    if (!dut.u_sh2.c_burst[c] || t_beat[c] == 4) begin
                        be = dut.u_sh2.c_be[c];
                        one = (be[3:2] == 0) || (be[1:0] == 0);
                        k = -1;
                        case (dut.u_sh2.c_adr[c][26:25])
                            2'b00: if (dut.u_sh2.c_adr[c][14]) k = one ? 1 : 2;
                                   else if (dut.u_sh2.c_burst[c]) k = 0;
                            2'b01: if (dut.u_sh2.c_burst[c]) k = 4; else if (one) k = 3;
                            2'b11: k = !dut.u_sh2.c_we[c] ? 5 : one ? 7 : 6;
                            default: ;
                        endcase
                        if (k >= 0) begin
                            t_n[k]++;
                            t_sum[k] += t_cnt[c];
                            if (t_cnt[c] < t_min[k]) t_min[k] = t_cnt[c];
                        end
                        t_cnt[c] = 0;
                        t_beat[c] = 0;
                    end
                end
            end
        end
    end : TIMES

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    task automatic put_rom(input int a, input logic [15:0] d);
        @(posedge clk); #1 rom_wr = 1; rom_adr = 11'(a >> 1); rom_dat = d;
    endtask

    initial begin : MAIN
        repeat (20) @(negedge clk);
        if (WAITS) rom_wr = 1;                  // The button from the first clock on
        repeat (3) @(negedge clk);
        rst_n = 1;
        if (WAITS) begin
            for (int a = 0; a < 'hD00; a += 2) put_rom(a, 16'hDEAD);
            @(posedge clk); @(negedge clk);     // Ours are gone, so the program runs on these:
            for (int i = 0; i < 2048; i++) if (i < 1536)
                check(dut.u_sh2.m_boot[i] == 16'hDEAD, "g2_load", $sformatf("SH-2 boot ROM word %0d", i));
            for (int i = 0; i < 128; i++)
                check(dut.u_map.m_vec[i] == 16'hDEAD, "g2_load", $sformatf("vector ROM word %0d", i));
            for (int i = 0; i < 1024; i++)
                put_rom(2 * i, i < BOOT_M_WORDS ? BOOT_M[16*(BOOT_M_WORDS - 1 - i) +: 16] : 16'h0000);
            for (int i = 0; i < 512; i++)
                put_rom('h800 + 2 * i, i < BOOT_S_WORDS ? BOOT_S[16*(BOOT_S_WORDS - 1 - i) +: 16] : 16'h0000);
            for (int i = 0; i < 128; i++) put_rom('hC00 + 2 * i, ref_vector(2 * i, 32'h008802A2));
            @(posedge clk); #1 rom_wr = 0;
        end
        while (test_id < LAST_TEST && clocks < MAX_CLOCKS && !halted) begin
            @(negedge clk);
            clocks++;
        end
        check(test_id == LAST_TEST, "g2_program", $sformatf("stopped in test %0d%s", test_id, halted ? ", the 68000 halted" : ""));
        $display("[%s] check g2_program: test %0d after %0d clocks; SH-2 instructions %0d and %0d", NAME, test_id, clocks,
                 n_instr[0], n_instr[1]);
        for (int c = 0; c < 2; c++) begin
            $display("[%s] check g2_irq: SH-2 %0d cleared VRES %0d, V %0d, H %0d, CMD %0d, PWM %0d", NAME, c,
                     n_clr[c][0], n_clr[c][1], n_clr[c][2], n_clr[c][3], n_clr[c][4]);
            for (int k = 0; k < 5; k++) check(n_clr[c][k] > 0, "g2_irq", $sformatf("SH-2 %0d never cleared interrupt %0d", c, k));
            check(n_clr[c][0] == 1, "g2_irq", "VRES not once");
        end
        check(n_boots == 2, "g2_boot", $sformatf("%0d boots", n_boots));
        check(n_cart > 10000, "g2_cart", "too few reads");
        for (int k = 0; k < NT; k++) begin
            $display("[%s]   %-21s %7d cycles, shortest %3d, mean %3d, manual %2d SH-2 clocks", NAME, TNAME[k], t_n[k],
                     t_min[k], t_n[k] == 0 ? 0 : t_sum[k] / t_n[k], TWANT[k]);
            check(t_n[k] > 0, "g2_time", {TNAME[k], ": none"});
            check(t_min[k] >= TWANT[k], "g2_time", {TNAME[k], ": too fast"});
            if (!WAITS) check(t_min[k] == TWANT[k], "g2_time", {TNAME[k], ": never at the manual's time"});
        end
        check(!ddr_err && u_ddr.n_bad == 0 && u_ddr.n_proto == 0, "g2_ddr", "an AXI error");
        if (failures != 0) $fatal(1, "[%s] FAIL: %0d check(s) failed", NAME, failures);
        $display("[%s] PASS: g2_program, g2_irq, g2_boot, g2_cart, g2_time, g2_ddr%s", NAME, WAITS ? ", g2_load" : "");
        $finish;
    end : MAIN

    wire unused = &{1'b0, cart_wr, cart_be, cart_wdat, aden, pc[0], pc[1]};

endmodule : s32x_gate2_tb
`default_nettype wire
