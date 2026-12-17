// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_ddr_cart against axi3_ddr_model (random handshakes, 6-24 clock read latency):
//   1. After reset, busy while the tags clear.
//   2. 256 KB (four times the cache) loaded a byte every 64 clocks, the loader's fastest
//      rate: the DDR model must then hold every byte, with no error.
//   3. 20,000 reads as the core makes them (an address held, i_rd high, until o_rdy has
//      been high for a clock), mixing runs through the ROM with random jumps: whenever
//      o_rdy is high, o_dat must be the byte at i_adr, and every read must finish.
//   4. A second load after a reset: the cache must not keep the old bytes.
//   5. A dead port (the PS not set up): the first write times out, o_err rises, busy falls.
module snes_ddr_cart_tb;
    localparam int ROM_BYTES = 262144;
    localparam int TIMEOUT   = 2000;
    localparam logic [31:0] BASE = 32'h1000_0000;

    logic clk = 1'b0, rst_n = 1'b0, dead = 1'b0;
    always #23.28 clk = ~clk;

    logic        we = 0, rd = 0;
    logic [21:0] wadr = '0, adr = '0;
    logic [7:0]  wdat = '0;
    wire  [7:0]  dat;
    wire         rdy, busy, err, fill;
    wire  [31:0] araddr, awaddr;
    wire  [3:0]  arlen;
    wire  [63:0] rdata, wdata;
    wire  [1:0]  rresp, bresp;
    wire         arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready;
    wire         bvalid, bready;
    int          errors, reads, writes;

    snes_ddr_cart #(.CACHE_ADR(16), .BASE(BASE), .TIMEOUT(TIMEOUT)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_we(we), .i_wadr(wadr), .i_wdat(wdat), .o_busy(busy),
        .i_rd(rd), .i_adr(adr), .o_dat(dat), .o_rdy(rdy), .o_err(err), .o_fill(fill),
        .o_araddr(araddr), .o_arvalid(arvalid), .i_arready(arready), .o_arlen(arlen),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awvalid(awvalid), .i_awready(awready), .o_wdata(wdata),
        .o_wvalid(wvalid), .i_wready(wready), .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    axi3_ddr_model #(.MEM_BYTES(ROM_BYTES), .BASE(BASE)) ddr (
        .i_clk(clk), .i_dead(dead), .i_araddr(araddr), .i_arlen(arlen), .i_arvalid(arvalid),
        .o_arready(arready), .o_rdata(rdata), .o_rresp(rresp), .o_rlast(rlast), .o_rvalid(rvalid),
        .i_rready(rready), .i_awaddr(awaddr), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wlast(1'b1), .i_wvalid(wvalid), .o_wready(wready), .o_bresp(bresp),
        .o_bvalid(bvalid), .i_bready(bready), .o_errors(errors), .o_reads(reads), .o_writes(writes));

    logic [7:0] rom [0:ROM_BYTES-1];
    int pass_count = 0, fail_count = 0, bad_data = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    // Whenever the cart says ready, its byte must be right
    always @(posedge clk) if (rst_n && rdy && dat !== rom[adr[17:0]]) begin
        if (bad_data < 10) $display("FAIL: o_rdy with %02x at %06x, want %02x", dat, adr, rom[adr[17:0]]);
        bad_data++;
    end

    task automatic load(input int salt);
        for (int i = 0; i < ROM_BYTES; i++) rom[i] = 8'(i * 7 + (i >> 9) + salt);
        for (int i = 0; i < ROM_BYTES; i++) begin
            @(negedge clk); we = 1; wadr = 22'(i); wdat = rom[i];
            @(negedge clk); we = 0;
            repeat (62) @(negedge clk);
        end
        wait (!busy);
    endtask

    // One read as the core makes it: hold the address until o_rdy has been high for a clock
    task automatic read(input int a, output int clocks);
        bit rdy_q;
        @(negedge clk); adr = 22'(a); rd = 1; clocks = 0; rdy_q = 0;
        while (!(rdy_q && clocks >= 5)) begin
            @(posedge clk); rdy_q = rdy; clocks++;
            if (clocks > 2000) begin check("a read finishes", 0, $sformatf("%06x", a)); break; end
        end
        @(negedge clk); rd = 0;
    endtask

    initial begin
        int bad, a, clocks, total, worst, slow, n;
        repeat (5) @(posedge clk);
        rst_n = 1;
        @(posedge clk);
        check("busy while the tags clear", busy);
        wait (!busy);

        // 2. Load
        load(0);
        check("no error after loading", !err);
        check("one write per 8 bytes", writes == ROM_BYTES / 8, $sformatf("%0d", writes));
        bad = 0;
        for (int i = 0; i < ROM_BYTES; i++) if (ddr.mem[i] !== rom[i]) bad++;
        check("the DDR holds every byte", bad == 0, $sformatf("%0d wrong", bad));

        // 3. Reads
        total = 0; worst = 0; slow = 0; a = 0; n = reads;
        for (int i = 0; i < 20000; i++) begin
            if ($urandom_range(15) == 0) a = $urandom_range(ROM_BYTES - 1);   // A jump
            else a = (a + $urandom_range(3)) % ROM_BYTES;                     // A run
            read(a, clocks);
            total += clocks; if (clocks > worst) worst = clocks; if (clocks > 6) slow++;
        end
        $display("snes_ddr_cart_tb: 20000 reads, %0d line fills, %0d waited (worst %0d clocks, mean %0.2f)",
                 reads - n, slow, worst, real'(total) / 20000.0);
        check("no wrong byte while ready", bad_data == 0, $sformatf("%0d", bad_data));
        check("no error after reading", !err);

        // 4. Reload with other bytes after a reset
        @(negedge clk); rst_n = 0; repeat (3) @(negedge clk); rst_n = 1;
        load(99);
        for (int i = 0; i < 2000; i++) begin read($urandom_range(ROM_BYTES - 1), clocks); end
        check("no stale byte after a reload", bad_data == 0, $sformatf("%0d", bad_data));

        // 5. A dead port
        dead = 1;
        @(negedge clk); rst_n = 0; repeat (3) @(negedge clk); rst_n = 1;
        wait (!busy);
        for (int i = 0; i < 8; i++) begin
            @(negedge clk); we = 1; wadr = 22'(i); wdat = 8'h00; @(negedge clk); we = 0;
        end
        repeat (TIMEOUT + 50) @(negedge clk);
        check("a dead port times out with o_err", err);
        check("busy falls after the timeout", !busy);
        check("the DDR model saw no protocol fault", errors == 0, $sformatf("%0d", errors));

        $display("snes_ddr_cart_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "snes_ddr_cart_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
