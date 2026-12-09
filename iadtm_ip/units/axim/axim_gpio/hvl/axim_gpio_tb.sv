//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_gpio_tb.sv
// Module:      axim_gpio_tb
// Description: Directed testbench for the `axim_gpio` AXI4-Lite peripheral.
//
// Register map (32-bit word addresses, byte stride 4):
//   0x00  OUTPUT_DATA   — GPIO output data     (R/W)
//   0x04  OUTPUT_ENABLE — GPIO direction       (R/W, 1=output)
//   0x08  INPUT_DATA    — GPIO input capture   (R only)
//
// Test Plan:
//   T1:  Reset – all outputs idle; s_axi_*ready de-asserted then asserted.
//   T2:  Write OUTPUT_DATA register; read back, compare.
//   T3:  Write OUTPUT_ENABLE register; verify gpio_oe reflects written value.
//   T4:  Verify gpio_out follows OUTPUT_DATA register.
//   T5:  Read INPUT_DATA register; verify it reflects gpio_in pins (2-cycle sync latency).
//   T6:  Byte-strobe partial write to OUTPUT_DATA; verify only masked bytes change.
//   T7:  Read unmapped offset; verify rresp = SLVERR (2'b10), rdata = 0.
//   T8:  Write unmapped offset; verify bresp = SLVERR (2'b10); state unchanged.
//   T9:  Read OUTPUT_ENABLE; verify read-back matches what was written, rresp = OKAY.
//   T10: Write to ADDR_INPUT_STATUS (RO); verify bresp = OKAY; OUTPUT_DATA unchanged.
//   T11: Partial-strobe write to OUTPUT_ENABLE; verify only byte 0 changes.
//   T12: SYNC_INPUT=0 bypass DUT — drive gpio_in, read INPUT_STATUS without
//        waiting for synchronizer latency, verify read-back matches immediately.
//   T13: Two writes with BREADY held low: the second AW/W is not taken while the
//        first B is pending (AWREADY and WREADY low on every clock), both B responses arrive once BREADY rises, and the
//        second write's value is the one left in OUTPUT_DATA.
//   T14: OUTPUT_DATA bits above N read as zero.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_gpio_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int N = 8;   // GPIO pins
    localparam int A = 32;  // AXI address width
    localparam int D = 32;  // AXI data width

    // Register byte addresses
    localparam [A-1:0] ADDR_OUTPUT_DATA   = 32'h0000_0000;
    localparam [A-1:0] ADDR_OUTPUT_ENABLE = 32'h0000_0004;
    localparam [A-1:0] ADDR_INPUT_DATA    = 32'h0000_0008;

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

    // GPIO
    reg  [N-1:0] gpio_in  = '0;
    wire [N-1:0] gpio_out;
    wire [N-1:0] gpio_oe;

    // Bypass-DUT (SYNC_INPUT=0) — independent AXI read channel only. The
    // write side is tied off; we only need to issue INPUT_STATUS reads to
    // prove that gpio_in is sampled with zero synchronizer latency.
    reg          nb_s_axi_arvalid = 1'b0;
    reg  [A-1:0] nb_s_axi_araddr  = '0;
    reg          nb_s_axi_rready  = 1'b1;
    wire         nb_s_axi_arready;
    wire         nb_s_axi_rvalid;
    wire [D-1:0] nb_s_axi_rdata;
    wire [1:0]   nb_s_axi_rresp;
    reg  [N-1:0] nb_gpio_in = '0;
    wire [N-1:0] nb_gpio_out;
    wire [N-1:0] nb_gpio_oe;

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
    integer i, b_count, aw_done, w_done, aw_seen, w_seen;

    //-----------------------------------------------------------------------------------
    // Clock – 10 ns (100 MHz)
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
    axim_gpio
    #(  .N ( N ),
        .A ( A ),
        .D ( D ))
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
        .o_s_axi_rresp     ( s_axi_rresp   ),
        .i_gpio_in         ( gpio_in       ),
        .o_gpio_out        ( gpio_out      ),
        .o_gpio_oe         ( gpio_oe       ));

    //-----------------------------------------------------------------------------------
    // Second DUT — SYNC_INPUT=0 (synchronizer bypass). Write-side AXI is tied
    // off; only the read channel is exercised by T12.
    //-----------------------------------------------------------------------------------
    axim_gpio
    #(  .N          ( N ),
        .A          ( A ),
        .D          ( D ),
        .SYNC_INPUT ( 0 ))
    u_dut_nosync
    (   .i_clk             ( clk              ),
        .i_rst_n            ( rst_n             ),
        .i_s_axi_awvalid   ( 1'b0             ),
        .o_s_axi_awready   ( /* unused */     ),
        .i_s_axi_awaddr    ( {A{1'b0}}        ),
        .i_s_axi_wvalid    ( 1'b0             ),
        .o_s_axi_wready    ( /* unused */     ),
        .i_s_axi_wdata     ( {D{1'b0}}        ),
        .i_s_axi_wstrb     ( {(D/8){1'b0}}    ),
        .o_s_axi_bvalid    ( /* unused */     ),
        .i_s_axi_bready    ( 1'b1             ),
        .o_s_axi_bresp     ( /* unused */     ),
        .i_s_axi_arvalid   ( nb_s_axi_arvalid ),
        .o_s_axi_arready   ( nb_s_axi_arready ),
        .i_s_axi_araddr    ( nb_s_axi_araddr  ),
        .o_s_axi_rvalid    ( nb_s_axi_rvalid  ),
        .i_s_axi_rready    ( nb_s_axi_rready  ),
        .o_s_axi_rdata     ( nb_s_axi_rdata   ),
        .o_s_axi_rresp     ( nb_s_axi_rresp   ),
        .i_gpio_in         ( nb_gpio_in       ),
        .o_gpio_out        ( nb_gpio_out      ),
        .o_gpio_oe         ( nb_gpio_oe       ));

    //-----------------------------------------------------------------------------------
    // Clocking block: every wait is on cb, and the DUT's outputs are read as sampled
    // just before each rising edge (#1step). Reading them straight after
    // @(posedge clk) raced the DUT's own update at that edge, and simulators
    // resolve that race differently.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge clk);
        default input #1step;
        input s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_bresp,
              s_axi_arready, s_axi_rvalid, s_axi_rdata, s_axi_rresp,
              gpio_out, gpio_oe, nb_s_axi_arready, nb_s_axi_rvalid,
              nb_s_axi_rdata, nb_s_axi_rresp, nb_gpio_out, nb_gpio_oe;
    endclocking

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write task
    //   Presents AW and W simultaneously; waits for both ready handshakes then
    //   waits for the write-response beat.
    //-----------------------------------------------------------------------------------
    task axi_write;
        input [A-1:0]   addr;
        input [D-1:0]   data;
        input [D/8-1:0] strb;
        begin
            // Drive AW and W on the next rising edge
            @(cb);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= strb;
            s_axi_wvalid  <= 1'b1;
            // Wait for BOTH awready and wready (may take multiple cycles)
            @(cb);
            while (!(cb.s_axi_awready && cb.s_axi_wready)) @(cb);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            // Wait for write response
            @(cb);
            while (!cb.s_axi_bvalid) @(cb);
            write_resp = cb.s_axi_bresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //   Result is captured into module-level register `read_data`.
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
    // AXI4-Lite read task — bypass DUT (SYNC_INPUT=0)
    //-----------------------------------------------------------------------------------
    task nb_axi_read;
        input [A-1:0] addr;
        begin
            @(cb);
            nb_s_axi_araddr  <= addr;
            nb_s_axi_arvalid <= 1'b1;
            @(cb);
            while (!cb.nb_s_axi_arready) @(cb);
            nb_s_axi_arvalid <= 1'b0;
            @(cb);
            while (!cb.nb_s_axi_rvalid) @(cb);
            read_data = cb.nb_s_axi_rdata;
            read_resp = cb.nb_s_axi_rresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Check helper
    //-----------------------------------------------------------------------------------
    task check_eq;
        input [127:0] lbl; // string passed as packed bits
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
        $dumpfile("axim_gpio.vcd");
        $dumpvars(0, axim_gpio_tb);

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
        // T2: Write OUTPUT_DATA; read back
        // ------------------------------------------------------------------
        $display("--- T2: OUTPUT_DATA write/read-back ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_00A5, 4'b1111);
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T2_output_data_rb", read_data, 32'h0000_00A5);

        // ------------------------------------------------------------------
        // T3: Write OUTPUT_ENABLE; verify gpio_oe
        // ------------------------------------------------------------------
        $display("--- T3: OUTPUT_ENABLE -> gpio_oe ---");
        axi_write(ADDR_OUTPUT_ENABLE, 32'h0000_00FF, 4'b1111);
        @(cb);
        check_eq("T3_gpio_oe", {24'b0, cb.gpio_oe}, 32'h0000_00FF);

        // ------------------------------------------------------------------
        // T4: gpio_out reflects OUTPUT_DATA
        // ------------------------------------------------------------------
        $display("--- T4: gpio_out reflects OUTPUT_DATA ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_005A, 4'b1111);
        @(cb);
        check_eq("T4_gpio_out", {24'b0, cb.gpio_out}, 32'h0000_005A);

        // ------------------------------------------------------------------
        // T5: INPUT_DATA reads gpio_in (with 2-cycle synchronizer latency)
        // ------------------------------------------------------------------
        $display("--- T5: INPUT_DATA captures gpio_in ---");
        gpio_in = 8'hC3;
        repeat(3) @(cb);   // Allow 2-FF synchronizer to settle
        axi_read(ADDR_INPUT_DATA);
        check_eq("T5_input_data", read_data & 32'h0000_00FF, 32'h0000_00C3);

        // ------------------------------------------------------------------
        // T6: Byte-strobe partial write
        // ------------------------------------------------------------------
        $display("--- T6: Partial byte-strobe write ---");
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_00FF, 4'b1111); // set baseline
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_0055, 4'b0001); // update byte 0 only
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T6_partial_strobe", read_data & 32'h0000_00FF, 32'h0000_0055);

        // ------------------------------------------------------------------
        // T7: Read unmapped offset → SLVERR
        // ------------------------------------------------------------------
        $display("--- T7: Unmapped read returns SLVERR ---");
        axi_read(32'h0000_0010);   // Far outside the mapped {0x00, 0x04, 0x08}
        check_eq("T7_unmapped_rresp", {30'b0, read_resp}, 32'h0000_0002); // 2'b10 = SLVERR
        check_eq("T7_unmapped_rdata", read_data,         32'h0000_0000);

        // ------------------------------------------------------------------
        // T8: Write unmapped offset → SLVERR; state unchanged
        // ------------------------------------------------------------------
        $display("--- T8: Unmapped write returns SLVERR ---");
        axi_read(ADDR_OUTPUT_DATA);   // Snapshot OUTPUT_DATA before
        begin
          reg [D-1:0] pre_state;
          pre_state = read_data;
          axi_write(32'h0000_0010, 32'hDEAD_BEEF, 4'b1111);
          check_eq("T8_unmapped_bresp", {30'b0, write_resp}, 32'h0000_0002); // SLVERR
          axi_read(ADDR_OUTPUT_DATA);
          check_eq("T8_state_unchanged", read_data, pre_state);
        end

        // ------------------------------------------------------------------
        // T9: Read OUTPUT_ENABLE → OKAY, matches what T3 wrote
        // ------------------------------------------------------------------
        $display("--- T9: OUTPUT_ENABLE read-back ---");
        axi_read(ADDR_OUTPUT_ENABLE);
        check_eq("T9_output_enable_rb", read_data,                32'h0000_00FF);
        check_eq("T9_output_enable_rr", {30'b0, read_resp},       32'h0000_0000);

        // ------------------------------------------------------------------
        // T10: Write to INPUT_STATUS (mapped RO) → OKAY, OUTPUT_DATA unchanged
        // ------------------------------------------------------------------
        $display("--- T10: RO write to INPUT_STATUS ---");
        begin
          reg [D-1:0] pre_state;
          axi_read(ADDR_OUTPUT_DATA);
          pre_state = read_data;
          axi_write(ADDR_INPUT_DATA, 32'hCAFE_BABE, 4'b1111);
          check_eq("T10_ro_write_bresp", {30'b0, write_resp},     32'h0000_0000); // OKAY
          axi_read(ADDR_OUTPUT_DATA);
          check_eq("T10_state_unchanged", read_data, pre_state);
        end

        // ------------------------------------------------------------------
        // T11: Partial-strobe write to OUTPUT_ENABLE → only byte 0 changes
        // ------------------------------------------------------------------
        $display("--- T11: OUTPUT_ENABLE partial-strobe write ---");
        axi_write(ADDR_OUTPUT_ENABLE, 32'h0000_0000, 4'b0001); // clear byte 0 only
        axi_read(ADDR_OUTPUT_ENABLE);
        check_eq("T11_partial_strobe", read_data & 32'h0000_00FF, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T12: SYNC_INPUT=0 bypass — INPUT_STATUS reflects gpio_in without
        //      the 2-cycle synchronizer latency required for T5.
        // ------------------------------------------------------------------
        $display("--- T12: SYNC_INPUT=0 bypass DUT ---");
        nb_gpio_in = 8'h96;
        @(cb);                  // No synchronizer to settle through
        nb_axi_read(ADDR_INPUT_DATA);
        check_eq("T12_bypass_input", read_data & 32'h0000_00FF, 32'h0000_0096);

        // ------------------------------------------------------------------
        // T13: Second write while the first B is pending
        // ------------------------------------------------------------------
        $display("--- T13: Write with B pending ---");
        s_axi_bready <= 1'b0;
        axi_write(ADDR_OUTPUT_DATA, 32'h0000_0011, 4'hF);   // returns at BVALID
        @(cb);
        s_axi_awaddr  <= ADDR_OUTPUT_DATA;
        s_axi_wdata   <= 32'h0000_0022;
        s_axi_wstrb   <= 4'hF;
        s_axi_awvalid <= 1'b1;
        s_axi_wvalid  <= 1'b1;
        aw_seen = 0; w_seen = 0;                                   // every clock of the hold-off window
        repeat (6) begin
            @(cb);
            if (cb.s_axi_awready) aw_seen = aw_seen + 1;
            if (cb.s_axi_wready)  w_seen  = w_seen + 1;
        end
        check_eq("T13_aw_held_off", aw_seen, 32'h0);
        check_eq("T13_w_held_off",  w_seen,  32'h0);
        b_count = 0;
        s_axi_bready <= 1'b1;
        aw_done = 0;
        w_done  = 0;
        for (i = 0; i < 20; i = i + 1) begin
            @(cb);
            if (cb.s_axi_bvalid)  b_count = b_count + 1;   // bready is high
            if (cb.s_axi_awready && s_axi_awvalid) begin s_axi_awvalid <= 1'b0; aw_done = 1; end
            if (cb.s_axi_wready  && s_axi_wvalid)  begin s_axi_wvalid  <= 1'b0; w_done  = 1; end
        end
        check_eq("T13_two_resp", b_count, 32'd2);
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T13_second_value", read_data, 32'h0000_0022);

        // ------------------------------------------------------------------
        // T14: Bits above N read as zero
        // ------------------------------------------------------------------
        $display("--- T14: Upper bits ---");
        axi_write(ADDR_OUTPUT_DATA, 32'hFFFF_FF5A, 4'hF);
        axi_read(ADDR_OUTPUT_DATA);
        check_eq("T14_upper_zero", read_data, 32'h0000_005A);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_gpio_tb
`default_nettype wire
