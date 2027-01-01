//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_ddr_tb.sv
//  Module:      greek_ddr_tb
//  Description:
//      greek_ddr with greek_ram and a DDR model: random bursts as the sprite engine asks for them, to
//      both sides, while the SH-2's side writes and reads words of the DDR at random. The bench has a
//      copy of both memories; every beat and every word read has to be its own. The engine's side reads
//      addresses that the SH-2 doesn't write, then all that it wrote. The sample engine's side asks for
//      single beats, up to 32 in a row without a pause, the triangle engine's side for rows of eight, up to eight on their way;
//      at the end each asks outside the DDR, which is an error. An address outside the RAM and
//      the DDR has to come back with an error.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module greek_ddr_tb;
    localparam int BURSTS = 20000, WORDS = 8000;
    logic         clk = 1'b0, rst_n = 1'b0;
    always #5 clk = !clk;

    logic         ena = 0, we = 0;
    logic [25:2]  adr = 0;
    logic [3:0]   be = 0;
    logic [31:0]  wdat = 0;
    wire          done, error;
    wire  [127:0] line;
    logic         of_line = 0;
    logic [31:0]  se_araddr = 0;
    logic [3:0]   se_arlen = 0;
    logic         se_arvalid = 0, se_rready = 1;
    wire          se_arready, se_rlast, se_rvalid;
    wire  [63:0]  se_rdata;
    wire  [1:0]   se_rresp;
    wire          ram_arvalid, ram_arready, ram_rlast, ram_rvalid, ram_rready;
    wire  [63:0]  ram_rdata;
    wire  [1:0]   ram_rresp;
    logic         ram_ena = 0;
    logic [16:2]  ram_adr = 0;
    logic [31:0]  ram_wdat = 0;
    wire  [31:0]  ram_rdat;
    wire  [31:0]  araddr, awaddr;
    wire  [1:0]   arid, rid;
    logic [31:0]  sm_araddr = 0;
    logic         sm_arvalid = 0;
    wire          sm_arready, sm_rvalid;
    wire  [63:0]  sm_rdata;
    wire  [1:0]   sm_rresp;
    logic [31:0]  te_araddr = 0;
    logic         te_arvalid = 0;
    wire          te_arready, te_rvalid, te_rlast;
    wire  [63:0]  te_rdata;
    wire  [1:0]   te_rresp;
    wire          arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    wire  [3:0]   arlen;
    wire  [63:0]  rdata, wdata;
    wire  [7:0]   wstrb;
    wire  [1:0]   rresp, bresp;
    int           m_errors, m_reads, m_writes;

    greek_ddr u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ena ( ena ), .i_we ( we ), .i_adr ( adr ), .i_be ( be ), .i_wdat ( wdat ),
        .i_line ( of_line ), .o_done ( done ), .o_line ( line ), .o_error ( error ),
        .i_se_araddr ( se_araddr ), .i_se_arlen ( se_arlen ), .i_se_arvalid ( se_arvalid ), .o_se_arready ( se_arready ),
        .o_se_rdata ( se_rdata ), .o_se_rresp ( se_rresp ), .o_se_rlast ( se_rlast ), .o_se_rvalid ( se_rvalid ),
        .i_se_rready ( se_rready ),
        .i_sm_araddr ( sm_araddr ), .i_sm_arvalid ( sm_arvalid ), .o_sm_arready ( sm_arready ), .o_sm_rdata ( sm_rdata ),
        .o_sm_rresp ( sm_rresp ), .o_sm_rvalid ( sm_rvalid ),
        .i_te_araddr ( te_araddr ), .i_te_arvalid ( te_arvalid ), .o_te_arready ( te_arready ), .o_te_rdata ( te_rdata ),
        .o_te_rresp ( te_rresp ), .o_te_rlast ( te_rlast ), .o_te_rvalid ( te_rvalid ),
        .o_ram_arvalid ( ram_arvalid ), .i_ram_arready ( ram_arready ), .i_ram_rdata ( ram_rdata ), .i_ram_rresp ( ram_rresp ),
        .i_ram_rlast ( ram_rlast ), .i_ram_rvalid ( ram_rvalid ), .o_ram_rready ( ram_rready ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ), .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awvalid ( awvalid ), .i_awready ( awready ), .o_wdata ( wdata ), .o_wstrb ( wstrb ),
        .o_wvalid ( wvalid ), .i_wready ( wready ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));
    greek_ram u_ram (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ena ( ram_ena ), .i_we ( 1'b1 ), .i_adr ( ram_adr ), .i_be ( 4'hF ),
        .i_wdat ( ram_wdat ), .o_rdat ( ram_rdat ),
        .i_araddr ( se_araddr ), .i_arlen ( se_arlen ), .i_arvalid ( ram_arvalid ), .o_arready ( ram_arready ),
        .o_rdata ( ram_rdata ), .o_rresp ( ram_rresp ), .o_rlast ( ram_rlast ), .o_rvalid ( ram_rvalid ), .i_rready ( ram_rready ));
    greek_ddr_model #( .BYTES ( 1 << 28 ) ) u_model (
        .i_clk ( clk ), .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ), .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awvalid ( awvalid ), .o_awready ( awready ), .i_wdata ( wdata ), .i_wstrb ( wstrb ),
        .i_wvalid ( wvalid ), .o_wready ( wready ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ),
        .o_errors ( m_errors ), .o_reads ( m_reads ), .o_writes ( m_writes ));

    int checks, failed;
    function automatic void check(input logic [63:0] got, input logic [63:0] want, input string what);
        checks++;
        if (got !== want) begin
            failed++;
            if (failed <= 20) $display("[FAIL] %s: got %016x, want %016x at %0t", what, got, want, $time);
        end
    endfunction

    // The bench's copies. The SH-2 has the DDR's first 64 KB, the engine reads the next 64 KB,
    // and both the same again 32 MB further up: bit 15 of the index is A25
    logic [31:0] ddr [0:65535];
    logic [31:0] ram [0:32767];
    function automatic int place(input logic [31:0] a); return int'(a[16:2]) + (a[25] ? 32768 : 0); endfunction
    // What only the sprite engine sees: of each of the three 64 MB behind the first, the first and the last 128 KB, which are alike
    logic [31:0] far [0:98303];
    int          fars [3];
    function automatic bit in_ddr(input logic [31:0] a); return a >= 32'h0400_0000 && a < 32'h1400_0000; endfunction
    function automatic logic [31:0] holds(input logic [31:0] a);
        return (a < 32'h0800_0000) ? ddr[place(a)] : far[(int'(a[31:26]) - 2) * 32768 + int'(a[16:2])];
    endfunction
    typedef struct { logic [31:0] adr; int len; } burst_t;
    burst_t      wants [$];
    int          beat, bursts;
    bit          stall;

    always @(posedge clk) if (rst_n) begin : BEATS
        if (se_rvalid && se_rready) begin
            if (wants.size() == 0) check(1, 0, "a beat that nobody asked for");
            else begin
                automatic logic [31:0] a = wants[0].adr + 8 * beat;
                if (in_ddr(a)) begin
                    check(se_rdata, {holds(a | 32'd4), holds(a)}, "beat from the DDR");
                    if (a >= 32'h0800_0000) fars[int'(a[31:26]) - 2]++;
                end
                else if (a[31:17] == 15'h0180)
                    check(se_rdata, {ram[a[16:2] | 15'd1], ram[a[16:2]]}, "beat from the RAM");
                check(64'(se_rresp), (in_ddr(a) || a[31:17] == 15'h0180) ? 0 : 3, "its answer");
                check(64'(se_rlast), 64'(beat == wants[0].len), "its last beat");
                beat++;
                if (beat > wants[0].len) begin beat = 0; void'(wants.pop_front()); bursts++; end
            end
        end
        se_rready <= !stall || ($urandom_range(3) != 0);
    end : BEATS

    logic [31:0] sounds [$];
    int          heard;
    always @(posedge clk) if (rst_n && sm_rvalid) begin : SOUNDS
        if (sounds.size() == 0) check(1, 0, "a sound's beat that nobody asked for");
        else begin
            automatic logic [31:0] a = sounds.pop_front();
            check(sm_rdata, {ddr[place(a) | 1], ddr[place(a)]}, "a sound's beat");
            check(64'(sm_rresp), 0, "its answer");
            heard++;
        end
    end : SOUNDS
    logic [31:0] rows [$];
    int          row_beat, rows_back;
    always @(posedge clk) if (rst_n && te_rvalid) begin : ROWS
        if (rows.size() == 0) check(1, 0, "a texture's beat that nobody asked for");
        else begin
            automatic logic [31:0] a = rows[0] + 8 * row_beat;
            check(te_rdata, {ddr[place(a) | 1], ddr[place(a)]}, "a texture's beat");
            check(64'(te_rresp), 0, "its answer");
            check(64'(te_rlast), 64'(row_beat == 7), "its last beat");
            row_beat++;
            if (row_beat == 8) begin row_beat = 0; void'(rows.pop_front()); rows_back++; end
        end
    end : ROWS
    task automatic textures(input int n);
        bit taken;
        repeat (n) begin
            while (rows.size() >= 8) @(negedge clk);
            te_araddr = 32'h0401_0000 + 32'($urandom_range(32'h3FF)) * 64 + (($urandom_range(1) == 1) ? 32'h0200_0000 : 32'd0); te_arvalid = 1'b1;
            do begin #1 taken = te_arready; if (taken) rows.push_back(te_araddr); @(negedge clk); end while (!taken);
            te_arvalid = 1'b0;
        end
    endtask
    logic [31:0] up, up_sm;                                     // 0 or 32 MB
    int          up_word, lines;
    task automatic hear(input int n);
        bit taken;
        repeat (n) begin
            up_sm = ($urandom_range(1) == 1) ? 32'h0200_0000 : 32'd0;
            sm_araddr = 32'h0401_0000 + 32'($urandom_range(32'h1FFF)) * 8 + up_sm; sm_arvalid = 1'b1;
            do begin #1 taken = sm_arready; if (taken) sounds.push_back(sm_araddr); @(negedge clk); end while (!taken);
        end
        sm_arvalid = 1'b0;
    endtask

    // Everything is driven at the falling edge, where ready and done stand for the rising edge to come
    task automatic ask(input logic [31:0] a, input int len);
        burst_t b;
        bit     taken;
        se_araddr = a; se_arlen = 4'(len); se_arvalid = 1'b1;
        b.adr = a; b.len = len;
        do begin #1 taken = se_arready; if (taken) wants.push_back(b); @(negedge clk); end while (!taken);
        se_arvalid = 1'b0;
    endtask
    task automatic word(input bit w, input int n, input logic [3:0] b, input logic [31:0] d, input bit l);
        ena = 1'b1; we = w; of_line = l && !w; adr = 24'((n % 32768) + (n / 32768) * (1 << 23)); be = b; wdat = d;
        @(negedge clk);
        ena = 1'b0;
        while (!done) @(negedge clk);
        if (w) begin for (int i = 0; i < 4; i++) if (b[i]) ddr[n][8*i +: 8] = d[8*i +: 8]; end
        else if (l) begin
            for (int i = 0; i < 4; i++) check({32'd0, line[32*i +: 32]}, {32'd0, ddr[(n & ~3) + i]}, "word of a line of the SH-2");
            lines++;
        end
        else check({32'd0, line[64 + 32*(n & 1) +: 32]}, {32'd0, ddr[n]}, "word of the SH-2");
        @(negedge clk);
    endtask

    initial begin : TEST
        for (int i = 0; i < 65536; i++) begin
            ddr[i] = $urandom; ram[i % 32768] = $urandom;
            for (int b = 0; b < 4; b++) u_model.mem[4 * (i % 32768) + (i / 32768) * (1 << 25) + b] = ddr[i][8*b +: 8];
        end
        for (int i = 0; i < 98304; i++) begin
            far[i] = $urandom;
            for (int b = 0; b < 4; b++) begin
                u_model.mem[(i / 32768 + 1) * (1 << 26) + 4 * (i % 32768) + b]                         = far[i][8*b +: 8];
                u_model.mem[(i / 32768 + 2) * (1 << 26) - (1 << 17) + 4 * (i % 32768) + b] = far[i][8*b +: 8];
            end
        end
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        for (int i = 0; i < 32768; i++) begin ram_ena <= 1'b1; ram_adr <= 15'(i); ram_wdat <= ram[i]; @(posedge clk); end
        ram_ena <= 1'b0;
        @(negedge clk);
        fork
            for (int i = 0; i < BURSTS; i++) begin
                stall = (i / 1000) % 2 == 1;
                up = ($urandom_range(1) == 1) ? 32'h0200_0000 : 32'd0;
                case ($urandom_range(15))
                    0:       ask(32'h0300_0000 + 32'($urandom_range(32'h7F0)) * 64, 7);
                    1:       ask(32'h0300_0000 + 32'($urandom_range(32'hFFF)) * 32, 3);
                    2:       if (i % 8 == 0) ask((i % 16 == 0) ? 32'h1400_0000 : (i % 32 == 8) ? 32'h4400_0000 : 32'h0000_0000, 3);
                    3:       ask(32'h0401_0000 + 32'($urandom_range(32'h3F0)) * 64 + up, 7);
                    4, 5, 6: ask(32'h0800_0000 + 32'($urandom_range(2)) * (1 << 26) + (($urandom_range(1) == 1) ? 32'h03FE_0000 : 32'd0) + 32'($urandom_range(32'hFFF)) * 32, 3);
                    7:       ask(32'h13FF_FFC0, 7);
                    default: ask(32'h0401_0000 + 32'($urandom_range(32'h7FF)) * 32 + up, 3);
                endcase
                if ($urandom_range(7) == 0) repeat ($urandom_range(60)) @(negedge clk);
            end
            for (int i = 0; i < WORDS; i++) begin
                up_word = ($urandom_range(1) == 1) ? 32768 : 0;
                word($urandom_range(1) == 1, $urandom_range(16383) + up_word, 4'($urandom_range(15)), $urandom, $urandom_range(1) == 1);
                if ($urandom_range(3) == 0) repeat ($urandom_range(20)) @(negedge clk);
            end
            for (int i = 0; i < 400; i++) begin textures($urandom_range(40)); repeat ($urandom_range(400)) @(negedge clk); end
            for (int i = 0; i < 400; i++) begin hear($urandom_range(32)); repeat ($urandom_range(2000)) @(negedge clk); end
        join
        for (int i = 0; i < 4096; i++) ask(32'h0400_0000 + 32 * (i % 2048) + (i / 2048) * (1 << 25), 3);          // What the SH-2 wrote
        repeat (2000) @(posedge clk);
        check(64'(wants.size()), 0, "bursts that never came back");
        check(64'(m_errors), 0, "what the AXI port doesn't allow");
        check(64'(error), 0, "no error from the DDR");
        check(64'(m_writes > WORDS / 3), 1, "writes");
        check(64'(lines > WORDS / 6), 1, "lines of the SH-2");
        check(64'(sounds.size()), 0, "sounds that never came back");
        check(64'(heard > 5000), 1, "sounds");
        for (int i = 0; i < 3; i++) check(64'(fars[i] > 2000), 1, "beats from what only the sprite engine sees");
        check(64'(rows.size()), 0, "textures that never came back");
        check(64'(rows_back > 5000), 1, "textures");
        @(negedge clk);
        sm_araddr = 32'h0800_0000; sm_arvalid = 1'b1; sounds.push_back(32'h0800_0000);
        do begin #1 stall = sm_arready; @(negedge clk); end while (!stall);
        sm_arvalid = 1'b0; repeat (200) @(posedge clk);
        check(64'(error), 1, "a sound outside the DDR is an error");
        rst_n = 1'b0; repeat (5) @(negedge clk); rst_n = 1'b1; repeat (5) @(negedge clk);
        check(64'(error), 0, "no error after a reset");
        te_araddr = 32'h0800_0000; te_arvalid = 1'b1; rows.push_back(32'h0800_0000);
        do begin #1 stall = te_arready; @(negedge clk); end while (!stall);
        te_arvalid = 1'b0; repeat (200) @(posedge clk);
        check(64'(error), 1, "a texture outside the DDR is an error");
        if (failed == 0) $display("PASS: %0d checks, %0d bursts, %0d DDR reads, %0d DDR writes", checks, bursts, m_reads, m_writes);
        else             $display("SIMULATION FAIL: %0d of %0d checks", failed, checks);
        $finish;
    end : TEST
    initial begin #100ms; $display("SIMULATION FAIL: it hangs, %0d bursts back", bursts); $finish; end
endmodule : greek_ddr_tb
`default_nettype wire
