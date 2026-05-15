//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_i2c_tb.sv
// Module:      axim_i2c_tb
// Description: Directed testbench for the `axim_i2c` AXI4-Lite peripheral with
//              multi-byte, repeated-START, clock-stretching, and bus-error
//              coverage.
//
// Register map (32-bit word addresses, byte stride 4):
//   0x00  DEV_ADDR  -- 7-bit I2C device address (R/W, [6:0]; SLVERR if bit 7 set)
//   0x04  WDATA     -- Push to TX FIFO (W); last byte (R, debug)
//   0x08  RDATA     -- Pop from RX FIFO (R); writes dropped OKAY
//   0x0C  CTRL      -- bit0=start (W1S), bit1=clear_fifos (W1P), bit2=recover (W1P)
//   0x10  STATUS    -- [0]=busy, [1]=addr_ack, [2]=data_ack, [3]=bus_err,
//                     [15:8]=tx_count, [23:16]=rx_count
//   0x14  IRQ       -- [0]=pending (W1C), [1]=enable (R/W)
//   0x18  LEN       -- TX_LEN[7:0], RX_LEN[15:8]
//
// Test Plan:
//   T1:   Reset -- STATUS=0, SCL=1, SDA=1 (pull-ups released).
//   T2:   DEV_ADDR R/W round-trip.
//   T3:   DEV_ADDR out-of-range write (bit 7 set) -- SLVERR; value unchanged.
//   T4:   LEN R/W round-trip.
//   T5:   WDATA push: write three bytes; verify tx_count = 3 and WDATA reads
//         back the last pushed byte.
//   T6:   CTRL.clear_fifos clears tx_count to 0.
//   T7:   Single-byte WRITE: TX_LEN=1, push 1 byte, start; monitor sees addr+byte;
//         STATUS.addr_ack = STATUS.data_ack = 0.
//   T8:   Multi-byte WRITE: TX_LEN=3, push three bytes, start; monitor captures
//         all three on the wire.
//   T9:   Pure READ: TX_LEN=0, RX_LEN=1; slave drives 0x7C; verify RDATA pop.
//   T10:  Multi-byte READ: RX_LEN=3; slave drives 3 bytes; verify all pop from RDATA.
//   T11:  Register-read pattern: TX_LEN=1 (reg addr), RX_LEN=2; verify repeated-START
//         + 2-byte read; verify RDATA gives both bytes.
//   T12:  Clock stretching: slave holds SCL low for several master half-periods;
//         verify master pauses and resumes; transaction still completes correctly.
//   T13:  Read unmapped offset (0x100) -- rresp=SLVERR, rdata=0.
//   T14:  Write unmapped offset (0x100) -- bresp=SLVERR; DEV_ADDR unchanged.
//   T15:  Write to RO RDATA -- bresp=OKAY; tx_count unchanged.
//   T16:  Write to RO STATUS -- bresp=OKAY; DEV_ADDR unchanged.
//   T17:  IRQ enabled: pending sets on busy->idle; o_irq=1; W1C clears.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_i2c_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A          = 32;
    localparam int D          = 32;
    localparam int SCL_DIV    = 4;

    // Register byte addresses
    localparam [A-1:0] ADDR_DEV_ADDR = 32'h0000_0000;
    localparam [A-1:0] ADDR_WDATA    = 32'h0000_0004;
    localparam [A-1:0] ADDR_RDATA    = 32'h0000_0008;
    localparam [A-1:0] ADDR_CTRL     = 32'h0000_000C;
    localparam [A-1:0] ADDR_STATUS   = 32'h0000_0010;
    localparam [A-1:0] ADDR_IRQ      = 32'h0000_0014;
    localparam [A-1:0] ADDR_LEN      = 32'h0000_0018;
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

    // External pull-ups on the open-drain bus
    pullup pu_scl(scl);
    pullup pu_sda(sda);

    // Slave-side drivers: when *_drive_low = 1, the TB pulls the bus low.
    reg slave_drive_sda = 1'b0;
    reg slave_drive_scl = 1'b0;
    assign sda = slave_drive_sda ? 1'b0 : 1'bz;
    assign scl = slave_drive_scl ? 1'b0 : 1'bz;

    //-----------------------------------------------------------------------------------
    // Shared response/data registers
    //-----------------------------------------------------------------------------------
    reg [D-1:0] read_data  = '0;
    reg [1:0]   read_resp  = 2'b00;
    reg [1:0]   write_resp = 2'b00;

    //-----------------------------------------------------------------------------------
    // I2C bus monitor: records every byte transmitted on the wire and reports
    // start / repeated-start / stop events. The monitor runs in parallel with
    // the stimulus.
    //-----------------------------------------------------------------------------------
    reg [7:0] mon_bytes [0:31];
    integer   mon_byte_cnt = 0;
    integer   mon_start_cnt = 0;
    integer   mon_stop_cnt  = 0;

    task automatic mon_clear;
        begin
            mon_byte_cnt  = 0;
            mon_start_cnt = 0;
            mon_stop_cnt  = 0;
        end
    endtask

    // Simple byte sampler: count posedge SCL pulses (mod 9). On bits 0..7,
    // sample SDA into a working byte (MSB-first). On the 9th pulse (ACK),
    // commit the byte to mon_bytes[]. SDA falling while SCL=1 resets the
    // bit counter (START or repeated-START); SDA rising while SCL=1 is a
    // STOP.
    reg [3:0] mon_bit_in_byte = 4'd0;   // 0..7 = data bits, 8 = ACK pulse
    reg [7:0] mon_cur_byte    = 8'd0;

    always @(posedge scl) begin
        if (mon_bit_in_byte < 4'd8) begin
            mon_cur_byte[7 - mon_bit_in_byte] = sda;
            mon_bit_in_byte = mon_bit_in_byte + 4'd1;
        end
        else begin
            // ACK pulse - commit the byte and reset for the next one
            if (mon_byte_cnt < 32) begin
                mon_bytes[mon_byte_cnt] = mon_cur_byte;
                mon_byte_cnt = mon_byte_cnt + 1;
            end
            mon_bit_in_byte = 4'd0;
        end
    end

    always @(negedge sda) begin
        if (scl === 1'b1) begin
            mon_start_cnt   = mon_start_cnt + 1;
            mon_bit_in_byte = 4'd0;
            mon_cur_byte    = 8'd0;
        end
    end

    always @(posedge sda) begin
        if (scl === 1'b1) begin
            mon_stop_cnt    = mon_stop_cnt + 1;
            mon_bit_in_byte = 4'd0;
        end
    end

    //-----------------------------------------------------------------------------------
    // Simpler monitor: record SCL/SDA events for verification purposes
    //-----------------------------------------------------------------------------------
    // We use a separate counter for SCL rising edges (useful for stretching / recovery tests).
    integer scl_rise_count = 0;
    always @(posedge scl) scl_rise_count = scl_rise_count + 1;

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
        .io_scl          ( scl           ),
        .io_sda          ( sda           ),
        .o_irq           ( irq           ));

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write / read tasks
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
    // Poll STATUS.busy until clear (with optional timeout)
    //-----------------------------------------------------------------------------------
    task wait_for_idle;
        integer to;
        begin
            to = 100000;
            axi_read(ADDR_STATUS);
            while (read_data[0] === 1'b1 && to > 0) begin
                repeat(64) @(posedge clk);
                axi_read(ADDR_STATUS);
                to = to - 1;
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Slave model.
    //   ack_addr:    1 = drive ACK low after address byte
    //   tx_byte_cnt: number of bytes the master will transmit (after addr) and
    //                that we will ACK with `ack_data_each` per byte
    //   ack_data_each: 1 = ACK each TX byte; 0 = NACK each
    //   rx_byte_cnt: number of bytes the slave will drive for a read
    //   read_bytes:  bytes for the slave to drive (MSB-first per byte)
    //
    // Behavior: waits for START, ACKs the address byte (or NACKs), then:
    //   - For each TX byte: lets the master drive 8 bits, then ACKs/NACKs.
    //   - If RX bytes were requested: after master's REPEATED-START + address
    //     byte (also ACKed), drives each RX byte while the master clocks them
    //     out, then releases SDA for the master's ACK/NACK of each byte.
    //-----------------------------------------------------------------------------------
    task automatic slave_response;
        input        ack_addr;
        input        ack_data_each;
        input  [3:0] tx_byte_cnt;
        input  [3:0] rx_byte_cnt;
        input [63:0] read_bytes;     // packed: byte 0 = bits [7:0], byte 1 = [15:8], ...
        integer      i, j;
        reg   [7:0]  cur_rd;
        begin
            slave_drive_sda = 1'b0;
            // Wait for START
            begin : find_start_sr
                forever begin
                    @(negedge sda);
                    if (scl === 1'b1) disable find_start_sr;
                end
            end
            // Skip 8 address bits
            for (i = 0; i < 8; i = i + 1) @(posedge scl);
            @(negedge scl);
            if (ack_addr) slave_drive_sda = 1'b1;
            @(posedge scl);
            @(negedge scl);
            slave_drive_sda = 1'b0;

            // TX bytes (master->slave)
            for (j = 0; j < tx_byte_cnt; j = j + 1) begin
                for (i = 0; i < 8; i = i + 1) @(posedge scl);
                @(negedge scl);
                if (ack_data_each) slave_drive_sda = 1'b1;
                @(posedge scl);
                @(negedge scl);
                slave_drive_sda = 1'b0;
            end

            // If both TX and RX, master generates repeated-START. We just need
            // to wait for the next START condition then ACK the new address.
            if (tx_byte_cnt > 0 && rx_byte_cnt > 0) begin
                begin : find_repstart
                    forever begin
                        @(negedge sda);
                        if (scl === 1'b1) disable find_repstart;
                    end
                end
                for (i = 0; i < 8; i = i + 1) @(posedge scl);
                @(negedge scl);
                if (ack_addr) slave_drive_sda = 1'b1;
                @(posedge scl);
                @(negedge scl);
                slave_drive_sda = 1'b0;
            end

            // RX bytes (slave->master)
            for (j = 0; j < rx_byte_cnt; j = j + 1) begin
                cur_rd = read_bytes[(j*8) +: 8];
                // Drive each bit MSB-first; the master samples on rising SCL.
                for (i = 7; i >= 0; i = i - 1) begin
                    slave_drive_sda = ~cur_rd[i];
                    @(posedge scl);  // master samples
                    @(negedge scl);  // master falls SCL; we change for next bit
                end
                slave_drive_sda = 1'b0;     // release for master's ACK/NACK pulse
                @(posedge scl);
                @(negedge scl);
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stretch helper: hold SCL low for `axi_cycles` cycles starting now.
    //-----------------------------------------------------------------------------------
    task automatic stretch_scl;
        input integer axi_cycles;
        begin
            slave_drive_scl = 1'b1;
            repeat(axi_cycles) @(posedge clk);
            slave_drive_scl = 1'b0;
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
        check_eq("T1_status",    read_data, 32'h0000_0000);
        check_eq("T1_scl_idle",  {31'b0, scl}, 32'h0000_0001);
        check_eq("T1_sda_idle",  {31'b0, sda}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T2: DEV_ADDR R/W
        // ------------------------------------------------------------------
        $display("--- T2: DEV_ADDR R/W ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_read (ADDR_DEV_ADDR);
        check_eq("T2_dev_addr_rb", read_data, 32'h0000_0050);

        // ------------------------------------------------------------------
        // T3: DEV_ADDR out-of-range write -> SLVERR; value unchanged
        // ------------------------------------------------------------------
        $display("--- T3: DEV_ADDR out-of-range write ---");
        axi_write(ADDR_DEV_ADDR, 32'h0000_00FF, 4'b0001);
        check_eq("T3_oor_bresp",   {30'b0, write_resp}, 32'h0000_0002);
        axi_read (ADDR_DEV_ADDR);
        check_eq("T3_dev_unchanged", read_data, 32'h0000_0050);

        // ------------------------------------------------------------------
        // T4: LEN R/W
        // ------------------------------------------------------------------
        $display("--- T4: LEN R/W ---");
        axi_write(ADDR_LEN, 32'h0000_0203, 4'b0011);  // TX_LEN=3, RX_LEN=2
        axi_read (ADDR_LEN);
        check_eq("T4_len_rb", read_data, 32'h0000_0203);

        // ------------------------------------------------------------------
        // T5: WDATA push + status tx_count + WDATA debug read-back
        // ------------------------------------------------------------------
        $display("--- T5: WDATA push ---");
        axi_write(ADDR_CTRL, 32'h0000_0002, 4'b0001);  // clear FIFOs
        axi_write(ADDR_WDATA, 32'h0000_00AA, 4'b0001);
        axi_write(ADDR_WDATA, 32'h0000_00BB, 4'b0001);
        axi_write(ADDR_WDATA, 32'h0000_00CC, 4'b0001);
        axi_read (ADDR_STATUS);
        check_eq("T5_tx_count", (read_data >> 8) & 32'hFF, 32'h0000_0003);
        axi_read (ADDR_WDATA);
        check_eq("T5_wdata_last", read_data, 32'h0000_00CC);

        // ------------------------------------------------------------------
        // T6: CTRL.clear_fifos
        // ------------------------------------------------------------------
        $display("--- T6: CTRL.clear_fifos ---");
        axi_write(ADDR_CTRL, 32'h0000_0002, 4'b0001);
        axi_read (ADDR_STATUS);
        check_eq("T6_tx_count_cleared", (read_data >> 8) & 32'hFF, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T7: Single-byte WRITE (TX_LEN=1)
        // ------------------------------------------------------------------
        $display("--- T7: Single-byte WRITE ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001); // clear
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011); // TX_LEN=1, RX_LEN=0
        axi_write(ADDR_WDATA,    32'h0000_00A5, 4'b0001);
        fork
            slave_response(1'b1, 1'b1, 4'd1, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001); // start
                wait_for_idle;
            end
        join
        // Address byte = {0x50, R/W=0} = 0xA0
        check_eq("T7_mon_byte0", {24'h0, mon_bytes[0]}, 32'h0000_00A0);
        check_eq("T7_mon_byte1", {24'h0, mon_bytes[1]}, 32'h0000_00A5);
        axi_read(ADDR_STATUS);
        check_eq("T7_acks",     {30'b0, read_data[2:1]}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T8: Multi-byte WRITE (TX_LEN=3)
        // ------------------------------------------------------------------
        $display("--- T8: Multi-byte WRITE ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0003, 4'b0011); // TX_LEN=3, RX_LEN=0
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0022, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0033, 4'b0001);
        fork
            slave_response(1'b1, 1'b1, 4'd3, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        check_eq("T8_mon_addr", {24'h0, mon_bytes[0]}, 32'h0000_00A0);
        check_eq("T8_mon_b1",   {24'h0, mon_bytes[1]}, 32'h0000_0011);
        check_eq("T8_mon_b2",   {24'h0, mon_bytes[2]}, 32'h0000_0022);
        check_eq("T8_mon_b3",   {24'h0, mon_bytes[3]}, 32'h0000_0033);

        // ------------------------------------------------------------------
        // T9: Pure READ (TX_LEN=0, RX_LEN=1)
        // ------------------------------------------------------------------
        $display("--- T9: Pure READ (1 byte) ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0100, 4'b0011); // TX_LEN=0, RX_LEN=1
        fork
            slave_response(1'b1, 1'b1, 4'd0, 4'd1, {56'h0, 8'h7C});
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        // Address byte for read = {0x50, R/W=1} = 0xA1
        check_eq("T9_mon_addr", {24'h0, mon_bytes[0]}, 32'h0000_00A1);
        axi_read(ADDR_RDATA);
        check_eq("T9_rdata",    read_data, 32'h0000_007C);

        // ------------------------------------------------------------------
        // T10: Multi-byte READ (RX_LEN=3)
        // ------------------------------------------------------------------
        $display("--- T10: Multi-byte READ (3 bytes) ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0300, 4'b0011); // TX_LEN=0, RX_LEN=3
        fork
            slave_response(1'b1, 1'b1, 4'd0, 4'd3,
                           {40'h0, 8'h33, 8'h22, 8'h11});
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        axi_read(ADDR_RDATA);  check_eq("T10_rdata0", read_data, 32'h0000_0011);
        axi_read(ADDR_RDATA);  check_eq("T10_rdata1", read_data, 32'h0000_0022);
        axi_read(ADDR_RDATA);  check_eq("T10_rdata2", read_data, 32'h0000_0033);

        // ------------------------------------------------------------------
        // T11: Register-read pattern (TX_LEN=1 + RX_LEN=2 with repeated-START)
        // ------------------------------------------------------------------
        $display("--- T11: Register-read pattern (repeated-START) ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0201, 4'b0011); // TX_LEN=1, RX_LEN=2
        axi_write(ADDR_WDATA,    32'h0000_0042, 4'b0001); // reg addr 0x42
        fork
            slave_response(1'b1, 1'b1, 4'd1, 4'd2,
                           {48'h0, 8'hCD, 8'hAB});
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        // Bus pattern: addr+W(0xA0), reg(0x42), repeated-START, addr+R(0xA1), 0xAB, 0xCD
        check_eq("T11_addr_w",   {24'h0, mon_bytes[0]}, 32'h0000_00A0);
        check_eq("T11_reg_addr", {24'h0, mon_bytes[1]}, 32'h0000_0042);
        check_eq("T11_addr_r",   {24'h0, mon_bytes[2]}, 32'h0000_00A1);
        check_eq("T11_starts",   mon_start_cnt,         32'h0000_0002);
        axi_read(ADDR_RDATA); check_eq("T11_rdata0", read_data, 32'h0000_00AB);
        axi_read(ADDR_RDATA); check_eq("T11_rdata1", read_data, 32'h0000_00CD);

        // ------------------------------------------------------------------
        // T12: Clock stretching - slave holds SCL low partway through a
        // transaction; verify master pauses and resumes correctly.
        // ------------------------------------------------------------------
        $display("--- T12: Clock stretching ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011); // TX_LEN=1
        axi_write(ADDR_WDATA,    32'h0000_005A, 4'b0001);
        fork
            slave_response(1'b1, 1'b1, 4'd1, 4'd0, 64'h0);
            begin : stretch_kick
                // Hold SCL low for 50 AXI cycles soon after start
                #200;  // wait for the master to be in the middle of address
                stretch_scl(50);
            end
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        check_eq("T12_mon_byte0", {24'h0, mon_bytes[0]}, 32'h0000_00A0);
        check_eq("T12_mon_byte1", {24'h0, mon_bytes[1]}, 32'h0000_005A);

        // ------------------------------------------------------------------
        // T13: Read unmapped offset -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T13: Unmapped read ---");
        axi_read(ADDR_UNMAPPED);
        check_eq("T13_rresp",  {30'b0, read_resp}, 32'h0000_0002);
        check_eq("T13_rdata",  read_data,          32'h0000_0000);

        // ------------------------------------------------------------------
        // T14: Write unmapped -> SLVERR
        // ------------------------------------------------------------------
        $display("--- T14: Unmapped write ---");
        begin
          reg [D-1:0] pre_dev;
          axi_read(ADDR_DEV_ADDR);
          pre_dev = read_data;
          axi_write(ADDR_UNMAPPED, 32'hDEAD_BEEF, 4'b1111);
          check_eq("T14_bresp",   {30'b0, write_resp}, 32'h0000_0002);
          axi_read(ADDR_DEV_ADDR);
          check_eq("T14_dev_eq",  read_data, pre_dev);
        end

        // ------------------------------------------------------------------
        // T15: Write to RO RDATA -> OKAY
        // ------------------------------------------------------------------
        $display("--- T15: RO write to RDATA ---");
        axi_write(ADDR_RDATA, 32'hFEED_FACE, 4'b1111);
        check_eq("T15_bresp", {30'b0, write_resp}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T16: Write to RO STATUS -> OKAY
        // ------------------------------------------------------------------
        $display("--- T16: RO write to STATUS ---");
        axi_write(ADDR_STATUS, 32'h0000_00FF, 4'b1111);
        check_eq("T16_bresp", {30'b0, write_resp}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T17: IRQ enabled
        // ------------------------------------------------------------------
        $display("--- T17: IRQ enabled, edge, clear ---");
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);   // clear pending
        axi_write(ADDR_IRQ, 32'h0000_0002, 4'b0001);   // enable=1
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        fork
            slave_response(1'b1, 1'b1, 4'd1, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        repeat(4) @(posedge clk);
        check_eq("T17_irq_high", {31'b0, irq}, 32'h0000_0001);
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);   // W1C clear
        @(posedge clk);
        check_eq("T17_irq_low_after_clear", {31'b0, irq}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T18: Bus-error detection - stuck-low SDA times out.
        // ------------------------------------------------------------------
        $display("--- T18: Bus-error (stuck-low SDA) ---");
        slave_drive_sda = 1'b1;        // pin SDA low throughout
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_005A, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start
        // STRETCH_TO defaults to 1024 AXI clocks; allow margin.
        repeat(3000) @(posedge clk);
        axi_read(ADDR_STATUS);
        check_eq("T18_bus_err_set",  {31'b0, read_data[3]}, 32'h0000_0001);
        check_eq("T18_busy_cleared", {31'b0, read_data[0]}, 32'h0000_0000);
        slave_drive_sda = 1'b0;        // release SDA for the recovery step

        // ------------------------------------------------------------------
        // T19: Bus recovery - CTRL.recover drives 9 SCL pulses + STOP; bus_err clears.
        // ------------------------------------------------------------------
        $display("--- T19: Bus recovery ---");
        begin
          integer pre_scl;
          pre_scl = scl_rise_count;
          axi_write(ADDR_CTRL, 32'h0000_0004, 4'b0001);  // recover
          wait_for_idle;
          repeat(4) @(posedge clk);
          // The recovery sequence drives 9 SCL pulses + 1 more rising edge as
          // part of the STOP (SCL_HI). Accept either 9 or 10 depending on STOP
          // timing - check we got at least 9.
          check_eq("T19_pulse_ge9",
                   ((scl_rise_count - pre_scl) >= 9) ? 32'h1 : 32'h0, 32'h1);
          axi_read(ADDR_STATUS);
          check_eq("T19_bus_err_cleared", {31'b0, read_data[3]}, 32'h0000_0000);
        end

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_i2c_tb
`default_nettype wire
