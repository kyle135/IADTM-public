//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:         wishbone_generic_master_tb.sv
// Description:  Directed testbench for `wishbone_generic_master`. Drives
//               AXI-Lite write/read transactions into the master and models
//               a small Wishbone B4 pipelined slave that responds with
//               configurable stall / ack / err / rty behavior.
//
// Test plan:
//   T1: AXI write -> WB write with zero-latency ack.    (single beat)
//   T2: AXI read  -> WB read  with zero-latency ack.    (returns DEAD_BEEF)
//   T3: AXI write delayed by slave stall_i.             (stall 3 cycles)
//   T4: AXI read delayed by slave deferred ack.         (ack 4 cycles late)
//   T5: AXI write where slave returns err_i.            (expect SLVERR)
//   T6: AXI write where slave returns rty_i once.       (expect auto-retry)
//   T7: Back-to-back: write then read interleaved AW/AR (verify ordering)
//   T8: Read with non-trivial address; verify addr_o routed correctly.
//-----------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module wishbone_generic_master_tb;

    //-----------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------
    localparam int D = 32;
    localparam int A = 32;
    localparam int B = D / 8;

    //-----------------------------------------------------------------------
    // Clock / Reset
    //-----------------------------------------------------------------------
    bit clk_i = 1'b0;
    bit rst_i = 1'b1;
    initial forever #5ns clk_i = ~clk_i;

    //-----------------------------------------------------------------------
    // AXI-Lite (driven by TB)
    //-----------------------------------------------------------------------
    bit          s_axi_awvalid; logic       s_axi_awready;
    bit  [A-1:0] s_axi_awaddr;  bit  [2:0]  s_axi_awprot;
    bit          s_axi_wvalid;  logic       s_axi_wready;
    bit  [D-1:0] s_axi_wdata;   bit  [B-1:0] s_axi_wstrb;
    logic        s_axi_bvalid;  bit         s_axi_bready;
    logic [1:0]  s_axi_bresp;
    bit          s_axi_arvalid; logic       s_axi_arready;
    bit  [A-1:0] s_axi_araddr;  bit  [2:0]  s_axi_arprot;
    logic        s_axi_rvalid;  bit         s_axi_rready;
    logic [D-1:0] s_axi_rdata;  logic [1:0] s_axi_rresp;

    //-----------------------------------------------------------------------
    // Wishbone (between DUT and slave model)
    //-----------------------------------------------------------------------
    logic [A-1:0] addr_o;
    logic [D-1:0] dat_o;
    logic         we_o;
    logic [B-1:0] sel_o;
    logic         stb_o;
    logic         cyc_o;
    logic         lock_o;
    logic [2:0]   tga_o, tgc_o;
    logic [D-1:0] dat_i;
    logic         ack_i;
    logic         err_i;
    logic         rty_i;
    logic         stall_i;

    //-----------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------
    wishbone_generic_master
    #(.D(D), .A(A), .B(B))
    u_dut (
        .clk_i        (clk_i),
        .rst_i        (rst_i),
        // AXI-Lite slave
        .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_awaddr (s_axi_awaddr),  .s_axi_awprot (s_axi_awprot),
        .s_axi_wvalid (s_axi_wvalid),  .s_axi_wready (s_axi_wready),
        .s_axi_wdata  (s_axi_wdata),   .s_axi_wstrb  (s_axi_wstrb),
        .s_axi_bvalid (s_axi_bvalid),  .s_axi_bready (s_axi_bready),
        .s_axi_bresp  (s_axi_bresp),
        .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_araddr (s_axi_araddr),  .s_axi_arprot (s_axi_arprot),
        .s_axi_rvalid (s_axi_rvalid),  .s_axi_rready (s_axi_rready),
        .s_axi_rdata  (s_axi_rdata),   .s_axi_rresp  (s_axi_rresp),
        // Wishbone master
        .addr_o(addr_o), .dat_o(dat_o), .dat_i(dat_i),
        .we_o(we_o),     .sel_o(sel_o),
        .stb_o(stb_o),   .cyc_o(cyc_o),
        .lock_o(lock_o), .tga_o(tga_o), .tgc_o(tgc_o),
        .ack_i(ack_i),   .err_i(err_i), .rty_i(rty_i),
        .stall_i(stall_i)
    );

    //-----------------------------------------------------------------------
    // Wishbone B4 slave model — programmable response
    //-----------------------------------------------------------------------
    // Knobs: stall_cycles (cycles to hold stall_i before accepting STB),
    //        rsp_delay    (cycles after STB accepted before driving ack/err/rty),
    //        rsp_type     (0=ack, 1=err, 2=rty),
    //        rty_then_ack (1 = first response is rty, then ack on retry),
    //        read_data    (data to return on a read ack).
    int          stall_cycles  = 0;
    int          rsp_delay     = 0;
    int          rsp_type      = 0;     // 0 ack, 1 err, 2 rty
    bit          rty_then_ack  = 1'b0;
    bit [D-1:0]  read_data     = 32'h0;
    bit [A-1:0]  last_addr     = '0;
    bit [D-1:0]  last_wdata    = '0;
    bit [B-1:0]  last_wstrb    = '0;
    bit          last_we       = 1'b0;

    int          stall_left;
    int          delay_left;
    bit          waiting_rsp;
    bit          retried_once;

    always_ff @(posedge clk_i) begin
        if (rst_i) begin
            stall_left   <= 0;
            delay_left   <= 0;
            waiting_rsp  <= 1'b0;
            retried_once <= 1'b0;
            ack_i        <= 1'b0;
            err_i        <= 1'b0;
            rty_i        <= 1'b0;
            stall_i      <= 1'b0;
            dat_i        <= '0;
        end else begin
            // Default: clear response strobes
            ack_i <= 1'b0;
            err_i <= 1'b0;
            rty_i <= 1'b0;

            // Drive stall based on configured `stall_cycles` at the start of
            // each new cycle (cyc_o rising)
            if (cyc_o & stb_o & !waiting_rsp) begin
                if (stall_left > 0) begin
                    stall_i    <= 1'b1;
                    stall_left <= stall_left - 1;
                end else begin
                    stall_i    <= 1'b0;
                    // Latch transaction
                    last_addr  <= addr_o;
                    last_wdata <= dat_o;
                    last_wstrb <= sel_o;
                    last_we    <= we_o;
                    waiting_rsp<= 1'b1;
                    delay_left <= rsp_delay;
                end
            end

            // After STB accepted, count down rsp_delay then drive response
            if (waiting_rsp) begin
                if (delay_left > 0) begin
                    delay_left <= delay_left - 1;
                end else begin
                    // Decide response type with rty-then-ack support
                    if (rty_then_ack & ~retried_once) begin
                        rty_i        <= 1'b1;
                        retried_once <= 1'b1;
                        // Re-arm to accept the master's retry
                        stall_left   <= stall_cycles;
                    end else begin
                        case (rsp_type)
                            0: ack_i <= 1'b1;
                            1: err_i <= 1'b1;
                            2: rty_i <= 1'b1;
                            default: ack_i <= 1'b1;
                        endcase
                        if (rsp_type == 0 & ~last_we) dat_i <= read_data;
                        retried_once <= 1'b0;
                    end
                    waiting_rsp <= 1'b0;
                end
            end

            if (~cyc_o) stall_i <= 1'b0;
        end
    end

    //-----------------------------------------------------------------------
    // Scoreboard
    //-----------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            $display("[PASS] %s @%t", lbl, $realtime);
            pass_count++;
        end else begin
            $display("[FAIL] %s @%t", lbl, $realtime);
            fail_count++;
        end
    endtask

    //-----------------------------------------------------------------------
    // AXI-Lite driver tasks
    //-----------------------------------------------------------------------
    task automatic axi_write(input bit [A-1:0] addr,
                             input bit [D-1:0] data,
                             input bit [B-1:0] strb,
                             output bit [1:0]  bresp);
        // Issue AW
        s_axi_awaddr  <= addr;
        s_axi_awprot  <= 3'b000;
        s_axi_awvalid <= 1'b1;
        s_axi_wdata   <= data;
        s_axi_wstrb   <= strb;
        s_axi_wvalid  <= 1'b1;
        s_axi_bready  <= 1'b1;
        // Wait for AW handshake
        do @(posedge clk_i); while (!s_axi_awready);
        s_axi_awvalid <= 1'b0;
        // Wait for W handshake (may have completed in same cycle as AW)
        while (s_axi_wvalid && !s_axi_wready) @(posedge clk_i);
        s_axi_wvalid  <= 1'b0;
        // Wait for B
        while (!s_axi_bvalid) @(posedge clk_i);
        bresp = s_axi_bresp;
        @(posedge clk_i);
        s_axi_bready <= 1'b0;
    endtask

    task automatic axi_read(input  bit [A-1:0] addr,
                            output bit [D-1:0] data,
                            output bit [1:0]   rresp);
        s_axi_araddr  <= addr;
        s_axi_arprot  <= 3'b000;
        s_axi_arvalid <= 1'b1;
        s_axi_rready  <= 1'b1;
        do @(posedge clk_i); while (!s_axi_arready);
        s_axi_arvalid <= 1'b0;
        while (!s_axi_rvalid) @(posedge clk_i);
        data  = s_axi_rdata;
        rresp = s_axi_rresp;
        @(posedge clk_i);
        s_axi_rready <= 1'b0;
    endtask

    //-----------------------------------------------------------------------
    // Helper: reset slave knobs to defaults
    //-----------------------------------------------------------------------
    task automatic slave_reset_knobs;
        stall_cycles = 0;
        rsp_delay    = 0;
        rsp_type     = 0;
        rty_then_ack = 1'b0;
        read_data    = 32'h0;
    endtask

    //-----------------------------------------------------------------------
    // Timeout
    //-----------------------------------------------------------------------
    initial begin : TIMEOUT
        #50us;
        $display("[TIMEOUT] @%t", $realtime);
        $finish;
    end : TIMEOUT

    //-----------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------
    bit [D-1:0] rdata;
    bit [1:0]   rresp;

    initial begin : STIMULUS
        $timeformat(-9, 3, " ns");
        $dumpfile("wishbone_generic_master.vcd");
        $dumpvars(0, wishbone_generic_master_tb);

        // Defaults
        s_axi_awvalid = 0; s_axi_wvalid = 0; s_axi_arvalid = 0;
        s_axi_bready  = 0; s_axi_rready = 0;
        slave_reset_knobs();

        // Reset
        rst_i = 1'b1;
        repeat (5) @(posedge clk_i);
        rst_i = 1'b0;
        repeat (2) @(posedge clk_i);

        // T1: simple write, zero-latency ack
        $display("--- T1: Write, zero-latency ack ---");
        axi_write(32'h1000_0000, 32'hCAFE_BABE, 4'hF, rresp);
        check("T1 BRESP=OKAY",         rresp == 2'b00);
        check("T1 last_addr=0x10000000", last_addr  == 32'h1000_0000);
        check("T1 last_wdata=CAFE_BABE", last_wdata == 32'hCAFE_BABE);
        check("T1 last_we=1",            last_we    == 1'b1);
        check("T1 last_wstrb=0xF",       last_wstrb == 4'hF);

        // T2: simple read
        $display("--- T2: Read, zero-latency ack ---");
        read_data = 32'hDEAD_BEEF;
        axi_read(32'h2000_0000, rdata, rresp);
        check("T2 RRESP=OKAY",        rresp == 2'b00);
        check("T2 RDATA=DEAD_BEEF",   rdata == 32'hDEAD_BEEF);
        check("T2 last_addr=0x20000000", last_addr == 32'h2000_0000);
        check("T2 last_we=0",            last_we   == 1'b0);

        // T3: write delayed by stall_i
        $display("--- T3: Write with 3-cycle stall ---");
        stall_cycles = 3;
        axi_write(32'h3000_0000, 32'h1234_5678, 4'hF, rresp);
        check("T3 BRESP=OKAY", rresp == 2'b00);
        check("T3 last_wdata=12345678", last_wdata == 32'h1234_5678);
        stall_cycles = 0;

        // T4: read with deferred ack
        $display("--- T4: Read with 4-cycle response delay ---");
        rsp_delay = 4;
        read_data = 32'hAA55_AA55;
        axi_read(32'h4000_0000, rdata, rresp);
        check("T4 RDATA=AA55_AA55", rdata == 32'hAA55_AA55);
        check("T4 RRESP=OKAY",      rresp == 2'b00);
        rsp_delay = 0;

        // T5: slave returns err_i
        $display("--- T5: Write with err_i ---");
        rsp_type = 1;
        axi_write(32'h5000_0000, 32'h0000_DEAD, 4'hF, rresp);
        check("T5 BRESP=SLVERR", rresp == 2'b10);
        rsp_type = 0;

        // T6: slave returns rty once, then ack
        $display("--- T6: Write with rty_i then ack ---");
        rty_then_ack = 1'b1;
        axi_write(32'h6000_0000, 32'h6666_6666, 4'hF, rresp);
        check("T6 BRESP=OKAY after retry", rresp == 2'b00);
        check("T6 last_wdata=66666666",    last_wdata == 32'h6666_6666);
        rty_then_ack = 1'b0;

        // T7: write then read back-to-back
        $display("--- T7: Back-to-back write then read ---");
        axi_write(32'h7000_0000, 32'h7777_7777, 4'hF, rresp);
        check("T7 write BRESP=OKAY", rresp == 2'b00);
        read_data = 32'h7777_AAAA;
        axi_read(32'h7000_0004, rdata, rresp);
        check("T7 read RRESP=OKAY",  rresp == 2'b00);
        check("T7 read RDATA",       rdata == 32'h7777_AAAA);
        check("T7 read addr",        last_addr == 32'h7000_0004);

        // T8: non-trivial address routed
        $display("--- T8: Read at high address ---");
        read_data = 32'h8888_9999;
        axi_read(32'hFFFF_FFFC, rdata, rresp);
        check("T8 last_addr=0xFFFFFFFC", last_addr == 32'hFFFF_FFFC);
        check("T8 RDATA",                rdata == 32'h8888_9999);

        // Summary
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[wishbone_generic_master_tb] SIMULATION PASS");
        else                 $display("[wishbone_generic_master_tb] SIMULATION FAIL");
        $finish;
    end : STIMULUS

endmodule : wishbone_generic_master_tb
`default_nettype wire

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2020-XX-XX  (pre-vc) KDG  Initial 4-test stability checker against
//                                   the empty RTL stub.
//   v2.0  2026-05-14  25bc523  KDG  Rewritten for the implemented master:
//                                   AXI-Lite driver tasks, programmable WB B4
//                                   slave model (stall/ack-delay/err/rty),
//                                   8 directed tests covering write, read,
//                                   stall, deferred ack, err -> SLVERR, and
//                                   rty -> auto-retry.
//-----------------------------------------------------------------------------
