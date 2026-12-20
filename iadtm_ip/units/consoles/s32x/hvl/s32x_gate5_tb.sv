// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for the 32X's Gate 5: the whole s32x, a cartridge, and the Saturn's model
//  of the PS DDR behind the SDRAM port at the latency measured on the ZedBoard. It runs
//  sw/s32x_gate5.s and sw/s32x_gate5_sh2.c, whose comments list what they draw and play.
//  The reference here makes both machines' pictures from their formulas and mixes them by
//  the manual's rule; it reads no memory of the design. With WAITS = 1 (s32x_gate5w_tb)
//  the cartridge answers after random delays and the DDR varies. Named checks:
//    g5_program   the cartridge reaches its end, tests in order, no failure reported
//    g5_picture   every pixel that s32x gives out, 320 or 256 a line, in whole frames of
//                 each screen; all eight cases of backdrop, through bit and PRI
//    g5_pwm       every pulse width, in order, one in each 1,046 SH-2 clocks, on the right
//                 side and at the right height
//    g5_mix       every sound sample: md's plus the PWM's average
//    g5_ddr       no AXI error, no request the PS would refuse
//    g5_sci       the SH-2s' serial link moves only in test 10, both TxD lines; SCK
//                 rises 512 times, 8 for each byte of the clocked part (64 bytes)
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_gate5_tb
#(  parameter bit    WAITS = 1'b0,
    parameter string NAME  = "s32x_gate5_tb"
);

    localparam int BENCH_TEST = 'hBFFFF0, BENCH_FAIL = 'hBFFFF4, BENCH_SHOW = 'hBFFFF8;
    localparam int LAST_TEST  = 11, SCREENS = 5;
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
    logic        pix, de, h40, vsync_n, snd_tick;
    logic [ 4:0] r, g, b;
    logic signed [15:0] snd_l, snd_r;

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
        .o_pix_ce ( pix ), .o_hsync_n ( ), .o_vsync_n ( vsync_n ), .o_de ( de ), .o_h40 ( h40 ),
        .o_r ( r ), .o_g ( g ), .o_b ( b ),
        .o_snd_tick ( snd_tick ), .o_snd_l ( snd_l ), .o_snd_r ( snd_r ),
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
        for (int i = 0; i < ROM_WORDS; i++) m_rom[i] = 16'hFFFF;
        $readmemh("sw/out/s32x_gate5.hex", m_rom);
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
    // The reference: the two pictures, and the mix
    //-----------------------------------------------------------------------------------
    int show_id = 0;
    function automatic bit [15:0] f_pal(input int set, input int i);
        return 16'(i * 'h0B25 + set * 'h1357) ^ {8'(i), 8'h00};
    endfunction
    function automatic int f_packed(input int x, input int y);
        return (3 * x + 7 * y + (x * y) / 32) % 256;
    endfunction
    function automatic bit [15:0] f_direct(input int x, input int y);
        return 16'(x * 'h0123 + y * 'h2F1B) ^ 16'(x * 128);
    endfunction

    function automatic int f_tile(input int t, input int x, input int y);
        return ((x + y + t) % 4 == 0) ? 0 : ((x ^ y) + t) % 16;
    endfunction
    function automatic int f_md(input int x, input int y);      // Its colour number; 0 backdrop
        int c;
        if (x >= 100 && x < 132 && y >= 60 && y < 92) begin     // The sprite's tiles go down first
            c = f_tile(8 + ((x - 100) / 8) * 4 + (y - 60) / 8, (x - 100) % 8, (y - 60) % 8);
            if (c != 0) return 32 + c;
        end
        c = f_tile((3 * (x / 8) + y / 8) % 32, x % 8, y % 8);
        if (c != 0) return ((y / 8) % 4) * 16 + c;
        c = f_tile((x / 8 + 2 * (y / 8)) % 16 + 16, x % 8, y % 8);
        if (c != 0) return 48 + c;
        return 0;
    endfunction
    function automatic bit [14:0] f_colour(input int i);        // {R, G, B}, 5 bits each
        int v;
        bit [2:0] cr, cg, cb;
        v = i * 'h135 + 'h222;
        cr = 3'(v >> 1); cg = 3'(v >> 5); cb = 3'(v >> 9);
        return {cr, 1'b0, cr[2], cg, 1'b0, cg[2], cb, 1'b0, cb[2]};
    endfunction

    int n_case [8];
    task automatic want(input int id, input int x, input int y, output bit [14:0] rgb);
        int        m;
        bit        pri, mars;
        bit [15:0] d;
        // At 256 pixels a 32X dot ends in pixel (8 x + 7) / 10
        case (id)
            3:       m = f_md((8 * x + 7) / 10, y);
            4:       m = 0;
            default: m = f_md(x, y);
        endcase
        case (id)
            2:       d = f_direct(x, (y < 204) ? y : 407 - y);
            default: d = f_pal(1, f_packed(x, y));
        endcase
        pri = (y >= 112) && (id != 4);
        mars = 0;
        if (id >= 2 && id <= 4) begin
            if (m == 0)    mars = 1;            // Nothing of the Mega Drive there
            else if (!pri) mars = d[15];        // It is in front, but for these dots
            else           mars = !d[15];       // The 32X is
            n_case[{m == 0, pri, d[15]}]++;
        end
        rgb = mars ? {d[4:0], d[9:5], d[14:10]} : f_colour(m);
    endtask

    int x = 0, y = -1, id = 0, n_frames [SCREENS + 1], n_pix = 0, wide;
    bit whole = 0, de_q = 0, vs_q = 1, top = 0;
    always @(posedge clk) begin : PICTURE
        bit [14:0] w;
        if (rst_n) begin
            if (!vsync_n && vs_q) top = 1;
            if (de && !de_q) begin
                x = 0;
                if (top) begin y = 0; top = 0; whole = (show_id != 0); id = show_id; end
                else y++;
            end
            if (show_id == 0 || show_id != id) begin whole = 0; id = 0; end
            wide = (id == 5) ? 256 : 320;
            if (de && pix && id != 0) begin
                want(id, x, y, w);
                n_pix++;
                check({r, g, b} === w, "g5_picture", $sformatf("screen %0d line %0d pixel %0d: %h, want %h", id, y, x, {r, g, b}, w));
                check(h40 == (id != 5), "g5_picture", "the line's width");
            end
            if (de && pix) x++;
            if (!de && de_q && id != 0) begin
                check(x == wide, "g5_picture", $sformatf("screen %0d line %0d has %0d pixels", id, y, x));
                if (y == 223 && whole) n_frames[id]++;
            end
            if (!de) check({r, g, b} === 15'd0, "g5_picture", "a colour outside the picture");
            de_q = de; vs_q = vsync_n;
        end
    end : PICTURE

    //-----------------------------------------------------------------------------------
    // The PWM: widths in order, their time and height, and the mix
    //-----------------------------------------------------------------------------------
    int     k = 0, n_ce = 0, since = 0, n_w [SCREENS * 2 + 1], n_smp = 0, n_hgt = 0, w_l = -1, w_r = -1;
    longint s_l = 0, s_r = 0, e_l = 0, e_r = 0;
    function automatic int height(input int w);
        return (w * 32768) / 1046 - 16384;
    endfunction
    function automatic int add(input longint sum, input int md);
        longint v;
        v = sum * 5721;
        v = (v >= 0) ? v / 4194304 : -((-v + 4194303) / 4194304);
        v += md;
        return (v > 32767) ? 32767 : (v < -32768) ? -32768 : int'(v);
    endfunction
    int q_test = 0, n_md = 0;
    logic signed [15:0] md_was = 0;
    always @(posedge clk) begin : SOUND
        int l, rr;
        if (rst_n) begin
            if (test_id != q_test) begin
                if (q_test >= 7 && q_test <= 9) check(k == 200, "g5_pwm", $sformatf("%0d pairs in test %0d", k, q_test));
                k = 0; q_test = test_id;
            end
            if (dut.c_ce) n_ce++;
            since++;
            if (dut.u_sys.u_pwm.c_pop) begin    // A cycle ends in this clock
                if (k > 0 && k < 200) check(n_ce == 1046, "g5_pwm", $sformatf("a cycle of %0d clocks", n_ce));
                n_ce = 0;
                if (dut.u_sys.u_pwm.r_num[0] != 0 || dut.u_sys.u_pwm.r_num[1] != 0) begin
                    since = 0;
                    l  = (37 * k) % 1040;       // One less than what is written
                    rr = (q_test == 9 && k % 2 == 1) ? l : (91 * k + 500) % 1040;
                    check(int'(dut.u_sys.u_pwm.r_fifo[0][0]) == l + 1 && int'(dut.u_sys.u_pwm.r_fifo[1][0]) == rr + 1 &&
                          dut.u_sys.u_pwm.r_num[0] != 0 && dut.u_sys.u_pwm.r_num[1] != 0, "g5_pwm",
                          $sformatf("pair %0d: %0d %0d, want %0d %0d", k, dut.u_sys.u_pwm.r_fifo[0][0], dut.u_sys.u_pwm.r_fifo[1][0], l + 1, rr + 1));
                    w_l = l; w_r = rr;
                    k++; n_w[q_test]++;
                end
                else if (k > 0) check(k == 200, "g5_pwm", $sformatf("nothing there after pair %0d", k));
            end
            if (since == 60 && w_l >= 0) begin
                n_hgt++;
                if (q_test == 9) check(int'(dut.c_pwm_l) == height(w_r) && int'(dut.c_pwm_r) == height(w_l), "g5_pwm", "a height, sides exchanged");
                else             check(int'(dut.c_pwm_l) == height(w_l) && int'(dut.c_pwm_r) == height(w_r), "g5_pwm", "a height");
            end
            if (snd_tick) begin
                n_smp++;
                check(int'(snd_l) == add(e_l, int'(dut.c_md_l)) && int'(snd_r) == add(e_r, int'(dut.c_md_r)), "g5_mix",
                      $sformatf("%0d %0d, want %0d %0d", snd_l, snd_r, add(e_l, int'(dut.c_md_l)), add(e_r, int'(dut.c_md_r))));
                if (dut.c_md_l != md_was) n_md++;
                md_was = dut.c_md_l;
            end
            if (dut.c_md_tick) begin e_l = s_l; e_r = s_r; s_l = 0; s_r = 0; end
            s_l += longint'(dut.c_pwm_l); s_r += longint'(dut.c_pwm_r);
        end
    end : SOUND

    //-----------------------------------------------------------------------------------
    // The serial link between the SH-2s
    //-----------------------------------------------------------------------------------
    int   n_txd [2] = '{0, 0}, n_sck = 0, n_link_out = 0;
    logic [1:0] txd_q = 2'b11;
    logic       sck_q = 1'b1;
    always @(posedge clk) begin : LINK
        if (rst_n) begin
            for (int c = 0; c < 2; c++)
                if (txd_q[c] && !dut.u_sh2.w_txd[c]) begin
                    if (test_id == 10) n_txd[c]++; else n_link_out++;
                end
            if (!sck_q && dut.u_sh2.w_sck) begin
                if (test_id == 10) n_sck++; else n_link_out++;
            end
            txd_q <= dut.u_sh2.w_txd;
            sck_q <= dut.u_sh2.w_sck;
        end
    end : LINK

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
                check(d == test_id + 1, "g5_program", $sformatf("test %0d after test %0d", d, test_id));
                $display("[%s]   test %0d at clock %0d", NAME, d, clocks);
                test_id = d;
            end
            if (a == BENCH_SHOW) show_id = d;
            if (a == BENCH_FAIL)
                $fatal(1, "[%s] FAIL g5_program: the program reports %0h in test %0d (results %h %h, done %h %h, command %h %h; SH-2 PCs %h %h)",
                       NAME, d, test_id, dut.u_sys.r_comm[6], dut.u_sys.r_comm[7], dut.u_sys.r_comm[4], dut.u_sys.r_comm[5],
                       dut.u_sys.r_comm[0], dut.u_sys.r_comm[1], pc[0], pc[1]);
        end
    end : PORT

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
        check(test_id == LAST_TEST, "g5_program", $sformatf("stopped in test %0d%s", test_id, halted ? ", the 68000 halted" : ""));
        $display("[%s] check g5_program: test %0d after %0d clocks", NAME, test_id, clocks);
        $write("[%s] check g5_picture: %0d pixels; whole frames of each screen:", NAME, n_pix);
        for (int i = 1; i <= SCREENS; i++) begin
            $write(" %0d", n_frames[i]);
            check(n_frames[i] > 0, "g5_picture", $sformatf("no whole frame of screen %0d", i));
        end
        $write("; dots in each case:");
        for (int i = 0; i < 8; i++) begin
            $write(" %0d", n_case[i]);
            check(n_case[i] > 1000, "g5_picture", $sformatf("case %0d hardly came", i));
        end
        $write("\n");
        $display("[%s] check g5_pwm: %0d, %0d and %0d pairs, %0d heights", NAME, n_w[7], n_w[8], n_w[9], n_hgt);
        check(n_w[7] == 200 && n_w[8] == 200 && n_w[9] == 200 && n_hgt == 600, "g5_pwm", "not all pairs came");
        $display("[%s] check g5_mix: %0d samples, the Mega Drive's changed %0d times", NAME, n_smp, n_md);
        check(n_smp > 5000 && n_md > 500, "g5_mix", "too few samples");
        check(!ddr_err && u_ddr.n_bad == 0 && u_ddr.n_proto == 0, "g5_ddr", "an AXI error");
        $display("[%s] check g5_sci: TxD fell %0d and %0d times, SCK rose %0d times, %0d edges outside test 10",
                 NAME, n_txd[0], n_txd[1], n_sck, n_link_out);
        check(n_txd[0] >= 16 + 8 + 64 && n_txd[1] >= 16 + 8 && n_sck == 512 && n_link_out == 0, "g5_sci", "the link");
        if (failures != 0) $fatal(1, "[%s] FAIL: %0d check(s) failed", NAME, failures);
        $display("[%s] PASS: g5_program, g5_picture, g5_pwm, g5_mix, g5_ddr, g5_sci", NAME);
        $finish;
    end : MAIN

    wire unused = &{1'b0, cart_wr, cart_be, cart_wdat, aden, retire, pc[0], pc[1]};

endmodule : s32x_gate5_tb
`default_nettype wire
