//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_fifo_tb.sv
// Module:      axim_fifo_tb
// Description: Directed self-checking testbench for axim_fifo.
//              Instantiates axim_bram as the AXI slave memory and uses a
//              simple behavioral FIFO model (in this file) as the downstream
//              FIFO.  Pre-loads BRAM memory directly, triggers a DMA read burst,
//              then drains the FIFO and compares every word against expected values.
//
// Test Plan:
//   T1: Verify FIFO is empty after reset (no spurious writes).
//   T2: Pre-load BRAM, issue DMA read of N_BEATS beats, drain the behavioral FIFO as
//       beats arrive, verify each word matches the expected value.
//   T3: Strict slave: ARREADY only after ARVALID has been high for two clocks.
//   T4: FIFO full: a 32-beat burst into an 8-deep FIFO that is not drained for 40
//       clocks, then drained slowly; every beat arrives, none is written while full.
//   T5: RRESP: SLVERR on one beat is held on m_axim_read_resp; a clean burst clears it.
//   Monitors (all tests): ARVALID holds until accepted; no FIFO write while full.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//=======================================================================================
// Behavioral FIFO model - synchronous write port, synchronous read port, same clock
//=======================================================================================
module beh_fifo
#(  parameter integer D     = 64,
    parameter integer DEPTH = 256 )
(   input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_wena,
    input  wire [D-1:0] i_wdat,
    output reg          o_full,
    input  wire         i_rena,
    output reg  [D-1:0] o_rdat,
    output reg          o_empty );

    localparam integer ADDR_W = $clog2(DEPTH);

    reg [D-1:0]      mem [0:DEPTH-1];
    integer          wr_ptr = 0;
    integer          rd_ptr = 0;
    integer          count  = 0;

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
        end else begin
            if (i_wena && !o_full) begin
                mem[wr_ptr % DEPTH] <= i_wdat;
                wr_ptr <= wr_ptr + 1;
            end
            if (i_rena && !o_empty) begin
                rd_ptr <= rd_ptr + 1;
            end
        end
    end

    // Combinational outputs
    always @* begin
        count   = wr_ptr - rd_ptr;
        o_empty = (count == 0);
        o_full  = (count >= DEPTH);
        if (!o_empty)
            o_rdat = mem[rd_ptr % DEPTH];
        else
            o_rdat = {D{1'b0}};
    end

    // Force initial evaluation
    initial begin
        count   = 0;
        o_empty = 1'b1;
        o_full  = 1'b0;
        o_rdat  = {D{1'b0}};
    end

endmodule

//=======================================================================================
// Top-level testbench
//=======================================================================================
module axim_fifo_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam integer AXI        =  1;
    localparam integer AXA        = 12;   // Match BRAM address width
    localparam integer AXL        =  8;
    localparam integer AXS        =  3;
    localparam integer AXT        =  2;
    localparam integer AXP        =  3;
    localparam integer AXC        =  3;
    localparam integer AXD        = 64;
    localparam integer AXB        = AXD/8;
    localparam integer AXR        =  2;
    localparam integer BRAM_DEPTH = 512;
    localparam integer FIFO_DEPTH = 8;     // small, so T4 fills it
    localparam integer N_BEATS    = 16;

    //-----------------------------------------------------------------------------------
    // Clocks and resets
    //-----------------------------------------------------------------------------------
    reg  axi_clk  = 1'b0;
    reg  axi_rst_n = 1'b0;

    initial forever #5 axi_clk = ~axi_clk;   // 100 MHz

    //-----------------------------------------------------------------------------------
    // DMA control / status
    //-----------------------------------------------------------------------------------
    reg  [AXA-1:0] dma_read_addr   = 0;
    reg  [AXL-1:0] dma_read_length = 0;
    reg            dma_read_start  = 1'b0;
    wire           dma_read_busy;
    wire           dma_read_done;
    wire [AXR-1:0] dma_read_resp;

    //-----------------------------------------------------------------------------------
    // AXI Read channel (DUT master -> BRAM slave)
    //-----------------------------------------------------------------------------------
    wire [AXA-1:0] m_araddr;
    wire [AXL-1:0] m_arlen;
    wire [AXS-1:0] m_arsize;
    wire [AXT-1:0] m_arburst;
    wire           m_arvalid;
    wire           m_arready;

    wire [AXD-1:0] m_rdata;
    wire [AXR-1:0] m_rresp;
    wire           m_rlast;
    wire           m_rvalid;
    wire           m_rready;

    //-----------------------------------------------------------------------------------
    // FIFO interface
    //-----------------------------------------------------------------------------------
    wire           fifo_wena;
    wire [AXD-1:0] fifo_wdata;
    wire           fifo_full;
    wire           fifo_empty;
    reg            fifo_rena  = 1'b0;
    wire [AXD-1:0] fifo_rdata;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Expected-value buffer
    //-----------------------------------------------------------------------------------
    reg [AXD-1:0] expected [0:63];

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin
        #200000;
        $display("[TIMEOUT] Test timed out at %0t ns", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT: axim_fifo
    //-----------------------------------------------------------------------------------
    axim_fifo
    #(  .AXI ( AXI ),
        .AXA ( AXA ),
        .AXL ( AXL ),
        .AXS ( AXS ),
        .AXT ( AXT ),
        .AXP ( AXP ),
        .AXC ( AXC ),
        .AXD ( AXD ),
        .AXB ( AXB ),
        .AXR ( AXR ))
    u_dut
    (   .m_axim_clk         ( axi_clk         ),
        .m_axim_rst_n        ( axi_rst_n        ),
        .m_axim_read_addr   ( dma_read_addr   ),
        .m_axim_read_length ( dma_read_length ),
        .m_axim_read_start  ( dma_read_start  ),
        .m_axim_read_busy   ( dma_read_busy   ),
        .m_axim_read_done   ( dma_read_done   ),
        .m_axim_read_resp   ( dma_read_resp   ),
        .m_axim_araddr      ( m_araddr        ),
        .m_axim_arlen       ( m_arlen         ),
        .m_axim_arsize      ( m_arsize        ),
        .m_axim_arburst     ( m_arburst       ),
        .m_axim_arvalid     ( m_arvalid       ),
        .m_axim_arready     ( m_arready       ),
        .m_axim_rdata       ( m_rdata         ),
        .m_axim_rresp       ( m_rresp         ),
        .m_axim_rlast       ( m_rlast         ),
        .m_axim_rvalid      ( m_rvalid        ),
        .m_axim_rready      ( m_rready        ),
        .fifo_wena          ( fifo_wena       ),
        .fifo_wdata         ( fifo_wdata      ),
        .fifo_full          ( fifo_full       ));

    //-----------------------------------------------------------------------------------
    // Inline behavioral AXI4 burst-read-only memory model.
    //
    // Replaces the previous `axim_bram` instance: axim_bram has been
    // refactored to AXI4-Lite (parameters A/D/DEPTH, no burst ports) while
    // axim_fifo is an AXI4 burst master. Rather than rewire a still-
    // burst-capable RTL block here, the TB carries the minimal AR/R-channel
    // memory it needs. Only INCR bursts are exercised; arsize is assumed to
    // equal the data-bus byte width (the only mode axim_fifo issues today).
    //-----------------------------------------------------------------------------------
    reg  [AXD-1:0] bram_mem [0:BRAM_DEPTH-1];

    reg            burst_active  = 1'b0;
    reg  [AXA-1:0] beat_word_idx = '0;
    reg  [AXL-1:0] beats_left    = '0;
    reg            r_valid_r     = 1'b0;
    reg  [AXD-1:0] r_data_r      = '0;
    reg            r_last_r      = 1'b0;
    reg            strict_ar     = 1'b0;    // T3: ARREADY only after ARVALID for 2 clocks
    reg  [1:0]     ar_seen       = 2'd0;
    integer        err_beat      = -1;      // T5: beat index that returns SLVERR
    integer        beat_no       = 0;
    integer        mon_errors    = 0;
    reg            prev_arvalid  = 1'b0;
    reg            prev_arready  = 1'b0;
    always @(posedge axi_clk) begin
        if (!m_arvalid || burst_active) ar_seen <= 2'd0;
        else if (ar_seen != 2'd2)        ar_seen <= ar_seen + 2'd1;
        // Monitors
        if (axi_rst_n && prev_arvalid && !prev_arready && !m_arvalid) begin
            mon_errors = mon_errors + 1;
            $display("[FAIL] ARVALID dropped before ARREADY @%0t ns", $realtime);
        end
        if (fifo_wena && fifo_full) begin
            mon_errors = mon_errors + 1;
            $display("[FAIL] FIFO written while full @%0t ns", $realtime);
        end
        prev_arvalid <= m_arvalid;
        prev_arready <= m_arready;
    end
    assign m_arready = !burst_active && (!strict_ar || ar_seen == 2'd2);
    assign m_rvalid  = r_valid_r;
    assign m_rdata   = r_data_r;
    assign m_rresp   = (beat_no == err_beat) ? 2'b10 : 2'b00;   // SLVERR on err_beat
    assign m_rlast   = r_last_r;

    always @(posedge axi_clk or negedge axi_rst_n) begin
        if (!axi_rst_n) begin
            burst_active  <= 1'b0;
            r_valid_r     <= 1'b0;
            r_last_r      <= 1'b0;
            beat_word_idx <= '0;
            beats_left    <= '0;
        end
        // Capture an incoming AR; emit the first beat next cycle.
        else if (m_arvalid && m_arready) begin
            beat_no       <= 0;
            burst_active  <= 1'b1;
            beat_word_idx <= m_araddr >> $clog2(AXD/8);
            beats_left    <= m_arlen;
            r_data_r      <= bram_mem[m_araddr >> $clog2(AXD/8)];
            r_valid_r     <= 1'b1;
            r_last_r      <= (m_arlen == 0);
        end
        // Advance on each R handshake; close out the burst after rlast.
        else if (burst_active && r_valid_r && m_rready) begin
            beat_no <= beat_no + 1;
            if (r_last_r) begin
                burst_active <= 1'b0;
                r_valid_r    <= 1'b0;
                r_last_r     <= 1'b0;
            end else begin
                beat_word_idx <= beat_word_idx + 1;
                beats_left    <= beats_left - 1;
                r_data_r      <= bram_mem[beat_word_idx + 1];
                r_last_r      <= (beats_left == 1);
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Behavioral FIFO receives DMA write traffic
    //-----------------------------------------------------------------------------------
    beh_fifo
    #(  .D     ( AXD       ),
        .DEPTH ( FIFO_DEPTH ))
    u_fifo
    (   .i_clk   ( axi_clk  ),
        .i_rst_n ( axi_rst_n ),
        .i_wena  ( fifo_wena ),
        .i_wdat  ( fifo_wdata),
        .o_full  ( fifo_full ),
        .i_rena  ( fifo_rena ),
        .o_rdat  ( fifo_rdata),
        .o_empty ( fifo_empty));

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0]   lbl;
        input [AXD-1:0] got;
        input [AXD-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%016h  exp=0x%016h  @%0t ns",
                         lbl, got, exp, $realtime);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%016h  @%0t ns", lbl, got, $realtime);
                pass_count = pass_count + 1;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    integer i;

    // Start one burst and drain the FIFO concurrently: wait first_wait clocks before
    // the first pop and gap clocks between pops; compare against expected[0..n-1].
    task run_burst;
        input [AXA-1:0] addr;
        input integer   n;
        input integer   first_wait;
        input integer   gap;
        input [127:0]   lbl;
        integer k;
        begin
            @(posedge axi_clk);
            dma_read_addr   <= addr;
            dma_read_length <= n - 1;
            dma_read_start  <= 1'b1;
            @(posedge axi_clk);
            dma_read_start  <= 1'b0;
            dma_read_addr   <= ~addr;          // the DMA must have latched them
            dma_read_length <= 0;
            repeat (first_wait) @(posedge axi_clk);
            for (k = 0; k < n; k = k + 1) begin
                @(posedge axi_clk);
                while (fifo_empty) @(posedge axi_clk);
                check_eq(lbl, fifo_rdata, expected[k]);
                fifo_rena <= 1'b1;
                @(posedge axi_clk);
                fifo_rena <= 1'b0;
                repeat (gap) @(posedge axi_clk);
            end
            while (dma_read_busy) @(posedge axi_clk);
            repeat (2) @(posedge axi_clk);
        end
    endtask

    initial begin : STIMULUS
        $dumpfile("axim_fifo.vcd");
        $dumpvars(0, axim_fifo_tb);

        axi_rst_n = 1'b0;
        repeat(20) @(posedge axi_clk);
        axi_rst_n = 1'b1;
        repeat(20) @(posedge axi_clk);
        $display("[INFO] Reset deasserted @%0t ns", $realtime);

        // ------------------------------------------------------------------
        // T1: Verify FIFO is empty after reset
        // ------------------------------------------------------------------
        $display("--- T1: Verify FIFO empty after reset ---");
        @(posedge axi_clk);
        if (fifo_empty !== 1'b1) begin
            $display("[FAIL] T1_fifo_empty: FIFO not empty after reset");
            fail_count = fail_count + 1;
        end else begin
            $display("[PASS] T1_fifo_empty");
            pass_count = pass_count + 1;
        end

        // ------------------------------------------------------------------
        // Pre-load BRAM via hierarchical assignment
        // ------------------------------------------------------------------
        $display("[INFO] Pre-loading BRAM with test pattern...");
        for (i = 0; i < N_BEATS; i = i + 1) begin
            expected[i] = {32'hC0DE0000 | i[31:0], 32'hDADA0000 | i[31:0]};
            bram_mem[i] = expected[i];
        end
        $display("[INFO] BRAM pre-load complete.");

        // ------------------------------------------------------------------
        // T2: DMA read N_BEATS beats, drained as they arrive
        // ------------------------------------------------------------------
        $display("--- T2: DMA read burst -> FIFO drain/compare ---");
        run_burst(12'h000, N_BEATS, 0, 0, "T2_beat");

        // ------------------------------------------------------------------
        // T3: Strict slave (ARREADY only after ARVALID)
        // ------------------------------------------------------------------
        $display("--- T3: Strict ARREADY ---");
        strict_ar = 1'b1;
        run_burst(12'h000, N_BEATS, 0, 0, "T3_beat");
        strict_ar = 1'b0;

        // ------------------------------------------------------------------
        // T4: FIFO full: 32 beats into an 8-deep FIFO, drained late and slowly
        // ------------------------------------------------------------------
        $display("--- T4: FIFO full ---");
        for (i = 0; i < 32; i = i + 1) begin
            expected[i] = {32'hF0F00000 | i[31:0], 32'h0F0F0000 | i[31:0]};
            bram_mem[64 + i] = expected[i];
        end
        run_burst(12'h200, 32, 40, 3, "T4_beat");   // word 64 = byte 0x200
        check_eq("T4_busy_cleared", {63'b0, dma_read_busy}, 64'h0);

        // ------------------------------------------------------------------
        // T5: RRESP capture
        // ------------------------------------------------------------------
        $display("--- T5: RRESP ---");
        for (i = 0; i < 8; i = i + 1) expected[i] = bram_mem[i];
        err_beat = 5;
        run_burst(12'h000, 8, 0, 0, "T5_beat");
        check_eq("T5_resp_slverr", {62'b0, dma_read_resp}, 64'h2);
        err_beat = -1;
        run_burst(12'h000, 8, 0, 0, "T5_clean_beat");
        check_eq("T5_resp_clear", {62'b0, dma_read_resp}, 64'h0);

        check_eq("monitor_errors", mon_errors, 64'h0);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_fifo_tb
`default_nettype wire
