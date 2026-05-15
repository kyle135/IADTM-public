//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_i2c_tb.sv
// Module:      axim_i2c_tb
// Description: Directed testbench for the `axim_i2c` AXI4-Lite peripheral.
//
// Register map (32-bit word addresses, byte stride 4):
//   0x00  DEV_ADDR  -- 7-bit I2C device address  (R/W, [6:0])
//   0x04  WDATA     -- byte to write             (R/W, [7:0])
//   0x08  RDATA     -- captured read byte        (R only,  [7:0])
//   0x0C  CTRL      -- bit0=start, bit1=rw       (W1S/RW; start reads 0)
//   0x10  STATUS    -- bit0=busy, bit1=addr_ack, bit2=data_ack (R only)
//   0x14  IRQ       -- bit0=pending (W1C), bit1=enable (R/W)
//
// Test Plan:
//   T1:   Reset -- STATUS=idle, awready high, SCL=1 (idle).
//   T2:   DEV_ADDR R/W round-trip.
//   T3:   WDATA R/W round-trip.
//   T4:   CTRL.rw R/W round-trip; CTRL.start always reads 0.
//   T5:   I2C WRITE transaction: programmed (DEV_ADDR=0x50, WDATA=0xA5),
//         I2C monitor captures addr+data, slave ACKs both phases, master
//         records addr_ack=0 and data_ack=0.
//   T6:   I2C READ transaction: programmed (DEV_ADDR=0x50, rw=1), slave
//         ACKs address phase and drives 0x3C on SDA during data; verify
//         RDATA=0x3C; verify master sent MNACK (data_ack=1) on read.
//   T7:   Slave NACKs the address phase; verify addr_ack=1 and data_ack
//         flag is correct.
//   T8:   Read unmapped offset (0x100) -- rresp=SLVERR, rdata=0.
//   T9:   Write unmapped offset (0x100) -- bresp=SLVERR; DEV_ADDR unchanged.
//   T10:  Write to RDATA (mapped RO) -- bresp=OKAY; DEV_ADDR unchanged.
//   T11:  Write to STATUS (mapped RO) -- bresp=OKAY; DEV_ADDR unchanged.
//   T12:  IRQ enabled: pending sets on busy->idle; o_irq=1; W1C clears.
//   T13:  IRQ disabled: pending still sets, but o_irq stays 0 until enabled.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_i2c_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A       = 32;
    localparam int D       = 32;
    localparam int SCL_DIV = 4;

    // Register byte addresses
    localparam [A-1:0] ADDR_DEV_ADDR = 32'h0000_0000;
    localparam [A-1:0] ADDR_WDATA    = 32'h0000_0004;
    localparam [A-1:0] ADDR_RDATA    = 32'h0000_0008;
    localparam [A-1:0] ADDR_CTRL     = 32'h0000_000C;
    localparam [A-1:0] ADDR_STATUS   = 32'h0000_0010;
    localparam [A-1:0] ADDR_IRQ      = 32'h0000_0014;
    localparam [A-1:0] ADDR_UNMAPPED = 32'h0000_0100;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rstn = 1'b0;

    reg          s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    reg  [A-1:0] s_axi_awaddr  = '0;
    reg          s_axi_wvalid  = 1'b0;
    wire         s_axi_wready;
    reg  [D-1:0] s_axi_wdata   = '0;
    reg  [D/8-1:0] s_axi_wstrb = '1;
    wire         s_axi_bvalid;
    reg          s_axi_bready  = 1'b1;
    wire [1:0]   s_axi_bresp;
    reg          s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    reg  [A-1:0] s_axi_araddr  = '0;
    wire         s_axi_rvalid;
    reg          s_axi_rready  = 1'b1;
    wire [D-1:0] s_axi_rdata;
    wire [1:0]   s_axi_rresp;

    wire         scl;
    wire         sda;
    wire         irq;

    // Pull-up on the open-drain SDA bus
    pullup pu_sda(sda);

    // Slave-driven SDA strobe: when slave_drive_low=1 the TB pulls SDA low
    // (simulating a slave ACK or read-data bit 0); otherwise the line is
    // released. The wrapper's master driver is also tristate when oen=1, so
    // both drivers only ever drive 0 or Z; the pull-up returns the line high
    // when both release.
    reg          slave_drive_low = 1'b0;
    assign       sda = slave_drive_low ? 1'b0 : 1'bz;

    //-----------------------------------------------------------------------------------
    // Shared response/data registers
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data  = '0;
    reg [1:0]   read_resp  = 2'b00;
    reg [1:0]   write_resp = 2'b00;

    //-----------------------------------------------------------------------------------
    // I2C monitor state (snapshot of last transaction observed on the bus)
    //-----------------------------------------------------------------------------------
    reg [7:0]   mon_addr_byte = 8'hFF;
    reg [7:0]   mon_data_byte = 8'hFF;
    reg         mon_done      = 1'b0;

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    integer pass_count = 0;
    integer fail_count = 0;

    //-----------------------------------------------------------------------------------
    // Clock and timeout
    //-----------------------------------------------------------------------------------
    initial forever #5 clk = ~clk;
    initial begin : TIMEOUT
        #5ms;
        $display("[TIMEOUT] Test timed out at %0t", $realtime);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    axim_i2c
    #(  .A       ( A       ),
        .D       ( D       ),
        .SCL_DIV ( SCL_DIV ))
    u_dut
    (   .i_clk           ( clk           ),
        .i_rstn          ( rstn          ),
        .i_s_axi_awvalid ( s_axi_awvalid ),
        .o_s_axi_awready ( s_axi_awready ),
        .i_s_axi_awaddr  ( s_axi_awaddr  ),
        .i_s_axi_wvalid  ( s_axi_wvalid  ),
        .o_s_axi_wready  ( s_axi_wready  ),
        .i_s_axi_wdata   ( s_axi_wdata   ),
        .i_s_axi_wstrb   ( s_axi_wstrb   ),
        .o_s_axi_bvalid  ( s_axi_bvalid  ),
        .i_s_axi_bready  ( s_axi_bready  ),
        .o_s_axi_bresp   ( s_axi_bresp   ),
        .i_s_axi_arvalid ( s_axi_arvalid ),
        .o_s_axi_arready ( s_axi_arready ),
        .i_s_axi_araddr  ( s_axi_araddr  ),
        .o_s_axi_rvalid  ( s_axi_rvalid  ),
        .i_s_axi_rready  ( s_axi_rready  ),
        .o_s_axi_rdata   ( s_axi_rdata   ),
        .o_s_axi_rresp   ( s_axi_rresp   ),
        .o_scl           ( scl           ),
        .io_sda          ( sda           ),
        .o_irq           ( irq           ));

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write task
    //-----------------------------------------------------------------------------------
    task axi_write;
        input [A-1:0]   addr;
        input [D-1:0]   data;
        input [D/8-1:0] strb;
        begin
            @(posedge clk);
            s_axi_awaddr  <= addr;
            s_axi_awvalid <= 1'b1;
            s_axi_wdata   <= data;
            s_axi_wstrb   <= strb;
            s_axi_wvalid  <= 1'b1;
            @(posedge clk);
            while (!(s_axi_awready && s_axi_wready)) @(posedge clk);
            s_axi_awvalid <= 1'b0;
            s_axi_wvalid  <= 1'b0;
            @(posedge clk);
            while (!s_axi_bvalid) @(posedge clk);
            write_resp = s_axi_bresp;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI4-Lite read task
    //-----------------------------------------------------------------------------------
    task axi_read;
        input [A-1:0] addr;
        begin
            @(posedge clk);
            s_axi_araddr  <= addr;
            s_axi_arvalid <= 1'b1;
            @(posedge clk);
            while (!s_axi_arready) @(posedge clk);
            s_axi_arvalid <= 1'b0;
            @(posedge clk);
            while (!s_axi_rvalid) @(posedge clk);
            read_data = s_axi_rdata;
            read_resp = s_axi_rresp;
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
    // Poll STATUS.busy until it clears
    //-----------------------------------------------------------------------------------
    task wait_for_idle;
        begin
            axi_read(ADDR_STATUS);
            while (read_data[0] === 1'b1) begin
                repeat(64) @(posedge clk);
                axi_read(ADDR_STATUS);
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // I2C monitor task -- detect START, snoop address + data bytes on SCL
    // rising edges, then signal done. Resets monitor state on each call.
    //-----------------------------------------------------------------------------------
    task automatic i2c_monitor;
        integer i;
        begin
            mon_done      = 1'b0;
            mon_addr_byte = 8'hFF;
            mon_data_byte = 8'hFF;
            // Wait for true START: SDA falls while SCL=1
            begin : find_start
                forever begin
                    @(negedge sda);
                    if (scl === 1'b1) disable find_start;
                end
            end
            // Capture 8-bit address byte (7 addr + R/W)
            for (i = 7; i >= 0; i = i - 1) begin
                @(posedge scl);
                mon_addr_byte[i] = sda;
            end
            // ACK pulse goes by: wait for SCL high then low
            @(posedge scl); @(negedge scl);
            // Capture 8-bit data byte
            for (i = 7; i >= 0; i = i - 1) begin
                @(posedge scl);
                mon_data_byte[i] = sda;
            end
            mon_done = 1'b1;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Slave model: drives ACK low on the address-ACK and (optionally) data-ACK
    // bit positions during a write. For a read, also drives the data byte
    // (MSB-first) on SDA bits and then releases for the master's MNACK.
    //
    // Inputs:
    //   ack_addr  -- 1 = drive ACK low after address byte; 0 = NACK (release)
    //   ack_data  -- 1 = drive ACK low after master's write byte (writes only)
    //   read_byte -- byte to drive on SDA bits 7..0 during a read transaction
    //   is_read   -- 1 = read transaction (drive data bits + release ACK MNACK)
    //-----------------------------------------------------------------------------------
    task automatic slave_response;
        input        ack_addr;
        input        ack_data;
        input [7:0]  read_byte;
        input        is_read;
        integer      i;
        begin
            slave_drive_low = 1'b0;
            // Wait for START
            begin : find_start_sr
                forever begin
                    @(negedge sda);
                    if (scl === 1'b1) disable find_start_sr;
                end
            end
            // 8 address bits sampled on SCL rising; slave doesn't drive yet
            for (i = 0; i < 8; i = i + 1) @(posedge scl);
            // After 8th address bit, SCL falls -- slave drives ACK while SCL low
            @(negedge scl);
            if (ack_addr) slave_drive_low = 1'b1;   // pull SDA low for ACK
            // SCL rises (master samples ACK), then falls (slave releases)
            @(posedge scl);
            @(negedge scl);
            slave_drive_low = 1'b0;
            // Data byte:
            if (is_read) begin
                // Drive each data bit (MSB first) while SCL is low; master
                // samples on SCL rising. After bit 0, release for MNACK.
                for (i = 7; i >= 0; i = i - 1) begin
                    if (!read_byte[i]) slave_drive_low = 1'b1;
                    else               slave_drive_low = 1'b0;
                    @(posedge scl);     // master samples
                    @(negedge scl);     // master falls SCL; we change SDA for next bit
                end
                slave_drive_low = 1'b0;  // release for master MNACK
            end
            else begin
                // Master drives 8 bits; we just wait for them
                for (i = 0; i < 8; i = i + 1) @(posedge scl);
                @(negedge scl);
                if (ack_data) slave_drive_low = 1'b1;   // ACK the data byte
                @(posedge scl);
                @(negedge scl);
                slave_drive_low = 1'b0;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin : STIMULUS
        $timeformat(-9, 3, " ns", 12);
        $dumpfile("axim_i2c.vcd");
        $dumpvars(0, axim_i2c_tb);

        // ------------------------------------------------------------------
        // T1: Reset
        // ------------------------------------------------------------------
        $display("--- T1: Reset ---");
        rstn = 1'b0;
        repeat(8) @(posedge clk);
        rstn = 1'b1;
        @(posedge clk);
        axi_read(ADDR_STATUS);
        check_eq("T1_status_idle", read_data, 32'h0000_0000);
        check_eq("T1_scl_idle",    {31'b0, scl}, 32'h0000_0001);
        check_eq("T1_sda_idle",    {31'b0, sda}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T2: DEV_ADDR round-trip
        // ------------------------------------------------------------------
        $display("--- T2: DEV_ADDR write/read-back ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_read (ADDR_DEV_ADDR);
        check_eq("T2_dev_addr_rb", read_data, 32'h0000_0050);

        // ------------------------------------------------------------------
        // T3: WDATA round-trip
        // ------------------------------------------------------------------
        $display("--- T3: WDATA write/read-back ---");
        axi_write(ADDR_WDATA, 32'h0000_00A5, 4'b0001);
        axi_read (ADDR_WDATA);
        check_eq("T3_wdata_rb", read_data, 32'h0000_00A5);

        // ------------------------------------------------------------------
        // T4: CTRL.rw round-trip; CTRL.start reads as 0
        // ------------------------------------------------------------------
        $display("--- T4: CTRL.rw round-trip ---");
        axi_write(ADDR_CTRL, 32'h0000_0002, 4'b0001);    // rw=1, start=0
        axi_read (ADDR_CTRL);
        check_eq("T4_ctrl_rw_rb", read_data, 32'h0000_0002);
        // Clear back to write direction for upcoming tests
        axi_write(ADDR_CTRL, 32'h0000_0000, 4'b0001);
        axi_read (ADDR_CTRL);
        check_eq("T4_ctrl_reads_zero", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T5: I2C WRITE -- launch, monitor + slave run in parallel, check ACKs
        // ------------------------------------------------------------------
        $display("--- T5: I2C WRITE transaction ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_00A5, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0000, 4'b0001);  // rw=0 (write)
        fork
            i2c_monitor;
            slave_response(1'b1, 1'b1, 8'h00, 1'b0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                wait_for_idle;
            end
        join
        check_eq("T5_mon_addr",  {24'h0, mon_addr_byte[7:1]}, {24'h0, 7'h50});
        check_eq("T5_mon_rw",    {31'b0, mon_addr_byte[0]},   32'h0000_0000);
        check_eq("T5_mon_data",  {24'h0, mon_data_byte},      32'h0000_00A5);
        axi_read(ADDR_STATUS);
        check_eq("T5_addr_ack",  {30'b0, read_data[2:1]},     32'h0000_0000); // both ACKs = 0

        // ------------------------------------------------------------------
        // T6: I2C READ -- inject 0x3C on SDA, verify RDATA capture
        // ------------------------------------------------------------------
        $display("--- T6: I2C READ transaction ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        fork
            slave_response(1'b1, 1'b0, 8'h3C, 1'b1);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0003, 4'b0001);  // rw=1, start
                wait_for_idle;
            end
        join
        axi_read(ADDR_RDATA);
        check_eq("T6_rdata",   read_data, 32'h0000_003C);
        axi_read(ADDR_STATUS);
        // On a read, master MNACKs data => data_ack=1; address ACK=0 from slave.
        check_eq("T6_addr_ack", {31'b0, read_data[1]}, 32'h0000_0000);
        check_eq("T6_data_ack", {31'b0, read_data[2]}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T7: Slave NACKs the address phase
        // ------------------------------------------------------------------
        $display("--- T7: Slave NACKs the address ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0000, 4'b0001);  // write direction
        fork
            slave_response(1'b0, 1'b0, 8'h00, 1'b0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                wait_for_idle;
            end
        join
        axi_read(ADDR_STATUS);
        check_eq("T7_addr_ack_nack", {31'b0, read_data[1]}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T8: Read unmapped offset -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T8: Unmapped read returns SLVERR ---");
        axi_read(ADDR_UNMAPPED);
        check_eq("T8_unmapped_rresp", {30'b0, read_resp}, 32'h0000_0002);
        check_eq("T8_unmapped_rdata", read_data,          32'h0000_0000);

        // ------------------------------------------------------------------
        // T9: Write unmapped offset -> SLVERR; DEV_ADDR unchanged
        // ------------------------------------------------------------------
        $display("--- T9: Unmapped write returns SLVERR ---");
        begin
          reg [D-1:0] pre_dev;
          axi_read(ADDR_DEV_ADDR);
          pre_dev = read_data;
          axi_write(ADDR_UNMAPPED, 32'hDEAD_BEEF, 4'b1111);
          check_eq("T9_unmapped_bresp", {30'b0, write_resp}, 32'h0000_0002);
          axi_read(ADDR_DEV_ADDR);
          check_eq("T9_dev_addr_unchanged", read_data, pre_dev);
        end

        // ------------------------------------------------------------------
        // T10: Write to RDATA (mapped RO) -> OKAY; DEV_ADDR unchanged
        // ------------------------------------------------------------------
        $display("--- T10: RO write to RDATA ---");
        begin
          reg [D-1:0] pre_dev;
          axi_read(ADDR_DEV_ADDR);
          pre_dev = read_data;
          axi_write(ADDR_RDATA, 32'hFEED_FACE, 4'b1111);
          check_eq("T10_ro_bresp", {30'b0, write_resp}, 32'h0000_0000);
          axi_read(ADDR_DEV_ADDR);
          check_eq("T10_dev_addr_unchanged", read_data, pre_dev);
        end

        // ------------------------------------------------------------------
        // T11: Write to STATUS (mapped RO) -> OKAY; DEV_ADDR unchanged
        // ------------------------------------------------------------------
        $display("--- T11: RO write to STATUS ---");
        begin
          reg [D-1:0] pre_dev;
          axi_read(ADDR_DEV_ADDR);
          pre_dev = read_data;
          axi_write(ADDR_STATUS, 32'h0000_00FF, 4'b1111);
          check_eq("T11_ro_bresp", {30'b0, write_resp}, 32'h0000_0000);
          axi_read(ADDR_DEV_ADDR);
          check_eq("T11_dev_addr_unchanged", read_data, pre_dev);
        end

        // ------------------------------------------------------------------
        // T12: IRQ enabled
        // ------------------------------------------------------------------
        $display("--- T12: IRQ enabled, edge, clear ---");
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);   // W1C any stale pending
        axi_write(ADDR_IRQ, 32'h0000_0002, 4'b0001);   // enable=1
        repeat(4) @(posedge clk);
        check_eq("T12_irq_low_pre", {31'b0, irq}, 32'h0000_0000);
        // Run a quick write transaction to trigger an edge
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0022, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0000, 4'b0001);  // rw=0
        fork
            slave_response(1'b1, 1'b1, 8'h00, 1'b0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                wait_for_idle;
            end
        join
        repeat(2) @(posedge clk);
        check_eq("T12_irq_high_after", {31'b0, irq}, 32'h0000_0001);
        axi_read(ADDR_IRQ);
        check_eq("T12_irq_reg", read_data, 32'h0000_0003);
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);    // W1C
        @(posedge clk);
        check_eq("T12_irq_low_after_clear", {31'b0, irq}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T13: IRQ disabled -- pending still latches but masked
        // ------------------------------------------------------------------
        $display("--- T13: IRQ disabled, edge captures but masks ---");
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);   // clear pending
        axi_write(ADDR_IRQ, 32'h0000_0000, 4'b0001);   // pending=0, enable=0
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0033, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0000, 4'b0001);  // rw=0
        fork
            slave_response(1'b1, 1'b1, 8'h00, 1'b0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                wait_for_idle;
            end
        join
        repeat(2) @(posedge clk);
        check_eq("T13_irq_low_disabled", {31'b0, irq}, 32'h0000_0000);
        axi_read(ADDR_IRQ);
        check_eq("T13_irq_pending_set",  read_data, 32'h0000_0001);
        axi_write(ADDR_IRQ, 32'h0000_0002, 4'b0001);    // enable=1
        @(posedge clk);
        check_eq("T13_irq_high_on_enable", {31'b0, irq}, 32'h0000_0001);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_i2c_tb
`default_nettype wire
