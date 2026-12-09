//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_spi_tb.sv
// Module:      axim_spi_tb
// Description: Directed testbench for the `axim_spi` AXI4-Lite peripheral.
//
// Register map (32-bit word addresses, byte stride 4):
//   0x00  CMD       -- SPI command byte    (R/W, lower SC bits)
//   0x04  ADR       -- SPI address byte    (R/W, lower SA bits)
//   0x08  WDATA     -- SPI write data      (R/W, SD bits)
//   0x0C  RDATA     -- SPI captured rdata  (R only)
//   0x10  CTRL      -- bit0=start          (W1S, self-clearing; reads 0)
//   0x14  STATUS    -- bit0=busy           (R only)
//   0x18  CS_SEL    -- chip-select index   (R/W, [CSW-1:0])
//   0x1C  PHASE_EN  -- bit0=adr_en, bit1=dat_en (R/W, default 0x3)
//   0x20  IRQ       -- bit0=pending (W1C), bit1=enable (R/W)
//
// Test Plan:
//   T1:   Reset -- *ready de-asserted then asserted; STATUS=idle.
//   T2:   Write CMD; read back; verify round-trip.
//   T3:   Write ADR; read back; verify round-trip.
//   T4:   Write WDATA; read back; verify round-trip.
//   T5:   Full WRITE transaction; snoop MOSI; verify {cmd,adr,wdata}.
//   T6:   Full READ  transaction; inject MISO; verify RDATA capture.
//   T7:   Read unmapped offset (0x100) -- rresp=SLVERR, rdata=0.
//   T8:   Write unmapped offset (0x100) -- bresp=SLVERR; CMD unchanged.
//   T9:   Write to RDATA (mapped RO) -- bresp=OKAY; CMD unchanged.
//   T10:  Write to STATUS (mapped RO) -- bresp=OKAY; CMD unchanged.
//   T11:  Byte-strobe partial write to WDATA -- only byte 0 changes.
//   T12:  CTRL reads back as 0 (self-clearing start bit).
//   T13:  CS_SEL R/W round-trip.
//   T14:  Multi-slave CS: launch with CS_SEL=2; verify o_spi_cs[2] asserts
//         and others stay high during the transaction; all CS deassert idle.
//   T15:  PHASE_EN: skip ADR (adr_en=0); verify MOSI is just {cmd, wdata} (40 bits).
//   T16:  PHASE_EN: skip DATA (dat_en=0); verify MOSI is just {cmd, adr} (16 bits).
//   T17:  PHASE_EN: skip both (CMD-only); verify MOSI is just {cmd} (8 bits).
//   T18:  IRQ enabled: pending sets on busy->idle; o_irq=1; W1C clears; o_irq=0.
//   T19:  IRQ disabled: pending still sets, but o_irq stays 0 until enable=1.
//   T20:  CS_SEL out-of-range write (value >= NUM_CS, incl. aliasing values and
//         set upper bits): bresp=SLVERR, CS_SEL unchanged, o_spi_cs still follows
//         the previous selection.
//   T21:  Two CMD writes with BREADY held low: the second AW/W is not taken while the
//         first B is pending (AWREADY and WREADY low on every clock), both B responses arrive once BREADY rises, and the
//         second write's value is the one left in CMD.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_spi_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int SC              =   8;
    localparam int SA              =   8;
    localparam int SD              =  32;
    localparam int A               =  32;
    localparam int D               =  32;
    localparam int AXI_CLK_IN_MHZ  = 200;
    localparam int SPI_CLK_IN_MHZ  =  10;
    localparam int NUM_CS          =   4;
    localparam int CSW             = (NUM_CS > 1) ? $clog2(NUM_CS) : 1;
    localparam int TOTAL_BITS      = SC + SA + SD;  // 48

    // Register byte addresses
    localparam [A-1:0] ADDR_CMD      = 32'h0000_0000;
    localparam [A-1:0] ADDR_ADR      = 32'h0000_0004;
    localparam [A-1:0] ADDR_WDATA    = 32'h0000_0008;
    localparam [A-1:0] ADDR_RDATA    = 32'h0000_000C;
    localparam [A-1:0] ADDR_CTRL     = 32'h0000_0010;
    localparam [A-1:0] ADDR_STATUS   = 32'h0000_0014;
    localparam [A-1:0] ADDR_CS_SEL   = 32'h0000_0018;
    localparam [A-1:0] ADDR_PHASE_EN = 32'h0000_001C;
    localparam [A-1:0] ADDR_IRQ      = 32'h0000_0020;
    localparam [A-1:0] ADDR_UNMAPPED = 32'h0000_0100;

    // SPI command opcodes (match the DUT's internal localparams)
    localparam [SC-1:0] WRITE_CMD = 8'h01;
    localparam [SC-1:0] READ_CMD  = 8'h05;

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

    // SPI bus
    wire [NUM_CS-1:0] spi_cs;
    wire              spi_sclk;
    wire              spi_mosi;
    logic             spi_miso = 1'b0;
    wire              spi_dir;
    wire              irq;

    //-----------------------------------------------------------------------------------
    // Shared response/data registers (populated by axi_read / axi_write tasks)
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data  = '0;
    reg [1:0]   read_resp  = 2'b00;
    reg [1:0]   write_resp = 2'b00;

    //-----------------------------------------------------------------------------------
    // SPI MOSI bus-watcher -- accumulated on every posedge SPI_SCLK (MSB first).
    // The shift is from LSB upward: after N rising edges, the first-transmitted bit
    // is at mosi_sr[N-1] and the most recent is at mosi_sr[0].
    //-----------------------------------------------------------------------------------
    logic [TOTAL_BITS-1:0] mosi_sr = '0;
    integer                mosi_edge_count = 0;

    // `always` (not `always_ff`) because the test sequence below resets
    // mosi_edge_count to 0 between sub-tests; SV LRM forbids multi-drive
    // of an always_ff'd signal and vopt-7061 trips on it.
    always @(posedge spi_sclk) begin
        mosi_sr         <= {mosi_sr[TOTAL_BITS-2:0], spi_mosi};
        mosi_edge_count <= mosi_edge_count + 1;
    end

    //-----------------------------------------------------------------------------------
    // CS observer: sticky one-hot snapshot, captured while busy.
    //-----------------------------------------------------------------------------------
    logic [NUM_CS-1:0] cs_observed = '1;
    // Same reasoning: the test sequence below resets cs_observed to '1
    // between sub-tests, so this can't be always_ff.
    always @(posedge clk) begin
        if (!rst_n)               cs_observed <= '1;
        else if (spi_cs != '1)   cs_observed <= spi_cs; // grab the active pattern
    end

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock -- 1/AXI_CLK_IN_MHZ ns period (200 MHz default)
    //-----------------------------------------------------------------------------------
    initial forever #(500.0 / AXI_CLK_IN_MHZ) clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Timeout guard
    //-----------------------------------------------------------------------------------
    initial begin : TIMEOUT
        #1ms;
        $display("[TIMEOUT] Test timed out at %0t", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT (multi-CS instance: NUM_CS=4, default CPOL/CPHA=0)
    //-----------------------------------------------------------------------------------
    axim_spi
    #(  .AXI_CLK_IN_MHZ ( AXI_CLK_IN_MHZ ),
        .SPI_CLK_IN_MHZ ( SPI_CLK_IN_MHZ ),
        .SC             ( SC             ),
        .SA             ( SA             ),
        .SD             ( SD             ),
        .A              ( A              ),
        .D              ( D              ),
        .NUM_CS         ( NUM_CS         ))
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
        .o_spi_cs          ( spi_cs        ),
        .o_spi_sclk        ( spi_sclk      ),
        .o_spi_mosi        ( spi_mosi      ),
        .i_spi_miso        ( spi_miso      ),
        .o_spi_dir         ( spi_dir       ),
        .o_irq             ( irq           ));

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
              spi_cs, spi_sclk, spi_mosi, spi_dir,
              irq;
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
    // Poll STATUS.busy until it clears (transaction done)
    //-----------------------------------------------------------------------------------
    task wait_for_idle;
        begin
            axi_read(ADDR_STATUS);
            while (read_data[0] === 1'b1) begin
                repeat(8) @(cb);
                axi_read(ADDR_STATUS);
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Background: drive MISO MSB-first during the data phase of a READ. The mode-0 slave
    // launches each bit on a trailing (falling) SCLK edge, starting with the edge that
    // ends the prologue (cmd+adr edges); the master samples it on the next leading edge.
    //-----------------------------------------------------------------------------------
    task automatic inject_miso_after(input int prologue_edges, input logic [SD-1:0] miso_val);
        repeat(prologue_edges) @(posedge spi_sclk);
        for (int i = SD-1; i >= 0; i--) begin
            @(negedge spi_sclk);
            spi_miso = miso_val[i];
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns", 12);
        $dumpfile("axim_spi.vcd");
        $dumpvars(0, axim_spi_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rst_n = 1'b0;
        repeat(20) @(cb);
        rst_n = 1'b1;
        @(cb);
        $display("[INFO] Out of reset @%0t", $realtime);
        axi_read(ADDR_STATUS);
        check_eq("T1_status_idle", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T2: CMD round-trip
        // ------------------------------------------------------------------
        $display("--- T2: CMD write/read-back ---");
        axi_write(ADDR_CMD, 32'h0000_00A5, 4'b0001);
        axi_read (ADDR_CMD);
        check_eq("T2_cmd_rb", read_data, 32'h0000_00A5);

        // ------------------------------------------------------------------
        // T3: ADR round-trip
        // ------------------------------------------------------------------
        $display("--- T3: ADR write/read-back ---");
        axi_write(ADDR_ADR, 32'h0000_005A, 4'b0001);
        axi_read (ADDR_ADR);
        check_eq("T3_adr_rb", read_data, 32'h0000_005A);

        // ------------------------------------------------------------------
        // T4: WDATA round-trip
        // ------------------------------------------------------------------
        $display("--- T4: WDATA write/read-back ---");
        axi_write(ADDR_WDATA, 32'hDEAD_BEEF, 4'b1111);
        axi_read (ADDR_WDATA);
        check_eq("T4_wdata_rb", read_data, 32'hDEAD_BEEF);

        // ------------------------------------------------------------------
        // T5: WRITE transaction -- program registers, launch via CTRL, snoop MOSI
        // ------------------------------------------------------------------
        $display("--- T5: WRITE transaction (CMD=0x01) ---");
        axi_write(ADDR_CMD,   {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_ADR,   32'h0000_00AB,      4'b0001);
        axi_write(ADDR_WDATA, 32'h1234_5678,      4'b1111);
        axi_write(ADDR_CTRL,  32'h0000_0001,      4'b0001);  // start
        wait_for_idle;
        check_eq("T5_mosi_cmd",  {24'h0, mosi_sr[TOTAL_BITS-1 -: SC]}, {24'h0, WRITE_CMD});
        check_eq("T5_mosi_adr",  {24'h0, mosi_sr[SA+SD-1 -: SA]},     32'h0000_00AB);
        check_eq("T5_mosi_data", mosi_sr[SD-1:0],                     32'h1234_5678);

        // ------------------------------------------------------------------
        // T6: READ transaction -- inject MISO, launch, verify RDATA capture
        // ------------------------------------------------------------------
        $display("--- T6: READ transaction (CMD=0x05) ---");
        axi_write(ADDR_CMD, {24'h0, READ_CMD}, 4'b0001);
        axi_write(ADDR_ADR, 32'h0000_00CD,      4'b0001);
        fork
            inject_miso_after(SC + SA, 32'hCAFE_BABE);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                wait_for_idle;
            end
        join
        axi_read(ADDR_RDATA);
        check_eq("T6_rdata", read_data, 32'hCAFE_BABE);

        // ------------------------------------------------------------------
        // T7: Read unmapped offset -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T7: Unmapped read returns SLVERR ---");
        axi_read(ADDR_UNMAPPED);
        check_eq("T7_unmapped_rresp", {30'b0, read_resp}, 32'h0000_0002);
        check_eq("T7_unmapped_rdata", read_data,         32'h0000_0000);

        // ------------------------------------------------------------------
        // T8: Write unmapped offset -> SLVERR; CMD unchanged
        // ------------------------------------------------------------------
        $display("--- T8: Unmapped write returns SLVERR ---");
        begin
          reg [D-1:0] pre_cmd;
          axi_read(ADDR_CMD);
          pre_cmd = read_data;
          axi_write(ADDR_UNMAPPED, 32'hDEAD_BEEF, 4'b1111);
          check_eq("T8_unmapped_bresp", {30'b0, write_resp}, 32'h0000_0002);
          axi_read(ADDR_CMD);
          check_eq("T8_cmd_unchanged", read_data, pre_cmd);
        end

        // ------------------------------------------------------------------
        // T9: Write to RDATA (mapped RO) -> OKAY; CMD unchanged
        // ------------------------------------------------------------------
        $display("--- T9: RO write to RDATA ---");
        begin
          reg [D-1:0] pre_cmd;
          axi_read(ADDR_CMD);
          pre_cmd = read_data;
          axi_write(ADDR_RDATA, 32'hFEED_FACE, 4'b1111);
          check_eq("T9_ro_bresp", {30'b0, write_resp}, 32'h0000_0000);
          axi_read(ADDR_CMD);
          check_eq("T9_cmd_unchanged", read_data, pre_cmd);
        end

        // ------------------------------------------------------------------
        // T10: Write to STATUS (mapped RO) -> OKAY; CMD unchanged
        // ------------------------------------------------------------------
        $display("--- T10: RO write to STATUS ---");
        begin
          reg [D-1:0] pre_cmd;
          axi_read(ADDR_CMD);
          pre_cmd = read_data;
          axi_write(ADDR_STATUS, 32'h0000_00FF, 4'b1111);
          check_eq("T10_ro_bresp", {30'b0, write_resp}, 32'h0000_0000);
          axi_read(ADDR_CMD);
          check_eq("T10_cmd_unchanged", read_data, pre_cmd);
        end

        // ------------------------------------------------------------------
        // T11: Byte-strobe partial write to WDATA -> only byte 0 changes
        // ------------------------------------------------------------------
        $display("--- T11: WDATA partial byte-strobe ---");
        axi_write(ADDR_WDATA, 32'hFFFF_FFFF, 4'b1111);  // baseline
        axi_write(ADDR_WDATA, 32'h0000_0055, 4'b0001);  // byte 0 only
        axi_read (ADDR_WDATA);
        check_eq("T11_partial_strobe", read_data, 32'hFFFF_FF55);

        // ------------------------------------------------------------------
        // T12: CTRL reads back as 0 (self-clearing start bit)
        // ------------------------------------------------------------------
        $display("--- T12: CTRL reads as 0 ---");
        axi_read(ADDR_CTRL);
        check_eq("T12_ctrl_reads_zero", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T13: CS_SEL R/W round-trip
        // ------------------------------------------------------------------
        $display("--- T13: CS_SEL R/W round-trip ---");
        axi_write(ADDR_CS_SEL, 32'h0000_0002, 4'b0001);
        axi_read (ADDR_CS_SEL);
        check_eq("T13_cs_sel_rb", read_data, 32'h0000_0002);

        // ------------------------------------------------------------------
        // T14: Multi-slave CS: launch with CS_SEL=2; verify only o_spi_cs[2]
        // asserts during the transaction; all CS deasserted after IDLE.
        // ------------------------------------------------------------------
        $display("--- T14: o_spi_cs vector with CS_SEL=2 ---");
        // Set CS_SEL=2 (already done in T13), do a WRITE transaction
        axi_write(ADDR_CMD,   {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_ADR,   32'h0000_0011,      4'b0001);
        axi_write(ADDR_WDATA, 32'hA5A5_A5A5,      4'b1111);
        cs_observed = '1; // reset observer
        axi_write(ADDR_CTRL,  32'h0000_0001,      4'b0001);
        wait_for_idle;
        // While busy, cs_observed should have captured 4'b1011 (CS[2] low, others high)
        check_eq("T14_cs_active_pattern", {28'h0, cs_observed}, 32'h0000_000B);
        // After idle, all CS lines are deasserted
        @(cb);
        check_eq("T14_cs_idle_pattern",   {28'h0, cb.spi_cs},      32'h0000_000F);
        // Restore CS_SEL=0 for subsequent tests
        axi_write(ADDR_CS_SEL, 32'h0000_0000, 4'b0001);

        // ------------------------------------------------------------------
        // T15: PHASE_EN -- skip ADR phase (adr_en=0, dat_en=1)
        // After 40 bits transmitted, mosi_sr[39:32] = cmd, mosi_sr[31:0] = wdata
        // ------------------------------------------------------------------
        $display("--- T15: PHASE_EN skip ADR (40-bit MOSI) ---");
        axi_write(ADDR_PHASE_EN, 32'h0000_0002, 4'b0001);  // adr_en=0, dat_en=1
        axi_write(ADDR_CMD,      {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_WDATA,    32'h1122_3344,      4'b1111);
        mosi_edge_count = 0;
        axi_write(ADDR_CTRL,     32'h0000_0001,      4'b0001);
        wait_for_idle;
        check_eq("T15_edges",     mosi_edge_count, SC + SD);
        check_eq("T15_mosi_cmd",  {24'h0, mosi_sr[SC+SD-1 -: SC]}, {24'h0, WRITE_CMD});
        check_eq("T15_mosi_data", mosi_sr[SD-1:0],                 32'h1122_3344);

        // ------------------------------------------------------------------
        // T16: PHASE_EN -- skip DATA phase (adr_en=1, dat_en=0)
        // After 16 bits transmitted, mosi_sr[15:8] = cmd, mosi_sr[7:0] = adr
        // ------------------------------------------------------------------
        $display("--- T16: PHASE_EN skip DATA (16-bit MOSI) ---");
        axi_write(ADDR_PHASE_EN, 32'h0000_0001, 4'b0001);  // adr_en=1, dat_en=0
        axi_write(ADDR_CMD,      {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_ADR,      32'h0000_0099,      4'b0001);
        mosi_edge_count = 0;
        axi_write(ADDR_CTRL,     32'h0000_0001,      4'b0001);
        wait_for_idle;
        check_eq("T16_edges",    mosi_edge_count,                  SC + SA);
        check_eq("T16_mosi_cmd", {24'h0, mosi_sr[SC+SA-1 -: SC]},  {24'h0, WRITE_CMD});
        check_eq("T16_mosi_adr", {24'h0, mosi_sr[SA-1:0]},         32'h0000_0099);

        // ------------------------------------------------------------------
        // T17: PHASE_EN -- skip BOTH (CMD-only, 8-bit MOSI)
        // ------------------------------------------------------------------
        $display("--- T17: PHASE_EN CMD-only (8-bit MOSI) ---");
        axi_write(ADDR_PHASE_EN, 32'h0000_0000, 4'b0001);  // adr_en=0, dat_en=0
        axi_write(ADDR_CMD,      32'h0000_0077,      4'b0001);
        mosi_edge_count = 0;
        axi_write(ADDR_CTRL,     32'h0000_0001,      4'b0001);
        wait_for_idle;
        check_eq("T17_edges",    mosi_edge_count,           SC);
        check_eq("T17_mosi_cmd", {24'h0, mosi_sr[SC-1:0]},  32'h0000_0077);
        // Restore full-transaction defaults for the IRQ tests below
        axi_write(ADDR_PHASE_EN, 32'h0000_0003, 4'b0001);

        // ------------------------------------------------------------------
        // T18: IRQ enabled -- pending sets on busy->idle; o_irq=1; W1C clears.
        // ------------------------------------------------------------------
        $display("--- T18: IRQ enabled, edge, clear ---");
        // Clear any pre-existing pending bit from earlier transactions
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);  // W1C bit0
        // Enable the interrupt
        axi_write(ADDR_IRQ, 32'h0000_0002, 4'b0001);  // pending=0, enable=1
        // After the W1C+enable above the master is idle (no pending edge yet)
        repeat(4) @(cb);
        check_eq("T18_irq_low_pre", {31'h0, cb.irq}, 32'h0000_0000);
        // Run a transaction and check that o_irq rises at IDLE
        axi_write(ADDR_CMD,   {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_WDATA, 32'hBEEF_CAFE,      4'b1111);
        axi_write(ADDR_CTRL,  32'h0000_0001,      4'b0001);
        wait_for_idle;
        repeat(2) @(cb);
        check_eq("T18_irq_high_after", {31'h0, cb.irq}, 32'h0000_0001);
        // Verify IRQ register reads back pending=1, enable=1
        axi_read(ADDR_IRQ);
        check_eq("T18_irq_reg", read_data, 32'h0000_0003);
        // Clear pending via W1C
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);  // write 1 to clear
        @(cb);
        check_eq("T18_irq_low_after_clear", {31'h0, cb.irq}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T19: IRQ disabled -- pending still sets, but o_irq stays 0 until enabled.
        // ------------------------------------------------------------------
        $display("--- T19: IRQ disabled, edge captures but masks ---");
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);  // clear pending
        axi_write(ADDR_IRQ, 32'h0000_0000, 4'b0001);  // pending=0, enable=0
        axi_write(ADDR_CMD,   {24'h0, WRITE_CMD}, 4'b0001);
        axi_write(ADDR_WDATA, 32'h1357_9BDF,      4'b1111);
        axi_write(ADDR_CTRL,  32'h0000_0001,      4'b0001);
        wait_for_idle;
        repeat(2) @(cb);
        check_eq("T19_irq_low_disabled", {31'h0, cb.irq}, 32'h0000_0000);
        axi_read(ADDR_IRQ);
        check_eq("T19_irq_pending_set",  read_data, 32'h0000_0001);
        // Enable now -- IRQ should immediately assert because pending is sticky
        axi_write(ADDR_IRQ, 32'h0000_0002, 4'b0001);  // pending=0(no-op), enable=1
        @(cb);
        check_eq("T19_irq_high_on_enable", {31'h0, cb.irq}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T20: CS_SEL out-of-range write -> SLVERR; register unchanged.
        // NUM_CS=4, so 0..3 are valid; 4 would alias to 0 if only [CSW-1:0] were checked.
        // ------------------------------------------------------------------
        $display("--- T20: CS_SEL out-of-range write ---");
        axi_write(ADDR_CS_SEL, NUM_CS - 1, 4'b0001);                // highest valid index
        check_eq("T20_valid_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_valid_rb",    read_data,           NUM_CS - 1);
        axi_write(ADDR_CS_SEL, NUM_CS, 4'b0001);                    // first invalid index
        check_eq("T20_eq_ncs_bresp", {30'b0, write_resp}, 32'h0000_0002);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_eq_ncs_rb",    read_data,           NUM_CS - 1);
        axi_write(ADDR_CS_SEL, 32'h0000_0102, 4'b1111);             // low bits valid, upper bits set
        check_eq("T20_upper_bresp", {30'b0, write_resp}, 32'h0000_0002);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_upper_rb",    read_data,           NUM_CS - 1);
        axi_write(ADDR_CS_SEL, 32'hFFFF_FFFF, 4'b1111);
        check_eq("T20_all_ones_bresp", {30'b0, write_resp}, 32'h0000_0002);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_all_ones_rb",    read_data,           NUM_CS - 1);
        axi_write(ADDR_CS_SEL, 32'h0000_0007, 4'b0000);             // no byte strobes: no write
        check_eq("T20_nostrobe_bresp", {30'b0, write_resp}, 32'h0000_0000);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_nostrobe_rb",    read_data,           NUM_CS - 1);
        // The surviving selection still drives the chip-select vector.
        cs_observed = '1;
        axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
        wait_for_idle;
        check_eq("T20_cs_active_pattern", {28'h0, cs_observed}, 32'h0000_0007);
        axi_write(ADDR_CS_SEL, 32'h0000_0000, 4'b0001);
        axi_read (ADDR_CS_SEL);
        check_eq("T20_restore_rb", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // Summary
        // ------------------------------------------------------------------
        // ------------------------------------------------------------------
        // T21: Second write while the first B is pending (one write in flight)
        // ------------------------------------------------------------------
        $display("--- T21: Write with B pending ---");
        begin : T21
            integer b_count, k, aw_seen, w_seen;
            s_axi_bready <= 1'b0;
            axi_write(ADDR_CMD, 32'h0000_0011, 4'hF);              // returns at BVALID
            @(cb);
            s_axi_awaddr  <= ADDR_CMD;
            s_axi_wdata   <= 32'h0000_0022;
            s_axi_wstrb   <= 4'hF;
            s_axi_awvalid <= 1'b1;
            s_axi_wvalid  <= 1'b1;
            aw_seen = 0; w_seen = 0;                               // every clock of the hold-off window
            repeat (6) begin
                @(cb);
                if (cb.s_axi_awready) aw_seen = aw_seen + 1;
                if (cb.s_axi_wready)  w_seen  = w_seen + 1;
            end
            check_eq("T21_aw_held_off", aw_seen, 32'h0);
            check_eq("T21_w_held_off",  w_seen,  32'h0);
            b_count = 0;
            s_axi_bready <= 1'b1;
            for (k = 0; k < 20; k = k + 1) begin
                @(cb);
                if (cb.s_axi_bvalid) b_count = b_count + 1;        // bready is high
                if (cb.s_axi_awready && s_axi_awvalid) s_axi_awvalid <= 1'b0;
                if (cb.s_axi_wready  && s_axi_wvalid)  s_axi_wvalid  <= 1'b0;
            end
            check_eq("T21_two_resp", b_count, 32'd2);
            axi_read(ADDR_CMD);
            check_eq("T21_second_value", read_data, 32'h0000_0022);
        end

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_spi_tb
`default_nettype wire
