// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for the 32X's Gate 3: the whole s32x, a 4 MiB cartridge, and the Saturn's
//  model of the PS DDR behind the SDRAM port at the latency measured on the ZedBoard. It
//  runs sw/s32x_gate3.s and sw/s32x_gate3_sh2.c, whose comments list what they test. With
//  WAITS = 1 (s32x_gate3w_tb) the cartridge answers after random delays and the DDR varies.
//  Named checks:
//    g3_program   the cartridge reaches its end, tests in order, no failure reported
//    g3_fifo      the SH-2s read from the FIFO the words the 68000 put there, in order
//    g3_cart      every word an SH-2 reads from the cartridge, and none with RV = 1
//    g3_time      without waits: an SH-2's word takes 8 to 17 of its clocks while the two
//                 sides compete, and the 68000 side waits 0 to 5 clocks (the manual, 3.4)
//    g3_ddr       no AXI error, no request the PS would refuse
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_gate3_tb
#(  parameter bit    WAITS = 1'b0,
    parameter string NAME  = "s32x_gate3_tb"
);

    localparam int BENCH_TEST = 'hBFFFF0, BENCH_FAIL = 'hBFFFF4;
    localparam int LAST_TEST  = 10;
    localparam int MAX_CLOCKS = 60000000;
    localparam int ROM_WORDS  = 1 << 21;
    localparam logic [31:0] DDR_BASE = 32'h0180_0000;

    logic clk = 1'b0, rst_n = 1'b0;
    always #9.312 clk = ~clk;                   // 53.693175 MHz

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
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
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_reset_btn ( 1'b0 ),
        .i_rom_wr ( 1'b0 ), .i_rom_adr ( 11'd0 ), .i_rom_dat ( 16'd0 ),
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
        for (int i = 0; i < ROM_WORDS; i++) m_rom[i] = 16'(i * 7) ^ 16'(i >> 13);
        $readmemh("sw/out/s32x_gate3.hex", m_rom);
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
    always @(posedge clk) begin : PORT
        int a, d;
        a = int'({dut.u_md.o_mon_adr, 1'b0});
        d = int'(dut.u_md.o_mon_dat);
        wr_q <= mon_wr;
        if (rst_n && mon_wr && !wr_q) begin
            if (a == BENCH_TEST) begin
                check(d == test_id + 1, "g3_program", $sformatf("test %0d after test %0d", d, test_id));
                $display("[%s]   test %0d at clock %0d", NAME, d, clocks);
                test_id = d;
            end
            if (a == BENCH_FAIL)
                $fatal(1, "[%s] FAIL g3_program: the program reports %0h in test %0d (results %h %h, done %h %h, command %h %h; SH-2 PCs %h %h)",
                       NAME, d, test_id, dut.u_sys.r_comm[6], dut.u_sys.r_comm[7], dut.u_sys.r_comm[4], dut.u_sys.r_comm[5],
                       dut.u_sys.r_comm[0], dut.u_sys.r_comm[1], pc[0], pc[1]);
        end
    end : PORT

    //-----------------------------------------------------------------------------------
    // The FIFO, from the 68000's bus to the SH-2s' reads; the SH-2s' cartridge reads
    //-----------------------------------------------------------------------------------
    logic [15:0] q_fifo [$];
    logic        fifo_q = 0;
    int          n_cart = 0, n_put = 0, n_got = 0, n_instr [2], n_by [2];
    wire         fifo_wr = mon_wr && ({dut.u_md.o_mon_adr, 1'b0} == 24'hA15112);
    always @(posedge clk) begin : WATCH
        if (rst_n) begin
            fifo_q <= fifo_wr;                  // The write goes in when the 68000's cycle starts
            if (fifo_wr && !fifo_q && dut.u_sys.u_dreq.o_68s && !dut.u_sys.u_dreq.o_full) begin
                q_fifo.push_back(dut.u_md.o_mon_dat);
                n_put++;
            end
            if (dut.u_sys.i_m_wr && dut.u_sys.i_m_adr == 6'h03 && !dut.u_sys.i_m_dat[2]) q_fifo.delete();
            if (dut.u_sys.i_s_rd && dut.u_sys.i_s_adr == 7'h09 && q_fifo.size() > 0) begin
                check(dut.u_sys.u_dreq.o_fifo === q_fifo[0], "g3_fifo",
                      $sformatf("word %0d: %h, want %h", n_got, dut.u_sys.u_dreq.o_fifo, q_fifo[0]));
                void'(q_fifo.pop_front());
                n_got++;
                n_by[dut.u_sys.i_s_cpu]++;
            end
            if (dut.u_cart.o_s_ready && !dut.u_cart.i_s_we) begin
                n_cart++;
                check(dut.u_cart.o_s_dat === m_rom[dut.u_cart.i_s_adr], "g3_cart",
                      $sformatf("%06h: %h, want %h", {dut.u_cart.i_s_adr, 1'b0}, dut.u_cart.o_s_dat, m_rom[dut.u_cart.i_s_adr]));
            end
            for (int c = 0; c < 2; c++) if (retire[c]) n_instr[c]++;
        end
    end : WATCH

    //-----------------------------------------------------------------------------------
    // Times at the cartridge, while the other side is there too and RV = 0. An SH-2's word:
    // its SH-2 clocks counted here, the request's own two with the first. The Mega Drive's: md takes the
    // word 8 clocks after the address, so each 7 clocks begun after that are a wait.
    //-----------------------------------------------------------------------------------
    int   s_cnt = 2, s_min = 1000, s_max = 0, s_n = 0, s_sum = 0;
    logic s_met = 0, s_rv = 0;
    int   m_cnt = 0, m_max = 0, m_n = 0, m_late = 0;
    logic m_met = 0, m_done = 0, m_rd_q = 0;
    logic [21:1] m_adr_q = 0;
    always @(posedge clk) begin : TIMES
        if (!dut.u_sh2.c_dreq) begin s_cnt = 2; s_met = 0; s_rv = 0; end
        else begin
            if (dut.u_cart.i_m_rd && dut.u_cart.i_s_req) s_met = 1;
            if (dut.u_cart.i_rv) s_rv = 1;
            if (dut.u_sh2.c_end) begin          // A word ends
                if (s_met && !s_rv) begin
                    s_n++; s_sum += s_cnt;
                    if (s_cnt < s_min) s_min = s_cnt;
                    if (s_cnt > s_max) s_max = s_cnt;
                end
                s_cnt = 0; s_met = 0; s_rv = 0;
            end
            if (dut.c_ce) s_cnt++;
        end
        if (!dut.u_cart.i_m_rd || !m_rd_q || dut.u_cart.i_m_adr != m_adr_q) begin m_cnt = 0; m_done = 0; m_met = 0; end
        if (dut.u_cart.i_m_rd && !m_done) begin
            m_cnt++;
            if (dut.u_cart.i_s_req) m_met = 1;
            if (dut.u_cart.o_m_ready && m_cnt >= 3) begin
                m_done = 1;
                if (m_met) begin
                    m_n++;
                    if (m_cnt > 8) m_late++;
                    if (m_cnt > m_max) m_max = m_cnt;
                end
            end
        end
        m_rd_q  = dut.u_cart.i_m_rd;
        m_adr_q = dut.u_cart.i_m_adr;
    end : TIMES

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : MAIN
        repeat (20) @(negedge clk);
        rst_n = 1;
        while (test_id < LAST_TEST && clocks < MAX_CLOCKS && !halted) begin
            @(negedge clk);
            clocks++;
        end
        check(test_id == LAST_TEST, "g3_program", $sformatf("stopped in test %0d%s", test_id, halted ? ", the 68000 halted" : ""));
        $display("[%s] check g3_program: test %0d after %0d clocks; SH-2 instructions %0d and %0d", NAME, test_id, clocks,
                 n_instr[0], n_instr[1]);
        $display("[%s] check g3_fifo: %0d words written, %0d read, %0d and %0d by each SH-2", NAME, n_put, n_got, n_by[0], n_by[1]);
        check(n_got > 70000 && n_by[0] > 5000 && n_by[1] > 5000, "g3_fifo", "too few words");
        $display("[%s] check g3_cart: %0d words read by the SH-2s, %0d of them in competition", NAME, n_cart, s_n);
        check(s_n > 10000 && m_n > 10000, "g3_cart", "too little competition");
        $display("[%s] check g3_time: in competition an SH-2's word took %0d to %0d of its clocks, mean %0d; %0d Mega Drive reads, the longest %0d clocks, %0d with a wait",
                 NAME, s_min, s_max, s_n == 0 ? 0 : s_sum / s_n, m_n, m_max, m_late);
        check(s_min >= 8, "g3_time", "an SH-2's word is too fast");
        if (!WAITS) begin
            check(s_max <= 17, "g3_time", "an SH-2's word is too slow");
            check(m_max <= 8 + 5 * 7, "g3_time", "the Mega Drive waits too long");
        end
        check(!ddr_err && u_ddr.n_bad == 0 && u_ddr.n_proto == 0, "g3_ddr", "an AXI error");
        if (failures != 0) $fatal(1, "[%s] FAIL: %0d check(s) failed", NAME, failures);
        $display("[%s] PASS: g3_program, g3_fifo, g3_cart, g3_time, g3_ddr", NAME);
        $finish;
    end : MAIN

    wire unused = &{1'b0, cart_wr, cart_be, cart_wdat, aden, pc[0], pc[1]};

endmodule : s32x_gate3_tb
`default_nettype wire
