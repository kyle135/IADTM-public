// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// tg16_ddr_cart against a modelled HP port (random handshakes and read latency), driven as
// the HuC6280 drives tg16's external cartridge bus: the address, write flag and data change
// only after a clock where the CPU ends its cycle (i_ena with o_ready, or i_ena outside the
// cartridge), with i_ena every 3 clocks (fast) or 12 (slow) in random stretches, and the write
// strobe either held through the cycle or, as the HuC6280's, only in the clock it ends.
// Accesses: reads of the HuCard (banks $00-$67, a few hot windows and anywhere), reads and
// writes of CD RAM ($80-$87) and Super RAM ($68-$7F), reads and writes of the Arcade Card's
// RAM (i_ac: a 4 KB window and anywhere in its 2 MB), rereads of recent writes, cycles
// outside the cartridge. Checks: every read the CPU ends returns the reference byte; writes
// to the HuCard reach nothing; after a drain the DDR's RAM bytes equal the reference and
// its HuCard bytes are unchanged; no AXI fault; o_err low. A second cartridge on a dead port
// must raise o_err. After half of the resets i_hucard is high (a plain HuCard): banks
// $68-$7F are then the HuCard's, and writes there reach nothing.
module tg16_ddr_cart_tb;
    localparam logic [31:0] BASE = 32'h1000_0000;
    localparam int MEM = 4 * 1024 * 1024;
    localparam int N_CYCLES = 2000000;
    localparam int N_RESETS = 300;                      // Resets in the middle of traffic

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    // The bus
    logic        cs = 0, wr = 0, ena = 0, ac = 0, hucard = 0;
    wire         quiet;
    logic [20:0] adr = '0;
    logic [7:0]  wdat = '0;
    wire  [7:0]  rdat;
    // As the HuC6280 drives it, the write strobe shows only in the clock the cycle ends
    // (o_write = i_rdy); in other stretches it is held through the cycle
    bit          strobe_late = 0;
    wire         wr_pin = wr && (!strobe_late || (ena && ready));
    wire         ready, busy, err, fill;

    wire [31:0] araddr, awaddr;
    wire [3:0]  arlen;
    wire [63:0] rdata, wdata;
    wire [7:0]  wstrb;
    wire [1:0]  rresp, bresp;
    wire arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready, bvalid, bready;
    int  ddr_errors, ddr_reads, ddr_writes;

    tg16_ddr_cart #(.CACHE_ADR(14), .BASE(BASE), .TIMEOUT(4096)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_hucard(hucard), .o_quiet(quiet),
        .i_cs(cs), .i_wr(wr_pin), .i_adr(adr), .i_ac(ac), .i_wdat(wdat), .o_rdat(rdat), .o_ready(ready),
        .i_ena(ena), .o_busy(busy), .o_err(err), .o_fill(fill),
        .o_araddr(araddr), .o_arvalid(arvalid), .i_arready(arready), .o_arlen(arlen),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awvalid(awvalid), .i_awready(awready),
        .o_wdata(wdata), .o_wstrb(wstrb), .o_wvalid(wvalid), .i_wready(wready),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    tg16_axi3_ddr_model #(.MEM_BYTES(MEM), .BASE(BASE)) ddr (
        .i_clk(clk), .i_dead(1'b0),
        .i_araddr(araddr), .i_arlen(arlen), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rresp(rresp), .o_rlast(rlast), .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awlen(4'd0), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wstrb(wstrb), .i_wlast(1'b1), .i_wvalid(wvalid), .o_wready(wready),
        .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready),
        .o_errors(ddr_errors), .o_reads(ddr_reads), .o_writes(ddr_writes));

    // A cartridge whose port never answers
    wire        d_ready, d_err, d_arvalid, d_awvalid, d_wvalid;
    logic       d_cs = 0, d_wr = 0;
    tg16_ddr_cart #(.CACHE_ADR(14), .BASE(BASE), .TIMEOUT(500)) dut_dead (
        .i_clk(clk), .i_rst_n(rst_n), .i_hucard(1'b0), .o_quiet(),
        .i_cs(d_cs), .i_wr(d_wr), .i_adr(21'h100010), .i_ac(1'b0), .i_wdat(8'h5A), .o_rdat(), .o_ready(d_ready),
        .i_ena(ena), .o_busy(), .o_err(d_err), .o_fill(),
        .o_araddr(), .o_arvalid(d_arvalid), .i_arready(1'b0), .o_arlen(),
        .i_rdata('0), .i_rresp(2'b00), .i_rlast(1'b0), .i_rvalid(1'b0), .o_rready(),
        .o_awaddr(), .o_awvalid(d_awvalid), .i_awready(1'b0),
        .o_wdata(), .o_wstrb(), .o_wvalid(d_wvalid), .i_wready(1'b0),
        .i_bresp(2'b00), .i_bvalid(1'b0), .o_bready());

    //-----------------------------------------------------------------------------------
    // Reference: the window as the cartridge maps it
    //-----------------------------------------------------------------------------------
    logic [7:0] ref_mem [0:MEM-1];
    function automatic int win(input logic [21:0] xa);       // {ac, address}
        logic [20:0] a = xa[20:0];
        if (xa[21])                                   return 32'h200000 + int'(a);
        if (a[20:16] == 5'b10000)                     return 32'h100000 + int'(a[15:0]);
        if (!hucard && a[20:13] >= 8'h68 && a[20:13] <= 8'h7F) return 32'h100000 + int'(a[17:0]);
        return int'(a[19:0]);
    endfunction
    function automatic bit in_cart(input logic [21:0] xa);
        logic [20:0] a = xa[20:0];
        return xa[21] || !a[20] || (a[20:16] == 5'b10000);
    endfunction

    // Address generator
    logic [21:0] recent [16];
    int          nrecent = 0;
    logic [20:0] hot [4];
    function automatic logic [21:0] pick(output bit is_wr);   // {ac, address}
        int r = $urandom_range(99);
        logic [21:0] a;
        is_wr = 0;
        if (r < 24) a = {1'b0, hot[$urandom_range(3)] + 21'($urandom_range(2047))};      // HuCard, hot
        else if (r < 30) a = {2'b00, 7'($urandom_range(8'h67)), 13'($urandom)};         // HuCard, anywhere
        else if (r < 44) begin a = {6'b010000, 16'($urandom_range(4095))}; is_wr = $urandom_range(1); end  // CD RAM, low 4 KB
        else if (r < 50) begin a = {6'b010000, 16'($urandom)}; is_wr = $urandom_range(1); end             // CD RAM, anywhere
        else if (r < 58) begin a = {2'b00, 7'($urandom_range(8'h7F, 8'h68)), 13'($urandom)}; is_wr = $urandom_range(1); end // Super RAM
        else if (r < 68) begin a = {1'b1, 21'h1FF000 + 21'($urandom_range(4095))}; is_wr = $urandom_range(1); end // Arcade, a window
        else if (r < 74) begin a = {1'b1, 21'($urandom)}; is_wr = $urandom_range(1); end  // Arcade, anywhere
        else if (r < 86 && nrecent > 0) begin a = recent[$urandom_range(nrecent - 1)]; is_wr = ($urandom_range(3) == 0); end
        else if (r < 90) begin a = {2'b00, 7'($urandom_range(8'h67)), 13'($urandom)}; is_wr = 1; end // A write to the HuCard
        else a = {9'h0F8, 13'($urandom)};                                                    // Not the cartridge
        return a;
    endfunction

    //-----------------------------------------------------------------------------------
    // The CPU
    //-----------------------------------------------------------------------------------
    int  phase = 0, speed_left = 0, period = 3;
    int  ended = 0, reads = 0, writes = 0, bad_reads = 0, stalls = 0, hucard_writes = 0;
    int  ac_reads = 0, ac_writes = 0;
    bit  running = 0;
    int  quiets = 0, loud = 0;                  // Waits for o_quiet, traffic seen after one
    logic [7:0] snap [0:1048575];               // The HuCard as loaded

    always @(posedge clk) begin
        // i_ena: every 3 or 12 clocks
        if (running) begin
            if (speed_left == 0) begin
                speed_left = $urandom_range(400, 20); period = $urandom_range(1) ? 3 : 12;
                strobe_late = $urandom_range(1);
            end
            speed_left--;
            phase = (phase + 1) % period;
        end
        ena <= running && (phase == 0);
        if (ena && running) begin
            if (cs && !ready) stalls++;
            else begin
                bit nw;
                // The cycle ends here
                if (cs) begin
                    ended++;
                    if (wr) begin
                        writes++;
                        if (ac || adr[20] || (!hucard && adr[20:13] >= 8'h68)) ref_mem[win({ac, adr})] = wdat;
                        else hucard_writes++;
                        if (ac) ac_writes++;
                        recent[nrecent < 16 ? nrecent : $urandom_range(15)] = {ac, adr};
                        if (nrecent < 16) nrecent++;
                    end else begin
                        reads++;
                        if (ac) ac_reads++;
                        if (rdat !== ref_mem[win({ac, adr})]) begin
                            bad_reads++;
                            if (bad_reads <= 10)
                                $display("FAIL: read %b:%06x = %02x, expected %02x", ac, adr, rdat, ref_mem[win({ac, adr})]);
                        end
                    end
                end
                // The next cycle
                {ac, adr} <= pick(nw);
                wr   <= nw;
                wdat <= 8'($urandom);
            end
        end
    end
    always_comb cs = in_cart({ac, adr});

    initial begin
        hot[0] = 21'h00E000; hot[1] = 21'h01A000; hot[2] = 21'h0C3800; hot[3] = 21'h040000;
        #1;
        for (int i = 0; i < MEM; i++) ref_mem[i] = ddr.mem[i];
        for (int i = 0; i < 1048576; i++) snap[i] = ddr.mem[i];
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        wait (!busy);
        @(posedge clk);
        running = 1;
        repeat (N_CYCLES) @(posedge clk);
        // Finish the cycle in progress on a non-cartridge address, then drain
        wait (!cs || ready);
        running = 0;
        @(posedge clk); adr <= 21'h1F0000; ac <= 0; wr <= 0;
        repeat (2000) @(posedge clk);

        check("reads", bad_reads == 0, $sformatf("%0d of %0d wrong", bad_reads, reads));
        check("enough traffic", reads > 20000 && writes > 5000 && hucard_writes > 100 &&
              ac_reads > 5000 && ac_writes > 5000,
              $sformatf("%0d reads, %0d writes (%0d to the HuCard; Arcade %0d reads, %0d writes)",
                        reads, writes, hucard_writes, ac_reads, ac_writes));
        begin
            int bad = 0;
            for (int i = 32'h100000; i < 32'h140000; i++) if (ddr.mem[i] !== ref_mem[i]) bad++;
            check("RAM in the DDR", bad == 0, $sformatf("%0d bytes differ", bad));
            bad = 0;
            for (int i = 32'h200000; i < 32'h400000; i++) if (ddr.mem[i] !== ref_mem[i]) bad++;
            check("Arcade RAM in the DDR", bad == 0, $sformatf("%0d bytes differ", bad));
            bad = 0;
            for (int i = 0; i < 1048576; i++) if (ddr.mem[i] !== snap[i]) bad++;
            check("HuCard untouched", bad == 0, $sformatf("%0d bytes changed", bad));
        end
        // The console's reset at any point of the traffic: the DDR does not see it, so what is
        // in flight still comes back, and nothing after the reset may take it for its own.
        // Writes still queued at the reset may be lost: the reference is taken again after it.
        begin
            int bad_before, first_bad;
            bad_before = bad_reads; first_bad = -1;
            for (int k = 0; k < N_RESETS; k++) begin
                running = 1;
                repeat ($urandom_range(1200, 100)) @(posedge clk);
                if ($urandom_range(3) != 0) begin               // Mostly in a burst or a write
                    for (int w = 0; w < 2000 && !(rvalid || (awvalid && !awready) || wvalid || arvalid); w++)
                        @(posedge clk);
                    repeat ($urandom_range(3)) @(posedge clk);
                end
                rst_n <= 1'b0; running = 0;
                @(posedge clk); adr <= 21'h1F0000; ac <= 0; wr <= 0;
                repeat ($urandom_range(6, 3)) @(posedge clk);
                if ($urandom_range(1)) begin                    // As the SD loader waits for the port
                    wait (quiet); @(posedge clk);
                    if (arvalid || awvalid || wvalid || rvalid || bvalid) loud++;
                    quiets++;
                end
                hucard <= $urandom_range(1);
                rst_n <= 1'b1;
                repeat (3) @(posedge clk);
                wait (!busy);
                @(posedge clk);
                for (int i = 32'h100000; i < 32'h140000; i++) ref_mem[i] = ddr.mem[i];
                for (int i = 32'h200000; i < 32'h400000; i++) ref_mem[i] = ddr.mem[i];
                if (first_bad < 0 && bad_reads != bad_before) first_bad = k;
            end
            running = 1;
            repeat (5000) @(posedge clk);
            wait (!cs || ready);
            running = 0;
            @(posedge clk); adr <= 21'h1F0000; ac <= 0; wr <= 0;
            repeat (2000) @(posedge clk);
            check("reset in traffic: reads", bad_reads == bad_before,
                  $sformatf("%0d wrong, the first after reset %0d of %0d", bad_reads - bad_before, first_bad, N_RESETS));
            begin
                int bad = 0;
                for (int i = 32'h100000; i < 32'h140000; i++) if (ddr.mem[i] !== ref_mem[i]) bad++;
                for (int i = 32'h200000; i < 32'h400000; i++) if (ddr.mem[i] !== ref_mem[i]) bad++;
                check("reset in traffic: RAM in the DDR", bad == 0, $sformatf("%0d bytes differ", bad));
            end
        end
        check("o_quiet", quiets > 50 && loud == 0, $sformatf("%0d of %0d", loud, quiets));
        begin
            int bad = 0;
            for (int i = 0; i < 1048576; i++) if (ddr.mem[i] !== snap[i]) bad++;
            check("HuCard untouched at the end", bad == 0, $sformatf("%0d bytes changed", bad));
        end
        check("AXI faults", ddr_errors == 0, $sformatf("%0d", ddr_errors));
        check("o_err", !err);
        $display("tg16_ddr_cart_tb: %0d cycles ended (%0d reads, %0d writes), %0d stalled ena, %0d line fetches, %0d DDR writes",
                 ended, reads, writes, stalls, ddr_reads, ddr_writes);

        // The dead port: a read, then a write
        d_cs = 1; d_wr = 0;
        repeat (1500) @(posedge clk);
        check("dead port: read gives o_err", d_err && !d_ready);

        $display("tg16_ddr_cart_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_ddr_cart_tb failed");
        $finish;
    end

    initial begin
        #2000ms;
        $display("busy %b ready %b cs %b running %b fill %b err %b, bad reads %0d, AR %b/%b R %b/%b AW %b/%b W %b/%b",
                 busy, ready, cs, running, fill, err, bad_reads, arvalid, arready, rvalid, rready,
                 awvalid, awready, wvalid, wready);
        $fatal(1, "tg16_ddr_cart_tb: timeout");
    end
endmodule
`default_nettype wire
