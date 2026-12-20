// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  System bench for the 32X's Gate 4: the whole s32x, a cartridge, and the Saturn's model
//  of the PS DDR behind the SDRAM port at the latency measured on the ZedBoard. It runs
//  sw/s32x_gate4.s and sw/s32x_gate4_sh2.c, whose comments list what they draw. The
//  reference renderer here makes the same screens from their formulas; it reads neither
//  the frame buffers nor the palette. With WAITS = 1 (s32x_gate4w_tb) the cartridge
//  answers after random delays and the DDR varies. Named checks:
//    g4_program   the cartridge reaches its end, tests in order, no failure reported
//    g4_picture   every dot of every frame on show: colour, through bit, PRI; whole frames
//                 of each screen; nothing outside the picture
//    g4_time      without waits for the VDP: the 68000's and the SH-2s' accesses against
//                 the manual (3.3, 3.4)
//    g4_ddr       no AXI error, no request the PS would refuse
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module s32x_gate4_tb
#(  parameter bit    WAITS = 1'b0,
    parameter string NAME  = "s32x_gate4_tb"
);

    localparam int BENCH_TEST = 'hBFFFF0, BENCH_FAIL = 'hBFFFF4, BENCH_SHOW = 'hBFFFF8;
    localparam int LAST_TEST  = 10, SCREENS = 7;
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
    logic        m_on, m_pri, de, vsync_n;
    logic [15:0] m_dot;

    // The 32X's picture and the Mega Drive's timing, before s32x_mix
    assign m_on = dut.c_on;
    assign m_pri = dut.c_pri;
    assign m_dot = dut.c_dot;
    assign de = dut.c_md_de;
    assign vsync_n = dut.c_md_vs_n;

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
        $readmemh("sw/out/s32x_gate4.hex", m_rom);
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
    // The reference renderer: screens 1 to 7
    //-----------------------------------------------------------------------------------
    int show_id = 0;
    typedef struct { bit on, pri; bit [15:0] dot; } dot_t;

    function automatic bit [15:0] f_pal(input int set, input int i);
        return 16'(i * 'h0B25 + set * 'h1357) ^ {8'(i), 8'h00};
    endfunction
    function automatic int f_packed(input int x, input int y);
        return (3 * x + 7 * y + (x * y) / 32) % 256;
    endfunction
    function automatic bit [15:0] f_direct(input int x, input int y);
        return 16'(x * 'h0123 + y * 'h2F1B) ^ 16'(x * 128);
    endfunction

    int run_img [224][320];                     // The run length screen's codes
    int fill_img [224][320];                    // The backdrop with its sprites
    initial begin : SCENES
        for (int y = 0; y < 224; y++) begin
            int x, k, n;
            x = 0; k = 0;
            while (x < 320) begin
                case (y % 16)
                    0:       n = 1 + (5 * k + y) % 4;
                    1:       n = 256;
                    default: n = 1 + (13 * y + 29 * k) % 64;
                endcase
                for (int i = 0; i < n && x < 320; i++) begin run_img[y][x] = (3 * y + 37 * k) % 256; x++; end
                k++;
            end
            for (int i = 0; i < 320; i++) fill_img[y][i] = (i % 2 == 0) ? y : (y + 85) % 256;
        end
        for (int n = 0; n < 32; n++) for (int sy = 0; sy < 16; sy++) for (int sx = 0; sx < 16; sx++) begin
            int left, code;
            left = ((37 * n) % 150) * 2;
            if (n % 3 == 1) left = left + 1;
            if (n % 3 == 2) left = left - left % 4;
            code = ((sx * sy + n) % 4 == 0) ? 0 : (128 + 4 * n + (sx ^ sy)) % 256;
            if (code != 0) fill_img[6 * n + sy][left + sx] = code;
        end
    end : SCENES

    function automatic dot_t want(input int id, input int x, input int y);
        int   mode;
        dot_t d;
        d = '{on: 1'b1, pri: 1'b0, dot: 16'h0};
        case (id)
            1: d.dot = f_pal(1, f_packed(x, y));
            // Line 159 starts at word H'64FF: no shift there
            2: d.dot = f_pal(1, f_packed(((256 + 161 * y) % 256 == 255) ? x : x + 1, y));
            3: begin d.pri = 1'b1; d.dot = f_direct(x, (y < 204) ? y : 407 - y); end
            4: begin d.pri = 1'b1; d.dot = f_pal(2, run_img[y][x]); end
            5: d.dot = f_pal(2, fill_img[y][x]);
            6: begin
                mode  = (y < 80) ? 1 : (y < 150) ? 2 : 3;
                d.pri = (mode == 2);
                d.dot = (mode == 1) ? f_pal(2, f_packed(x, y)) : (mode == 2) ? f_direct(x, y) : f_pal(2, run_img[y][x]);
            end
            default: d.on = 1'b0;
        endcase
        return d;
    endfunction

    //-----------------------------------------------------------------------------------
    // The picture. The bench finds the dots itself: 2,560 clocks from the first clock of
    // md's picture area, 8 a dot, and the 32X's a clock later.
    //-----------------------------------------------------------------------------------
    int   h = 0, y = -1, id = 0, n_frames [SCREENS + 1], n_dots = 0;
    bit   whole = 0, de_q = 0, vs_q = 1, top = 0;
    always @(posedge clk) begin : PICTURE
        dot_t w;
        if (rst_n) begin
            if (!vsync_n && vs_q) top = 1;
            if (de && !de_q) begin
                h = 0;
                if (top) begin
                    y = 0; top = 0; whole = (show_id != 0);
                    id = show_id;
                end
                else y++;
            end
            else h++;
            if (show_id == 0 || show_id != id) begin whole = 0; id = 0; end
            if (h >= 2570) check(!m_on, "g4_picture", "a dot outside the picture");
            if (y >= 224 || y < 0) check(!m_on, "g4_picture", "a dot below the picture");
            else if (id != 0 && h < 2560 && (h % 8 == 2 || h % 8 == 7)) begin
                w = want(id, h / 8, y);
                n_dots++;
                check(m_on === w.on && (!w.on || (m_pri === w.pri && m_dot === w.dot)), "g4_picture",
                      $sformatf("screen %0d line %0d dot %0d: %b %b %h, want %b %b %h", id, y, h / 8, m_on, m_pri, m_dot, w.on, w.pri, w.dot));
                if (y == 223 && h == 2559 && whole) n_frames[id]++;
            end
            de_q = de; vs_q = vsync_n;
        end
    end : PICTURE

    //-----------------------------------------------------------------------------------
    // Times. The 68000's: master clocks with /AS low, 7 a wait; its adapter registers have
    // none. The SH-2s': their clocks a word, as in s32x_gate3_tb. Kinds: frame buffer,
    // palette, VDP registers, adapter registers; reads and writes apart. Not counted while
    // the fill unit works.
    //-----------------------------------------------------------------------------------
    int   t_min [2][8], t_max [2][8], t_n [2][8], as_len = 0, as_kind = -1, s_cnt = 2;
    bit   as_fill = 0, s_fill = 0;
    initial for (int c = 0; c < 2; c++) for (int k = 0; k < 8; k++) t_min[c][k] = 1 << 30;
    task automatic took(input int c, input int k, input int n);
        t_n[c][k]++;
        if (n < t_min[c][k]) t_min[c][k] = n;
        if (n > t_max[c][k]) t_max[c][k] = n;
    endtask
    always @(posedge clk) begin : TIMES
        int a, k;
        if (!dut.u_md.o_mon_as_n) begin
            a = int'({dut.u_md.o_mon_adr, 1'b0});
            as_len++;
            if (dut.u_vdp.r_fill) as_fill = 1;
            if      (a >= 'h840000 && a < 'h880000) as_kind = 0;
            else if (a >= 'hA15200 && a < 'hA15400) as_kind = 1;
            else if (a >= 'hA15180 && a < 'hA15200) as_kind = 2;
            else if (a >= 'hA15100 && a < 'hA15180) as_kind = 3;
            else as_kind = -1;
            if (!dut.u_md.o_mon_rd_wr_n && as_kind >= 0) as_kind = 4 + as_kind % 4;
        end
        else begin
            if (as_len > 0 && as_kind >= 0 && !as_fill && test_id > 2) took(0, as_kind, as_len);
            as_len = 0; as_kind = -1; as_fill = 0;
        end
        if (!dut.u_sh2.c_dreq) begin s_cnt = 2; s_fill = 0; end
        else begin
            if (dut.u_vdp.r_fill) s_fill = 1;
            if (dut.u_sh2.c_end) begin
                k = dut.c_s_fb ? 0 : dut.c_s_pal ? 1 : dut.c_s_vdp ? 2 : dut.c_s_sys ? 3 : -1;
                if (k >= 0 && !s_fill && dut.c_fm) took(1, dut.u_sh2.r_we ? 4 + k : k, s_cnt);
                s_cnt = 0; s_fill = 0;
            end
            if (dut.c_ce) s_cnt++;
        end
    end : TIMES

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
                check(d == test_id + 1, "g4_program", $sformatf("test %0d after test %0d", d, test_id));
                $display("[%s]   test %0d at clock %0d", NAME, d, clocks);
                test_id = d;
            end
            if (a == BENCH_SHOW) show_id = d;
            if (a == BENCH_FAIL)
                $fatal(1, "[%s] FAIL g4_program: the program reports %0h in test %0d (results %h %h, done %h %h, command %h %h; SH-2 PCs %h %h)",
                       NAME, d, test_id, dut.u_sys.r_comm[6], dut.u_sys.r_comm[7], dut.u_sys.r_comm[4], dut.u_sys.r_comm[5],
                       dut.u_sys.r_comm[0], dut.u_sys.r_comm[1], pc[0], pc[1]);
        end
    end : PORT

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin : MAIN
        string kinds [4];
        kinds = '{"frame buffer", "palette", "VDP registers", "adapter registers"};
        repeat (20) @(negedge clk);
        rst_n = 1;
        while (test_id < LAST_TEST && clocks < MAX_CLOCKS && !halted) begin
            @(negedge clk);
            clocks++;
        end
        check(test_id == LAST_TEST, "g4_program", $sformatf("stopped in test %0d%s", test_id, halted ? ", the 68000 halted" : ""));
        $display("[%s] check g4_program: test %0d after %0d clocks", NAME, test_id, clocks);
        $write("[%s] check g4_picture: %0d dots; whole frames of each screen:", NAME, n_dots / 2);
        for (int i = 1; i <= SCREENS; i++) begin
            $write(" %0d", n_frames[i]);
            check(n_frames[i] > 0, "g4_picture", $sformatf("no whole frame of screen %0d", i));
        end
        $write("\n");
        for (int k = 0; k < 4; k++)
            $display("[%s] check g4_time: %s: 68000 /AS low %0d to %0d clocks (%0d reads), %0d to %0d (%0d writes); SH-2 %0d to %0d (%0d reads), %0d to %0d (%0d writes)",
                     NAME, kinds[k], t_min[0][k], t_max[0][k], t_n[0][k], t_min[0][4+k], t_max[0][4+k], t_n[0][4+k],
                     t_min[1][k], t_max[1][k], t_n[1][k], t_min[1][4+k], t_max[1][4+k], t_n[1][4+k]);
        // The 68000's cycle is 18 clocks without a wait. The manual's waits: frame buffer
        // read 2 to 4, write 0; palette read 2, write 3; VDP registers read 2, write 0
        check(t_min[0][0] == 18 + 2 * 7 && t_max[0][0] <= 18 + 4 * 7 && t_max[0][4] == 18, "g4_time", "the 68000 at the frame buffer");
        check(t_min[0][1] == 18 + 2 * 7 && t_min[0][5] == 18 + 3 * 7, "g4_time", "the 68000 at the palette");
        check(t_max[0][2] == 18 + 2 * 7 && t_max[0][6] == 18, "g4_time", "the 68000 at the VDP's registers");
        // An SH-2's word is 2 clocks and its waits: frame buffer read 5 to 12 (more behind
        // the write FIFO), write 1 to 3 (a CPU leaves a pause between two longwords, so
        // that 5 clocks come only in s32x_vdp_tb); palette and VDP registers 5
        check(t_min[1][0] == 7 && t_max[1][0] > 14 && t_min[1][4] == 3 && t_max[1][4] inside {4, 5}, "g4_time", "an SH-2 at the frame buffer");
        check(t_min[1][1] == 7 && t_min[1][5] == 7, "g4_time", "an SH-2 at the palette");
        check(t_min[1][2] == 7 && t_min[1][6] == 7, "g4_time", "an SH-2 at the VDP's registers");
        check(!ddr_err && u_ddr.n_bad == 0 && u_ddr.n_proto == 0, "g4_ddr", "an AXI error");
        if (failures != 0) $fatal(1, "[%s] FAIL: %0d check(s) failed", NAME, failures);
        $display("[%s] PASS: g4_program, g4_picture, g4_time, g4_ddr", NAME);
        $finish;
    end : MAIN

    wire unused = &{1'b0, cart_wr, cart_be, cart_wdat, aden, retire, pc[0], pc[1]};

endmodule : s32x_gate4_tb
`default_nettype wire
