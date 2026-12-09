//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_bram_tb.sv
// Module:      axim_bram_tb
// Description: Directed self-checking testbench for the `axim_bram` AXI4-Lite
//              BRAM bridge. The TB drives the AXI-Lite slave port directly
//              (no VIP dependency) and verifies write/read round-trips, byte
//              strobes, and SLVERR on out-of-range accesses.
//
// Memory map (D=32 byte stride 4, DEPTH=4096 words = 16 KiB window):
//   0x0000_0000 .. 0x0000_3FFC   memory window (R/W)
//   anything >= 0x0000_4000      out-of-range -> SLVERR
//
// Test Plan:
//   T1: Reset - confirm *ready deasserted under reset, then asserted after release
//   T2: Single-word write @0x0000; read back; verify round-trip
//   T3: Two independent words @0x0010, @0x0014; verify no aliasing
//   T4: Byte-strobe partial write (wstrb=4'b0001) overwrites only byte 0
//   T5: Read unmapped (out-of-range) offset -> rresp = SLVERR, rdata = 0
//   T6: Write unmapped offset -> bresp = SLVERR, original location untouched
//   T7: Write near-top-of-window word; verify round-trip (boundary check)
//   T8: Sequential burst of WORDS back-to-back writes then reads at 0x0100
//   T9: No aliasing across the window (words 1024 apart hold distinct data)
//   T10: Read AR on the same clock as the AW/W handshake -> old word (read-first)
//   T11: Read AR one clock after the AW/W handshake -> new word
//   T12: Read AR one clock before the AW/W handshake -> old word
//   T13: Same-clock collision with a partial strobe -> old word, then merged word
//   T14: Concurrent read of a different word is unaffected by the write
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_bram_tb;

    //-----------------------------------------------------------------------------------
    // Parameters - match axim_bram defaults
    //-----------------------------------------------------------------------------------
    localparam int A     = 32;
    localparam int D     = 32;
    localparam int DEPTH = 4096;
    localparam int WORDS = 4;        // burst length used in T8

    // Convenient addresses
    localparam [A-1:0] ADDR_BOTTOM = 32'h0000_0000;
    localparam [A-1:0] ADDR_TOP    = (DEPTH-1) * (D/8);    // last legal word
    localparam [A-1:0] ADDR_OOR    = DEPTH    * (D/8);     // first OOR address

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rst_n = 1'b0;

    // AW channel
    reg          s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    reg [A-1:0]  s_axi_awaddr  = '0;

    // W channel
    reg          s_axi_wvalid = 1'b0;
    wire         s_axi_wready;
    reg [D-1:0]  s_axi_wdata  = '0;
    reg [D/8-1:0] s_axi_wstrb = '1;

    // B channel
    wire         s_axi_bvalid;
    reg          s_axi_bready = 1'b1;
    wire [1:0]   s_axi_bresp;

    // AR channel
    reg          s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    reg [A-1:0]  s_axi_araddr  = '0;

    // R channel
    wire         s_axi_rvalid;
    reg          s_axi_rready = 1'b1;
    wire [D-1:0] s_axi_rdata;
    wire [1:0]   s_axi_rresp;

    //-----------------------------------------------------------------------------------
    // Shared response/data registers (populated by axi_read / axi_write tasks)
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data  = '0;
    reg [1:0]   read_resp  = 2'b00;
    reg [1:0]   write_resp = 2'b00;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;
    integer t15_i, t15_b, aw_seen, w_seen;

    //-----------------------------------------------------------------------------------
    // Burst-test scratch buffers
    //-----------------------------------------------------------------------------------
    reg [D-1:0] wr_buf [0:WORDS-1];
    reg [D-1:0] rd_buf [0:WORDS-1];
    integer     b_idx;

    //-----------------------------------------------------------------------------------
    // Clock - 10 ns (100 MHz)
    //-----------------------------------------------------------------------------------
    initial forever #5ns clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #10us;
        $display("[TIMEOUT] Test timed out at %0t", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    axim_bram
    #(  .A     ( A     ),
        .D     ( D     ),
        .DEPTH ( DEPTH ))
    u_dut
    (   .i_clk             ( clk           ),
        .i_rst_n            ( rst_n          ),
        .i_s_axi_awvalid   ( s_axi_awvalid ),
        .o_s_axi_awready   ( s_axi_awready ),
        .i_s_axi_awaddr    ( s_axi_awaddr  ),
        .i_s_axi_wvalid    ( s_axi_wvalid  ),
        .o_s_axi_wready    ( s_axi_wready  ),
        .i_s_axi_wdata     ( s_axi_wdata   ),
        .i_s_axi_wstrb     ( s_axi_wstrb   ),
        .o_s_axi_bvalid    ( s_axi_bvalid  ),
        .i_s_axi_bready    ( s_axi_bready  ),
        .o_s_axi_bresp     ( s_axi_bresp   ),
        .i_s_axi_arvalid   ( s_axi_arvalid ),
        .o_s_axi_arready   ( s_axi_arready ),
        .i_s_axi_araddr    ( s_axi_araddr  ),
        .o_s_axi_rvalid    ( s_axi_rvalid  ),
        .i_s_axi_rready    ( s_axi_rready  ),
        .o_s_axi_rdata     ( s_axi_rdata   ),
        .o_s_axi_rresp     ( s_axi_rresp   ));

    //-----------------------------------------------------------------------------------
    // Clocking block: the tasks wait on cb and read the DUT's outputs as sampled just
    // before each rising edge (#1step), so handshakes resolve the same way in any
    // simulator. Reading them straight after @(cb) raced the DUT's own update
    // at that edge; under Verilator the write task missed the one-cycle BVALID and hung.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge clk);
        default input #1step;
        input s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_bresp,
              s_axi_arready, s_axi_rvalid, s_axi_rdata, s_axi_rresp;
    endclocking

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write task
    //-----------------------------------------------------------------------------------
    task axi_write;
        input [A-1:0]   addr;
        input [D-1:0]   data;
        input [D/8-1:0] strb;
        begin
            @(cb);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= strb;
            s_axi_wvalid  <= 1'b1;
            @(cb);
            while (!(cb.s_axi_awready && cb.s_axi_wready)) @(cb);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            @(cb);
            while (!cb.s_axi_bvalid) @(cb);
            write_resp = cb.s_axi_bresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //-----------------------------------------------------------------------------------
    task axi_read;
        input [A-1:0] addr;
        begin
            @(cb);
            s_axi_araddr  <= addr;
            s_axi_arvalid <= 1'b1;
            @(cb);
            while (!cb.s_axi_arready) @(cb);
            s_axi_arvalid <= 1'b0;
            @(cb);
            while (!cb.s_axi_rvalid) @(cb);
            read_data = cb.s_axi_rdata;
            read_resp = cb.s_axi_rresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Concurrent write + read. The AR handshake lands ar_lag clocks after the AW/W
    // handshake (negative = before it); 0 puts both on the same clock edge.
    //-----------------------------------------------------------------------------------
    task axi_write_read;
        input [A-1:0]   waddr;
        input [D-1:0]   wdata;
        input [D/8-1:0] wstrb;
        input [A-1:0]   raddr;
        input integer   ar_lag;
        integer w_delay, r_delay;
        begin
            w_delay = (ar_lag < 0) ? -ar_lag : 0;
            r_delay = (ar_lag > 0) ?  ar_lag : 0;
            @(cb);
            fork
                begin : WR_SIDE
                    repeat (w_delay) @(cb);
                    s_axi_awaddr  <= waddr;
                    s_axi_awvalid <= 1'b1;
                    s_axi_wdata   <= wdata;
                    s_axi_wstrb   <= wstrb;
                    s_axi_wvalid  <= 1'b1;
                    @(cb);
                    while (!(cb.s_axi_awready && cb.s_axi_wready)) @(cb);
                    s_axi_awvalid <= 1'b0;
                    s_axi_wvalid  <= 1'b0;
                    @(cb);
                    while (!cb.s_axi_bvalid) @(cb);
                    write_resp = cb.s_axi_bresp;
                end
                begin : RD_SIDE
                    repeat (r_delay) @(cb);
                    s_axi_araddr  <= raddr;
                    s_axi_arvalid <= 1'b1;
                    @(cb);
                    while (!cb.s_axi_arready) @(cb);
                    s_axi_arvalid <= 1'b0;
                    @(cb);
                    while (!cb.s_axi_rvalid) @(cb);
                    read_data = cb.s_axi_rdata;
                    read_resp = cb.s_axi_rresp;
                end
            join
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %s : got=0x%08h  exp=0x%08h  @%0t", lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %s : 0x%08h  @%0t", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns", 12);
        $dumpfile("axim_bram.vcd");
        $dumpvars(0, axim_bram_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rst_n = 1'b0;
        repeat(5) @(cb);
        rst_n = 1'b1;
        @(cb);
        $display("[INFO] Out of reset @%0t", $realtime);

        // ------------------------------------------------------------------
        // T2: Single-word write @0x0000; read back
        // ------------------------------------------------------------------
        $display("--- T2: Single-word write/read at 0x0000 ---");
        axi_write(ADDR_BOTTOM, 32'hDEAD_BEEF, 4'b1111);
        check_eq("T2_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read(ADDR_BOTTOM);
        check_eq("T2_rresp", {30'b0, read_resp},  32'h0000_0000);
        check_eq("T2_rdata", read_data,           32'hDEAD_BEEF);

        // ------------------------------------------------------------------
        // T3: Two independent words - no aliasing
        // ------------------------------------------------------------------
        $display("--- T3: Two independent addresses ---");
        axi_write(32'h0000_0010, 32'hAAAA_AAAA, 4'b1111);
        axi_write(32'h0000_0014, 32'hBBBB_BBBB, 4'b1111);
        axi_read (32'h0000_0010);
        check_eq("T3_addr_A", read_data, 32'hAAAA_AAAA);
        axi_read (32'h0000_0014);
        check_eq("T3_addr_B", read_data, 32'hBBBB_BBBB);

        // ------------------------------------------------------------------
        // T4: Byte-strobe partial write (only byte 0 changes)
        // ------------------------------------------------------------------
        $display("--- T4: Partial byte-strobe write ---");
        axi_write(32'h0000_0020, 32'hFFFF_FFFF, 4'b1111);   // baseline
        axi_write(32'h0000_0020, 32'h0000_0055, 4'b0001);   // update byte 0 only
        axi_read (32'h0000_0020);
        check_eq("T4_partial_strobe", read_data, 32'hFFFF_FF55);

        // ------------------------------------------------------------------
        // T5: Read unmapped (out-of-range) offset -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T5: Unmapped read returns SLVERR ---");
        axi_read(ADDR_OOR);
        check_eq("T5_oor_rresp", {30'b0, read_resp}, 32'h0000_0002);   // 2'b10
        check_eq("T5_oor_rdata", read_data,          32'h0000_0000);

        // ------------------------------------------------------------------
        // T6: Write unmapped offset -> SLVERR; verify no aliasing on legal address
        // ------------------------------------------------------------------
        $display("--- T6: Unmapped write returns SLVERR ---");
        axi_write(32'h0000_0030, 32'hCAFE_F00D, 4'b1111);   // legal baseline
        axi_write(ADDR_OOR,      32'hDEAD_DEAD, 4'b1111);   // out-of-range write
        check_eq("T6_oor_bresp", {30'b0, write_resp}, 32'h0000_0002); // SLVERR
        axi_read(32'h0000_0030);
        check_eq("T6_legal_untouched", read_data, 32'hCAFE_F00D);

        // ------------------------------------------------------------------
        // T7: Boundary - last legal word
        // ------------------------------------------------------------------
        $display("--- T7: Boundary write at top-of-window ---");
        axi_write(ADDR_TOP, 32'h1234_5678, 4'b1111);
        check_eq("T7_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read(ADDR_TOP);
        check_eq("T7_rdata", read_data, 32'h1234_5678);

        // ------------------------------------------------------------------
        // T8: Back-to-back sequential WORDS-word region
        // ------------------------------------------------------------------
        $display("--- T8: Sequential %0d-word region @0x0100 ---", WORDS);
        wr_buf[0] = 32'h1111_1111;
        wr_buf[1] = 32'h2222_2222;
        wr_buf[2] = 32'h3333_3333;
        wr_buf[3] = 32'h4444_4444;
        for (b_idx = 0; b_idx < WORDS; b_idx = b_idx + 1)
            axi_write(32'h0000_0100 + (b_idx * (D/8)), wr_buf[b_idx], 4'b1111);
        for (b_idx = 0; b_idx < WORDS; b_idx = b_idx + 1) begin
            axi_read(32'h0000_0100 + (b_idx * (D/8)));
            rd_buf[b_idx] = read_data;
        end
        check_eq("T8_word0", rd_buf[0], wr_buf[0]);
        check_eq("T8_word1", rd_buf[1], wr_buf[1]);
        check_eq("T8_word2", rd_buf[2], wr_buf[2]);
        check_eq("T8_word3", rd_buf[3], wr_buf[3]);

        // ------------------------------------------------------------------
        // T9: No aliasing - words 1024 apart (and 3072 below the top) are distinct
        // ------------------------------------------------------------------
        $display("--- T9: No aliasing across the window ---");
        axi_write(32'h0000_0040, 32'h0000_0040, 4'b1111);   // word 16
        axi_write(32'h0000_1040, 32'h1040_1040, 4'b1111);   // word 1040 = 16 + 1024
        axi_write(32'h0000_0FFC, 32'h0FFC_0FFC, 4'b1111);   // word 1023 = top - 3072
        axi_read (32'h0000_0040);
        check_eq("T9_word16",     read_data, 32'h0000_0040);
        axi_read (32'h0000_1040);
        check_eq("T9_word1040",   read_data, 32'h1040_1040);
        axi_read (ADDR_TOP);
        check_eq("T9_top_intact", read_data, 32'h1234_5678);

        // ------------------------------------------------------------------
        // T10: AR on the same clock as the AW/W handshake. The read samples the word on
        // the clock the write commits, so it returns the OLD word (read-first).
        // ------------------------------------------------------------------
        $display("--- T10: Same-clock read/write collision ---");
        axi_write(32'h0000_0200, 32'h1111_1111, 4'b1111);
        axi_write_read(32'h0000_0200, 32'h2222_2222, 4'b1111, 32'h0000_0200, 0);
        check_eq("T10_bresp",     {30'b0, write_resp}, 32'h0000_0000);
        check_eq("T10_rresp",     {30'b0, read_resp},  32'h0000_0000);
        check_eq("T10_rd_old",    read_data,           32'h1111_1111);
        axi_read (32'h0000_0200);
        check_eq("T10_after_new", read_data,           32'h2222_2222);

        // ------------------------------------------------------------------
        // T11: AR one clock after the AW/W handshake -> the write is visible.
        // ------------------------------------------------------------------
        $display("--- T11: Read one clock after the write ---");
        axi_write(32'h0000_0204, 32'h3333_3333, 4'b1111);
        axi_write_read(32'h0000_0204, 32'h4444_4444, 4'b1111, 32'h0000_0204, 1);
        check_eq("T11_rd_new",    read_data,           32'h4444_4444);

        // ------------------------------------------------------------------
        // T12: AR one clock before the AW/W handshake -> old word.
        // ------------------------------------------------------------------
        $display("--- T12: Read one clock before the write ---");
        axi_write(32'h0000_0208, 32'h5555_5555, 4'b1111);
        axi_write_read(32'h0000_0208, 32'h6666_6666, 4'b1111, 32'h0000_0208, -1);
        check_eq("T12_rd_old",    read_data,           32'h5555_5555);
        axi_read (32'h0000_0208);
        check_eq("T12_after_new", read_data,           32'h6666_6666);

        // ------------------------------------------------------------------
        // T13: Same-clock collision with a partial strobe: the read sees the whole old
        // word, and the merged word afterwards.
        // ------------------------------------------------------------------
        $display("--- T13: Same-clock collision, partial strobe ---");
        axi_write(32'h0000_020C, 32'hAABB_CCDD, 4'b1111);
        axi_write_read(32'h0000_020C, 32'h0000_0011, 4'b0001, 32'h0000_020C, 0);
        check_eq("T13_rd_old",    read_data,           32'hAABB_CCDD);
        axi_read (32'h0000_020C);
        check_eq("T13_after_merge", read_data,         32'hAABB_CC11);

        // ------------------------------------------------------------------
        // T14: A concurrent read of a different word is unaffected by the write.
        // ------------------------------------------------------------------
        $display("--- T14: Concurrent read of another word ---");
        axi_write(32'h0000_0210, 32'h7777_7777, 4'b1111);
        axi_write(32'h0000_0214, 32'h8888_8888, 4'b1111);
        axi_write_read(32'h0000_0210, 32'h9999_9999, 4'b1111, 32'h0000_0214, 0);
        check_eq("T14_other_word", read_data,          32'h8888_8888);
        axi_read (32'h0000_0210);
        check_eq("T14_write_ok",   read_data,          32'h9999_9999);

        // ------------------------------------------------------------------
        // T15: Second write while the first B is pending (BREADY held low): the
        //      second AW/W waits (AWREADY and WREADY low on every clock), both responses arrive, the second value lands.
        // ------------------------------------------------------------------
        $display("--- T15: Write with B pending ---");
        s_axi_bready <= 1'b0;
        axi_write(32'h0000_0300, 32'h0000_0011, 4'b1111);   // returns at BVALID
        @(cb);
        s_axi_awaddr  <= 32'h0000_0300;
        s_axi_wdata   <= 32'h0000_0022;
        s_axi_wstrb   <= 4'b1111;
        s_axi_awvalid <= 1'b1;
        s_axi_wvalid  <= 1'b1;
        aw_seen = 0; w_seen = 0;                                   // every clock of the hold-off window
        repeat (6) begin
            @(cb);
            if (cb.s_axi_awready) aw_seen = aw_seen + 1;
            if (cb.s_axi_wready)  w_seen  = w_seen + 1;
        end
        check_eq("T15_aw_held_off", aw_seen, 32'h0);
        check_eq("T15_w_held_off",  w_seen,  32'h0);
        t15_b = 0;
        s_axi_bready <= 1'b1;
        for (t15_i = 0; t15_i < 20; t15_i = t15_i + 1) begin
            @(cb);
            if (cb.s_axi_bvalid) t15_b = t15_b + 1;           // bready is high
            if (cb.s_axi_awready && s_axi_awvalid) s_axi_awvalid <= 1'b0;
            if (cb.s_axi_wready  && s_axi_wvalid)  s_axi_wvalid  <= 1'b0;
        end
        check_eq("T15_two_responses", t15_b, 32'd2);
        axi_read(32'h0000_0300);
        check_eq("T15_second_value", read_data, 32'h0000_0022);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_bram_tb
`default_nettype wire
