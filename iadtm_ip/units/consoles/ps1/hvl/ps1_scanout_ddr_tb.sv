//---------------------------------------------------------------------------------------
// File Name: ps1_scanout_ddr_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The scan-out from DDR (make scanout_smoke, FEAT-091 step 3)
//      ps1_gpu_scanout (LBUF = 1) reads VRAM through ps1_vram_ddr's line buffer, which
//      reads ahead from ps1_axi_mem_model, on a 25.175 MHz VGA clock beside the PS1's
//      33.8688 MHz. Every halfword of VRAM holds a hash of its address. For every width
//      (256, 320, 368, 512, 640), 15- and 24-bit colour, and 240 and 480 lines, each
//      with a display start (some wrapping at 1024 x 512), whole VGA lines (the first,
//      the last and some between) must be the VRAM the mode puts there, 24-bit pixels at
//      the 15-bit picture's place. Meanwhile a GPU-like stream keeps port A busy every
//      cycle: reads anywhere (checked against the hash) and writes of the hash itself
//      (so the picture does not change), which miss, fill and fill the write buffer.
//      No line may be late (o_underruns 0) at the AXI delays given: by default each
//      handshake waits up to 12 cycles and each beat after a burst's first up to 1, so a
//      burst's data start at most 24 cycles after it is asked for (the board measured
//      16-17 cycles for a whole main RAM access); +AXI_WORST makes every wait its most,
//      and +AXI_MAX_WAIT and +AXI_BEAT_WAIT change the bounds. (With every wait its most
//      and a beat every second cycle, 640 x 480 24-bit, 16 bursts a line, falls behind;
//      a DDR port streams a burst's beats once it has started.) With +EXPECT_LATE the
//      port is too slow on purpose: lines must then be late (counted), and each checked
//      line must be either right or black from end to end.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_scanout_ddr_tb;
    localparam logic [31:0] BASE = 32'h0180_0000;

    logic clk = 1'b0, vclk = 1'b0, rst_n = 1'b0;
    always #14.765 clk  = ~clk;             // 33.8688 MHz
    always #19.861 vclk = ~vclk;            // 25.175 MHz

    // VRAM's contents: a hash of the address
    function automatic logic [15:0] hsh(input logic [18:0] a);
        logic [31:0] x;
        x = {13'd0, a} * 32'h9E37_79B1;
        return x[31:16] ^ x[15:0];
    endfunction
    function automatic logic [15:0] hw(input int x, input int y);
        return hsh({9'(y), 10'(x)});
    endfunction

    //-----------------------------------------------------------------------------------
    // The scan-out, ps1_vram_ddr and the DDR
    //-----------------------------------------------------------------------------------
    logic [ 9:0] dx = '0, dy = '0;
    logic [ 7:0] mode = 8'h01;
    logic        bob = 1'b0, fld = 1'b0;
    logic [ 7:0] rows = 8'd240;
    wire         vblank = 1'b0;         // frames of 525 lines
    wire  [18:0] vaddr;
    wire  [15:0] vdat, vdat2;
    wire         stb, hs, vs, de;
    wire  [ 8:0] ly;
    wire  [ 9:0] lx;
    wire  [10:0] ln;
    wire  [ 7:0] r, g, b;
    wire         under;
    wire  [15:0] unders;

    ps1_gpu_scanout #( .LBUF ( 1'b1 ) ) u_scan (
        .i_vclk ( vclk ), .i_vrst_n ( rst_n ),
        .i_disp_x ( dx ), .i_disp_y ( dy ), .i_mode ( mode ), .i_display_off ( 1'b0 ),
        .i_rows ( rows ), .i_vblank ( vblank ), .i_bob ( bob ), .i_field ( fld ),
        .o_vaddr ( vaddr ), .i_vdat ( vdat ), .i_vdat2 ( vdat2 ),
        .o_lreq_stb ( stb ), .o_lreq_y ( ly ), .o_lreq_x ( lx ), .o_lreq_n ( ln ),
        .o_hsync_n ( hs ), .o_vsync_n ( vs ), .o_de ( de ), .o_r ( r ), .o_g ( g ), .o_b ( b ));

    logic        we = 1'b0, re = 1'b0;
    logic [18:0] addr = '0;
    logic [15:0] wdat = '0;
    wire  [15:0] rdat;
    wire         vwait, busy, err;
    wire [31:0] araddr, awaddr;
    wire [ 5:0] arid, rid, awid, wid, bid;
    wire [ 3:0] arlen, awlen;
    wire [ 1:0] arsize, arburst, rresp, awsize, awburst, bresp;
    wire        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    wire [63:0] rdata, wdata;
    wire [ 7:0] wstrb;
    wire        wlast, wvalid, wready, bvalid, bready;

    ps1_vram_ddr #( .BASE ( BASE ), .CLEAR ( 1'b0 ) ) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_busy ( busy ), .o_err ( err ),
        .o_hit ( ), .o_fill ( ),
        .i_we ( we ), .i_w4 ( 1'b0 ), .i_waddr ( addr ), .i_wdat ( wdat ), .i_re ( re ), .i_raddr ( addr ), .i_pf ( re ? 2'(1 + addr[4]) : 2'd0 ),
        .o_rdat ( rdat ), .o_wait ( vwait ),
        .i_vclk ( vclk ), .i_vrst_n ( rst_n ), .i_lreq_stb ( stb ), .i_lreq_y ( ly ),
        .i_lreq_x ( lx ), .i_lreq_n ( ln ), .i_vaddr ( vaddr ), .o_vdat ( vdat ), .o_vdat2 ( vdat2 ),
        .o_underrun ( under ), .o_underruns ( unders ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arsize ( arsize ),
        .o_arburst ( arburst ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awid ( awid ), .o_awlen ( awlen ), .o_awsize ( awsize ),
        .o_awburst ( awburst ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wid ( wid ), .o_wstrb ( wstrb ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bid ( bid ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));

    ps1_axi_mem_model #( .BASE ( BASE ), .WORDS ( 1 << 17 ), .MAX_WAIT ( 12 ), .BEAT_WAIT ( 1 ) ) u_mem (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arsize ( arsize ),
        .i_arburst ( arburst ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ),
        .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( awid ), .i_awlen ( awlen ), .i_awsize ( awsize ),
        .i_awburst ( awburst ), .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( wid ), .i_wstrb ( wstrb ), .i_wlast ( wlast ),
        .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( bid ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ));

    //-----------------------------------------------------------------------------------
    // The GPU-like stream on port A, under the GPU's contract
    //-----------------------------------------------------------------------------------
    int     errors = 0;
    bit     gpu_on = 1'b0;
    bit     taken = 1'b0;
    longint n_gr = 0, n_gw = 0, n_gwait = 0, n_scanb = 0;
    logic [15:0] g_exp;
    bit     g_exp_v = 1'b0;
    int     g_x = 0, g_y = 0, g_left = 0, g_kind = 0;

    task automatic fail(input string s);
        errors++;
        if (errors <= 12) $display("FAIL %s", s);
    endtask

    always @(negedge clk) begin
        if (gpu_on) begin
            if ((we || re) && taken) begin we = 1'b0; re = 1'b0; end
            if (!(we || re)) begin
                // runs of 1-64 pixels along a row, here and there
                if (g_left == 0) begin
                    g_x = $urandom_range(1023);  g_y = $urandom_range(511);
                    g_left = $urandom_range(64, 1);
                    g_kind = $urandom_range(2);         // 0 read, 1 write, 2 read then write
                end
                addr = {9'(g_y), 10'(g_x)};
                if (g_kind == 1 || (g_kind == 2 && re == 1'b0 && $urandom_range(1) == 0)) begin
                    we = 1'b1;  wdat = hsh(addr);
                end else begin
                    re = 1'b1;
                end
                g_x++;
                g_left--;
            end
        end else begin
            we = 1'b0;  re = 1'b0;
        end
    end
    always @(posedge clk) begin
        taken <= (we || re) && !vwait;
        if (rst_n && !busy) begin
            if (g_exp_v && !vwait && rdat !== g_exp)
                fail($sformatf("port A read: %h, expected %h", rdat, g_exp));
            if ((we || re) && !vwait) begin
                if (we) n_gw++;
                else begin g_exp = hsh(addr); g_exp_v = 1'b1; n_gr++; end
            end
            if (vwait) n_gwait++;
            if (dut.w_rd_end && int'(dut.r_kind) == 3) n_scanb++;
        end
    end

    //-----------------------------------------------------------------------------------
    // Checking VGA lines
    //-----------------------------------------------------------------------------------
    function automatic logic [23:0] px15(input logic [15:0] h);
        return {h[14:10], h[14:12], h[9:5], h[9:7], h[4:0], h[4:2]};     // {B, G, R}
    endfunction
    function automatic logic [23:0] px24(input int n, input int x0, input int y);
        logic [31:0] w;
        int k;
        k = (3 * n) / 2;
        w = {hw(x0 + k + 1, y), hw(x0 + k, y)};
        return n[0] ? {w[31:24], w[23:16], w[15:8]} : {w[23:16], w[15:8], w[7:0]};
    endfunction

    bit     expect_late = 1'b0;
    int     n_lines = 0, n_black = 0;
    logic [9:0] chk_x, chk_y;           // the display start the line must show

    // check VGA line v of the mode in use
    task automatic check_line(input string what, input int v, input int width, input bit is24,
                              input bit l480);
        int col, c, y, shown, left, nbad, nzero, row;
        bit dbl;
        logic [23:0 ] want, got;
        dbl   = (width <= 368);
        shown = dbl ? ((width > 320) ? 640 : 2 * width) : width;
        left  = (640 - shown) / 2;
        row   = (l480 ? v : v / 2) - (240 - int'(rows)) / 2 * (l480 ? 2 : 1);
        y     = row;
        // one field a frame: its rows, each for two lines
        if (l480 && bob && v % 2 != int'(fld)) y = (row == 0) ? 1 : row - 1;
        y     = (int'(chk_y) + y + 512) % 512;
        while (!(u_scan.r_v == 10'(v) && u_scan.r_h == 10'd0)) @(posedge vclk);
        do begin @(posedge vclk); #1; end while (!de);
        nbad = 0;  nzero = 0;
        for (col = 0; col < 640; col++) begin
            if (col < left || col >= left + shown || row < 0 || row >= int'(rows) * (l480 ? 2 : 1)) want = 24'd0;
            else begin
                c = dbl ? (col - left) / 2 : col - left;
                want = is24 ? px24(c, int'(chk_x), y) : px15(hw(int'(chk_x) + c, y));
            end
            got = {b, g, r};
            if (got !== want) begin
                nbad++;
                if (!expect_late && nbad <= 2)
                    fail($sformatf("%s line %0d column %0d: %h, expected %h", what, v, col, got, want));
            end
            if (got == 24'd0) nzero++;
            @(posedge vclk); #1;
        end
        if (de) fail($sformatf("%s line %0d: wider than 640", what, v));
        n_lines++;
        if (expect_late) begin
            if (nzero == 640) n_black++;
            else if (nbad != 0) fail($sformatf("%s line %0d: %0d columns wrong, and not black", what, v, nbad));
        end else if (nbad > 2) begin
            fail($sformatf("%s line %0d: %0d columns wrong", what, v, nbad));
        end
    endtask

    // set the display registers, let a frame take them, then check lines
    task automatic run(input int width, input bit is24, input bit l480, input int x, input int y);
        string what;
        logic [7:0] m;
        int lines [$];
        logic [15:0] u0;
        m = (width == 368) ? 8'h40 : (width == 256) ? 8'h00 : (width == 320) ? 8'h01 :
            (width == 512) ? 8'h02 : 8'h03;
        if (is24) m |= 8'h10;
        if (l480) m |= 8'h24;
        what = $sformatf("%0d x %0d %0d-bit at (%0d, %0d)", width, l480 ? 480 : 240, is24 ? 24 : 15, x, y);
        @(posedge vclk);
        mode = m;  dx = 10'(x);  dy = 10'(y);  chk_x = dx;  chk_y = dy;
        // 480 lines: all rows, or one field's
        bob = l480 && (n_lines / 14 % 4 != 1);  fld = 1'($urandom_range(1));
        // every other mode shows fewer lines, as games with 224-line pictures do
        rows = (n_lines / 14 % 2 == 0) ? 8'd240 : 8'd224;
        // the frame after the next takes them for certain
        repeat (2) begin
            while (!(u_scan.r_v == 10'd479 && u_scan.r_h == 10'd799)) @(posedge vclk);
            @(posedge vclk);
        end
        lines = '{0, 1, 2, 3, 15, 16, 17, 100, 101, 263, 463, 464, 478, 479};
        u0 = unders;
        foreach (lines[i]) check_line(what, lines[i], width, is24, l480);
        $display("scanout_ddr:   %-34s %s%0d lines late", what, !bob ? "" : fld ? "odd field, " : "even field, ", unders - u0);
    endtask

    // a buffer swap inside the picture, during line v: a multiple of 4 rows away shows from
    // the third or fourth line after; any other distance, or another x, from the next frame
    task automatic swap(input int v, input int x, input int y, input bit at_once);
        logic [ 9:0] x0, y0;
        logic [15:0] u0;
        u0 = unders;
        while (!(u_scan.r_v == 10'(v) && u_scan.r_h == 10'd100)) @(posedge vclk);
        x0 = dx;  y0 = dy;
        #1 dx = 10'(x);  dy = 10'(y);
        for (int i = 1; i <= 8; i++) begin
            // lines v + 1 and v + 2 were asked for already; v + 3 waits if it repeats a row
            if (i <= ((v % 2 == 0) ? 3 : 2) || !at_once) begin
                chk_x = x0;  chk_y = y0;
            end else begin
                chk_x = 10'(x);  chk_y = 10'(y);
            end
            check_line("swap", v + i, 320, 1'b0, 1'b0);
        end
        if (!at_once) begin
            while (!(u_scan.r_v == 10'd479 && u_scan.r_h == 10'd799)) @(posedge vclk);
            @(posedge vclk);
            chk_x = 10'(x);  chk_y = 10'(y);
            check_line("swap, next frame", 100, 320, 1'b0, 1'b0);
        end
        $display("scanout_ddr:   swap in line %0d to (%0d, %0d)%s, %0d lines late", v, x, y,
                 at_once ? "" : " waits for the frame", unders - u0);
    endtask

    initial begin
        int seed;
        int widths [5];
        widths = '{256, 320, 368, 512, 640};
        seed = 1;
        void'($value$plusargs("SEED=%d", seed));
        expect_late = $test$plusargs("EXPECT_LATE");
        // the DDR: the hash at every pixel
        #1;
        for (int i = 0; i < (1 << 17); i++)
            for (int k = 0; k < 4; k++) u_mem.mem[i][16 * k +: 16] = hsh(19'(4 * i + k));
        $display("scanout_ddr: seed %0d, AXI waits up to %0d (beats %0d)%s%s", seed, u_mem.max_wait,
                 u_mem.beat_wait, u_mem.worst ? ", always the most" : "",
                 expect_late ? ", lines expected late" : "");
        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        while (busy) @(posedge clk);
        gpu_on = 1'b1;
        if (expect_late) begin
            run(640, 1, 1, 7, 3);
            run(640, 0, 1, 1000, 500);
        end else begin
            foreach (widths[w])
                for (int c = 0; c < 2; c++)
                    for (int l = 0; l < 2; l++)
                        run(widths[w], 1'(c), 1'(l),
                            ((w + l) % 2 == 0) ? $urandom_range(1023, 960) : $urandom_range(63),
                            (c == 0) ? $urandom_range(511, 300) : $urandom_range(40));
            run(320, 0, 0, 0, 32);
            swap(100, 0, 256, 1'b1);
            swap(301, 0, 32, 1'b1);
            swap(200, 0, 258, 1'b0);
            swap(201, 320, 258, 1'b0);
            swap(50, 320, 34, 1'b1);
        end
        gpu_on = 1'b0;
        repeat (20) @(posedge clk);
        if (err) fail("o_err");
        if (expect_late) begin
            if (unders == 16'd0 || !under) fail("no late line counted");
            if (n_black == 0) fail("no checked line was black");
        end else if (unders != 16'd0 || under) begin
            fail($sformatf("%0d lines late", unders));
        end
        $display("scanout_ddr: %0d lines checked (%0d black), %0d late; port A: %0d reads, %0d writes, %0d cycles of wait; %0d scan-out bursts",
                 n_lines, n_black, unders, n_gr, n_gw, n_gwait, n_scanb);
        if (errors == 0) $display("PASS scanout_ddr");
        else             $display("FAIL scanout_ddr: %0d errors", errors);
        $finish;
    end
endmodule : ps1_scanout_ddr_tb
`default_nettype wire
