//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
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
//   T29:  Slave-mode READ direction (1 byte) -- FM master reads one byte from
//         the companion slave at 0x55; slave drives the preloaded TX byte and
//         o_tx_pop pulses exactly once.
//   T30:  Slave-mode READ direction (3 bytes) -- multi-byte read with M-ACK
//         between bytes and M-NACK on the last; verify all three bytes arrive
//         in order and o_tx_pop pulsed three times.
//   T31:  General-call broadcast -- second slave instance with GEN_CALL_EN=1
//         and DEV_ADDR=0x66 ACKs address 0x00 and captures the data byte;
//         the original GEN_CALL_EN=0 slave at 0x55 stays silent.
//   T32:  Slave clock-stretching -- pre-assert i_stall on u_slave, master
//         hangs after ADDR ACK with fm_scl pulled low and fm_done = 0;
//         drop i_stall, master resumes, data byte arrives, fm_done = 1.
//   T33:  SLV register R/W round-trip (SLV_CFG dev_addr+gen_call_en, SLV_TX,
//         SLV_CTRL, SLV_STATUS initial = 0).
//   T34:  Loopback WRITE -- master inside u_dut writes one byte to the
//         internal slave (DEV_ADDR=0x60 on both); SLV_STATUS shows rx_pending
//         set, SLV_RX returns the byte and clears pending; master then
//         finishes (auto-stall released).
//   T35:  Loopback READ -- master reads one byte from the internal slave;
//         preloaded SLV_TX byte appears in master's RDATA.
//   T36:  General-call via SLV_CFG.gen_call_en -- master broadcasts to 0x00,
//         slave (dev_addr=0x60, gen_call_en=1) captures the byte.
//   T37:  SLV_CTRL.stall holds the master mid-transaction; STATUS.busy stays
//         high while stall is asserted; on stall release the byte completes.
//   T38:  NACK, 7-bit write to an absent device -- the master stops after the
//         address byte; STATUS.addr_ack = 1; the TX FIFO is left untouched.
//   T39:  NACK, read from an absent device -- no bytes reach the RX FIFO.
//   T40:  NACK on the 2nd of 3 written bytes -- the master stops, the 3rd byte
//         stays in the TX FIFO, STATUS.data_ack = 1; the next write starts clean.
//   T41:  NACK, 10-bit write to an absent device -- stops after the W-prefix.
//   T42:  NACK on the 10-bit second address byte (A7..A0) -- stops after it.
//   T43:  Two WDATA writes with BREADY held low: the second AW/W is not taken while the
//         first B is pending (AWREADY and WREADY low on every clock), both B responses arrive once BREADY rises, and exactly
//         two bytes reach the TX FIFO, the second write's last.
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
    localparam [A-1:0] ADDR_DEV_ADDR   = 32'h0000_0000;
    localparam [A-1:0] ADDR_WDATA      = 32'h0000_0004;
    localparam [A-1:0] ADDR_RDATA      = 32'h0000_0008;
    localparam [A-1:0] ADDR_CTRL       = 32'h0000_000C;
    localparam [A-1:0] ADDR_STATUS     = 32'h0000_0010;
    localparam [A-1:0] ADDR_IRQ        = 32'h0000_0014;
    localparam [A-1:0] ADDR_LEN        = 32'h0000_0018;
    localparam [A-1:0] ADDR_SLV_CFG    = 32'h0000_0020;
    localparam [A-1:0] ADDR_SLV_TX     = 32'h0000_0024;
    localparam [A-1:0] ADDR_SLV_RX     = 32'h0000_0028;
    localparam [A-1:0] ADDR_SLV_STATUS = 32'h0000_002C;
    localparam [A-1:0] ADDR_SLV_CTRL   = 32'h0000_0030;
    localparam [A-1:0] ADDR_UNMAPPED   = 32'h0000_0100;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rst_n = 1'b0;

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

    // AXI-Stream sideband stim
    reg          s_axis_tx_tvalid = 1'b0;
    wire         s_axis_tx_tready;
    reg  [7:0]   s_axis_tx_tdata  = 8'h00;
    wire         m_axis_rx_tvalid;
    reg          m_axis_rx_tready = 1'b0;
    wire [7:0]   m_axis_rx_tdata;

    // External pull-ups on the open-drain bus
    pullup pu_scl(scl);
    pullup pu_sda(sda);

    // Slave-side drivers: when *_drive_low = 1, the TB pulls the bus low.
    reg slave_drive_sda = 1'b0;
    reg slave_drive_scl = 1'b0;
    integer slave_nack_at    = -1;      // slave_response: NACK the written byte with this index
    reg     slave_nack_addr2 = 1'b0;    // slave_response_10bit: NACK the A7..A0 byte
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
        .i_rst_n          ( rst_n          ),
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
        .i_s_axis_tx_tvalid ( s_axis_tx_tvalid ),
        .o_s_axis_tx_tready ( s_axis_tx_tready ),
        .i_s_axis_tx_tdata  ( s_axis_tx_tdata  ),
        .o_m_axis_rx_tvalid ( m_axis_rx_tvalid ),
        .i_m_axis_rx_tready ( m_axis_rx_tready ),
        .o_m_axis_rx_tdata  ( m_axis_rx_tdata  ),
        .o_irq           ( irq           ));

    //-----------------------------------------------------------------------------------
    // Second master instance with asymmetric SCL timing (Fast-mode-style
    // tLOW > tHIGH). Driven directly by the TB so we can measure the SCL
    // low/high half-period durations on its private bus.
    //-----------------------------------------------------------------------------------
    localparam int FM_DIV_LOW  = 8;
    localparam int FM_DIV_HIGH = 4;

    wire        fm_scl;
    wire        fm_sda;
    wire        fm_scl_oen;
    wire        fm_sda_oen;
    wire        fm_done;
    wire        fm_bus_err;
    wire        fm_arb_lost;
    wire        fm_addr_ack;
    wire        fm_data_ack;
    wire        fm_tx_pop;
    wire        fm_rx_push;
    wire [7:0]  fm_rx_data;
    reg         fm_start    = 1'b0;
    reg         fm_addr10   = 1'b0;
    reg  [9:0]  fm_dev_addr = 10'h000;
    reg  [7:0]  fm_tx_len   = 8'h00;
    reg  [7:0]  fm_rx_len   = 8'h00;
    reg  [7:0]  fm_tx_head  = 8'h00;

    pullup pu_fm_scl(fm_scl);
    pullup pu_fm_sda(fm_sda);
    assign fm_scl = fm_scl_oen ? 1'bz : 1'b0;
    assign fm_sda = fm_sda_oen ? 1'bz : 1'b0;

    i2c_master
    #(  .SCL_DIV_LOW  ( FM_DIV_LOW  ),
        .SCL_DIV_HIGH ( FM_DIV_HIGH ),
        .STRETCH_TO   ( 1024        ))
    u_master_fm
    (   .i_clk          ( clk         ),
        .i_rst_n         ( rst_n        ),
        .i_i2c_start    ( fm_start    ),
        .i_i2c_recover  ( 1'b0        ),
        .o_i2c_done     ( fm_done     ),
        .o_i2c_bus_err  ( fm_bus_err  ),
        .o_i2c_arb_lost ( fm_arb_lost ),
        .o_i2c_addr_ack ( fm_addr_ack ),
        .o_i2c_data_ack ( fm_data_ack ),
        .i_i2c_addr10   ( fm_addr10   ),
        .i_i2c_dev_addr ( fm_dev_addr ),
        .i_i2c_tx_len   ( fm_tx_len   ),
        .i_i2c_rx_len   ( fm_rx_len   ),
        .o_tx_pop       ( fm_tx_pop   ),
        .i_tx_data      ( fm_tx_head  ),
        .o_rx_push      ( fm_rx_push  ),
        .o_rx_data      ( fm_rx_data  ),
        .o_scl_oen      ( fm_scl_oen  ),
        .i_scl_in       ( fm_scl      ),
        .o_sda_oen      ( fm_sda_oen  ),
        .i_sda_in       ( fm_sda      ));

    //-----------------------------------------------------------------------------------
    // Starter I2C slave on the FM master's bus. Listens at 7-bit address 0x55
    // and captures each received byte; used by T28 to demonstrate that a
    // companion slave can coexist with the master and receive data.
    //-----------------------------------------------------------------------------------
    wire        slv_sda_oen;
    wire        slv_scl_oen;
    wire        slv_rx_valid;
    wire [7:0]  slv_rx_data;
    wire        slv_tx_pop;
    wire        slv_addr_match;
    reg         slv_stall = 1'b0;       // TB-driven stretch request
    // Slave drives SDA and SCL open-drain on the FM bus.
    assign fm_sda = slv_sda_oen ? 1'bz : 1'b0;
    assign fm_scl = slv_scl_oen ? 1'bz : 1'b0;

    // 4-byte TX register file driving the slave's i_tx_data. The slave
    // pulses o_tx_pop when it has latched the current head and wants the
    // host to advance to the next byte.
    reg  [7:0]  slv_tx_buf [0:3];
    integer     slv_tx_rd_idx = 0;
    wire [7:0]  slv_tx_head   = slv_tx_buf[slv_tx_rd_idx];
    always @(posedge clk) begin
        if (!rst_n)            slv_tx_rd_idx <= 0;
        else if (slv_tx_pop)  slv_tx_rd_idx <= slv_tx_rd_idx + 1;
    end

    i2c_slave
    u_slave
    (   .i_clk         ( clk             ),
        .i_rst_n        ( rst_n            ),
        .i_dev_addr    ( 7'h55           ),
        .i_gen_call_en ( 1'b0            ),
        .i_scl         ( fm_scl          ),
        .i_sda         ( fm_sda          ),
        .o_scl_oen     ( slv_scl_oen     ),
        .o_sda_oen     ( slv_sda_oen     ),
        .o_rx_valid    ( slv_rx_valid    ),
        .o_rx_data     ( slv_rx_data     ),
        .o_tx_pop      ( slv_tx_pop      ),
        .i_tx_data     ( slv_tx_head     ),
        .i_stall       ( slv_stall       ),
        .o_addr_match  ( slv_addr_match  ),
        .o_gen_call    ( /* unused */    ));

    //-----------------------------------------------------------------------------------
    // Second slave on the FM bus at 0x66 with GEN_CALL_EN=1. Used by T31 to
    // prove the general-call broadcast path: the master writes to 0x00 and
    // this slave ACKs + captures, while u_slave (GEN_CALL_EN=0 above) stays
    // silent.
    //-----------------------------------------------------------------------------------
    wire        gc_sda_oen;
    wire        gc_rx_valid;
    wire [7:0]  gc_rx_data;
    wire        gc_addr_match;
    wire        gc_gen_call;
    assign fm_sda = gc_sda_oen ? 1'bz : 1'b0;

    i2c_slave
    u_slave_gc
    (   .i_clk         ( clk             ),
        .i_rst_n        ( rst_n            ),
        .i_dev_addr    ( 7'h66           ),
        .i_gen_call_en ( 1'b1            ),
        .i_scl         ( fm_scl          ),
        .i_sda         ( fm_sda          ),
        .o_scl_oen     ( /* unused */    ),
        .o_sda_oen     ( gc_sda_oen      ),
        .o_rx_valid    ( gc_rx_valid     ),
        .o_rx_data     ( gc_rx_data      ),
        .o_tx_pop      ( /* unused */    ),
        .i_tx_data     ( 8'h00           ),
        .i_stall       ( 1'b0            ),
        .o_addr_match  ( gc_addr_match   ),
        .o_gen_call    ( gc_gen_call     ));

    // Per-transaction capture for the GC slave.
    reg  [7:0]  gc_capture [0:7];
    integer     gc_capture_cnt    = 0;
    reg         gc_gen_call_sticky = 1'b0;
    always @(posedge clk) begin
        if (!rst_n) begin
            gc_capture_cnt     <= 0;
            gc_gen_call_sticky <= 1'b0;
        end
        else begin
            if (gc_rx_valid) begin
                gc_capture[gc_capture_cnt] <= gc_rx_data;
                gc_capture_cnt             <= gc_capture_cnt + 1;
            end
            if (gc_gen_call) gc_gen_call_sticky <= 1'b1;
        end
    end

    // Slave-side byte capture buffer for T28 verification.
    reg  [7:0]  slv_capture [0:7];
    integer     slv_capture_cnt    = 0;
    reg         slv_addr_match_sticky = 1'b0;
    always @(posedge clk) begin
        if (!rst_n) begin
            slv_capture_cnt       <= 0;
            slv_addr_match_sticky <= 1'b0;
        end
        else begin
            if (slv_rx_valid) begin
                slv_capture[slv_capture_cnt] <= slv_rx_data;
                slv_capture_cnt              <= slv_capture_cnt + 1;
            end
            if (slv_addr_match) slv_addr_match_sticky <= 1'b1;
        end
    end

    // FM-master RX byte capture for T29 / T30 (slave-driven read direction).
    reg  [7:0]  fm_rx_capture [0:7];
    integer     fm_rx_capture_cnt = 0;
    always @(posedge clk) begin
        if (!rst_n) begin
            fm_rx_capture_cnt <= 0;
        end
        else if (fm_rx_push) begin
            fm_rx_capture[fm_rx_capture_cnt] <= fm_rx_data;
            fm_rx_capture_cnt                <= fm_rx_capture_cnt + 1;
        end
    end

    // Edge-timestamp capture: latch the first falling edge, the next rising
    // edge, and the next falling edge to measure one full SCL period.
    time    fm_t_fall1 = 0;
    time    fm_t_rise1 = 0;
    time    fm_t_fall2 = 0;
    integer fm_edge_state = 0;     // 0 -> waiting for fall1; 1 -> rise1; 2 -> fall2
    always @(negedge fm_scl) begin
        if (fm_edge_state == 0) begin
            fm_t_fall1    = $time;
            fm_edge_state = 1;
        end
        else if (fm_edge_state == 2) begin
            fm_t_fall2    = $time;
            fm_edge_state = 3;
        end
    end
    always @(posedge fm_scl) begin
        if (fm_edge_state == 1) begin
            fm_t_rise1    = $time;
            fm_edge_state = 2;
        end
    end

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
              s_axis_tx_tready, m_axis_rx_tvalid, m_axis_rx_tdata, irq,
              fm_done, fm_bus_err, fm_arb_lost, fm_addr_ack,
              fm_data_ack, fm_tx_pop, fm_rx_push, fm_rx_data,
              fm_scl_oen, fm_sda_oen, slv_scl_oen, slv_sda_oen,
              slv_rx_valid, slv_rx_data, slv_tx_pop, slv_addr_match,
              gc_sda_oen, gc_rx_valid, gc_rx_data, gc_addr_match,
              gc_gen_call;
    endclocking

    //-----------------------------------------------------------------------------------
    // AXI4-Lite write / read tasks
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
    // AXI-Stream helpers
    //-----------------------------------------------------------------------------------
    task axis_tx_push;
        input [7:0] data;
        begin
            @(cb);
            s_axis_tx_tdata  <= data;
            s_axis_tx_tvalid <= 1'b1;
            @(cb);
            while (!cb.s_axis_tx_tready) @(cb);
            s_axis_tx_tvalid <= 1'b0;
        end
    endtask

    task axis_rx_pop;
        output [7:0] data;
        begin
            @(cb);
            m_axis_rx_tready <= 1'b1;
            while (!cb.m_axis_rx_tvalid) @(cb);
            data = cb.m_axis_rx_tdata;
            @(cb);
            m_axis_rx_tready <= 1'b0;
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
                repeat(64) @(cb);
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
                if (ack_data_each && (j != slave_nack_at)) slave_drive_sda = 1'b1;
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
    // 10-bit-aware slave model. Same shape as slave_response but expects the
    // two-address-byte sequence used by 10-bit addressing:
    //   START -> W-prefix -> AACK -> A7..A0 -> AACK2 -> {TX -> ACK} x TX ->
    //   [REPSTART -> R-prefix -> AACK -> {RX -> ACK/NACK} x RX] -> STOP
    //-----------------------------------------------------------------------------------
    task automatic slave_response_10bit;
        input        ack_addr;
        input        ack_data_each;
        input  [3:0] tx_byte_cnt;
        input  [3:0] rx_byte_cnt;
        input [63:0] read_bytes;
        integer      i, j;
        reg   [7:0]  cur_rd;
        begin
            slave_drive_sda = 1'b0;
            // Wait for START
            begin : find_start_10
                forever begin
                    @(negedge sda);
                    if (scl === 1'b1) disable find_start_10;
                end
            end
            // First address byte (W-prefix)
            for (i = 0; i < 8; i = i + 1) @(posedge scl);
            @(negedge scl);
            if (ack_addr) slave_drive_sda = 1'b1;
            @(posedge scl);
            @(negedge scl);
            slave_drive_sda = 1'b0;
            // Second address byte (A7..A0)
            for (i = 0; i < 8; i = i + 1) @(posedge scl);
            @(negedge scl);
            if (ack_addr && !slave_nack_addr2) slave_drive_sda = 1'b1;
            @(posedge scl);
            @(negedge scl);
            slave_drive_sda = 1'b0;
            // TX bytes (master -> slave)
            for (j = 0; j < tx_byte_cnt; j = j + 1) begin
                for (i = 0; i < 8; i = i + 1) @(posedge scl);
                @(negedge scl);
                if (ack_data_each) slave_drive_sda = 1'b1;
                @(posedge scl);
                @(negedge scl);
                slave_drive_sda = 1'b0;
            end
            // If any RX bytes: master generates REPSTART then R-prefix.
            if (rx_byte_cnt > 0) begin
                begin : find_repstart_10
                    forever begin
                        @(negedge sda);
                        if (scl === 1'b1) disable find_repstart_10;
                    end
                end
                // R-prefix byte
                for (i = 0; i < 8; i = i + 1) @(posedge scl);
                @(negedge scl);
                if (ack_addr) slave_drive_sda = 1'b1;
                @(posedge scl);
                @(negedge scl);
                slave_drive_sda = 1'b0;
                // RX bytes (slave -> master)
                for (j = 0; j < rx_byte_cnt; j = j + 1) begin
                    cur_rd = read_bytes[(j*8) +: 8];
                    for (i = 7; i >= 0; i = i - 1) begin
                        slave_drive_sda = ~cur_rd[i];
                        @(posedge scl);
                        @(negedge scl);
                    end
                    slave_drive_sda = 1'b0;     // release for master's ACK/NACK
                    @(posedge scl);
                    @(negedge scl);
                end
            end
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Stretch helper: hold SCL low for `axi_cycles` cycles starting now.
    //-----------------------------------------------------------------------------------
    // Behavioral clock-stretch helper. Real I2C slaves stretch by pulling
    // SCL low BEFORE the master would release it, i.e. during the low half
    // of an SCL cycle. Forcing SCL low while it's already high creates an
    // artificial falling edge; the matching rise when we release later then
    // looks like an extra rising edge to anything watching the bus (e.g.
    // the mon_bytes byte sampler), shifting all subsequent bit captures
    // by one. Wait for SCL to drop to 0 first, then extend the low half.
    task automatic stretch_scl;
        input integer axi_cycles;
        begin
            wait (scl === 1'b0);
            slave_drive_scl = 1'b1;
            repeat(axi_cycles) @(cb);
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
        rst_n = 1'b0;
        repeat(8) @(cb);
        rst_n = 1'b1;
        @(cb);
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
        repeat(4) @(cb);
        check_eq("T17_irq_high", {31'b0, cb.irq}, 32'h0000_0001);
        axi_write(ADDR_IRQ, 32'h0000_0001, 4'b0001);   // W1C clear
        @(cb);
        check_eq("T17_irq_low_after_clear", {31'b0, cb.irq}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T18: Arbitration-lost detection - SDA pinned low while the master
        // tries to drive a '1' bit during the ADDR phase. With proper
        // multi-master arb checking the master now releases the bus and
        // sets STATUS.arb_lost (bit 4); STATUS.busy clears.
        // ------------------------------------------------------------------
        $display("--- T18: Arbitration-lost (stuck-low SDA during ADDR) ---");
        slave_drive_sda = 1'b1;        // pin SDA low throughout
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_005A, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start
        // Arb-loss aborts within the first few SCL ticks; allow margin.
        repeat(200) @(cb);
        axi_read(ADDR_STATUS);
        check_eq("T18_arb_lost_set", {31'b0, read_data[4]}, 32'h0000_0001);
        check_eq("T18_busy_cleared", {31'b0, read_data[0]}, 32'h0000_0000);
        // bus_err must NOT have been raised - this is arb loss, not STOP-stuck.
        check_eq("T18_bus_err_clr",  {31'b0, read_data[3]}, 32'h0000_0000);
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
          repeat(4) @(cb);
          // The recovery sequence drives 9 SCL pulses + 1 more rising edge as
          // part of the STOP (SCL_HI). Accept either 9 or 10 depending on STOP
          // timing - check we got at least 9.
          check_eq("T19_pulse_ge9",
                   ((scl_rise_count - pre_scl) >= 9) ? 32'h1 : 32'h0, 32'h1);
          axi_read(ADDR_STATUS);
          check_eq("T19_bus_err_cleared", {31'b0, read_data[3]}, 32'h0000_0000);
        end

        // ------------------------------------------------------------------
        // T20: Asymmetric SCL timing (tLOW > tHIGH) - kick the FM master on
        // its private bus with SCL_DIV_LOW=8, SCL_DIV_HIGH=4 and verify the
        // measured SCL low half is meaningfully longer than the high half.
        // ------------------------------------------------------------------
        $display("--- T20: Asymmetric SCL timing (Fast-mode style) ---");
        begin
            time fm_low_period;
            time fm_high_period;
            fm_addr10     = 1'b0;
            fm_dev_addr   = 10'h022;
            fm_tx_len     = 8'd1;
            fm_rx_len     = 8'd0;
            fm_tx_head    = 8'hA5;
            fm_edge_state = 0;
            @(cb);
            fm_start = 1'b1;
            @(cb);
            fm_start = 1'b0;
            // Wait for the first full SCL period to be measured (or time out).
            begin : T20_WAIT
                integer fm_to;
                fm_to = 4000;
                while (fm_edge_state != 3 && fm_to > 0) begin
                    @(cb);
                    fm_to = fm_to - 1;
                end
            end : T20_WAIT
            fm_low_period  = fm_t_rise1 - fm_t_fall1;
            fm_high_period = fm_t_fall2 - fm_t_rise1;
            $display("[INFO] T20: SCL low=%0t, high=%0t (timeunit=1ns)", fm_low_period, fm_high_period);
            // Clock period is 10ns. Expected low ~= 8*10 = 80ns, high ~= 4*10 = 40ns.
            // $time / time variables under `timescale 1ns/1ps` report integers in
            // ns (the timeunit). Accept a +/-20 ns tolerance on each half.
            check_eq("T20_low_gt_1p5x_high",
                     (fm_low_period >= ((fm_high_period * 3) / 2)) ? 32'h1 : 32'h0,
                     32'h0000_0001);
            check_eq("T20_low_in_range",
                     ((fm_low_period >= 60) && (fm_low_period <= 100)) ? 32'h1 : 32'h0,
                     32'h0000_0001);
            check_eq("T20_high_in_range",
                     ((fm_high_period >= 30) && (fm_high_period <= 60)) ? 32'h1 : 32'h0,
                     32'h0000_0001);
            // Let the FM master finish its transaction so it doesn't keep clocking
            // through the rest of the run.
            begin : T20_DONE_WAIT
                integer fm_to2;
                fm_to2 = 5000;
                while (!cb.fm_done && fm_to2 > 0) begin
                    @(cb);
                    fm_to2 = fm_to2 - 1;
                end
            end : T20_DONE_WAIT
        end

        // ------------------------------------------------------------------
        // T21: STOP-time bus_err - run a clean ADDR+TX with a fake slave
        // then pin SDA low right as the master enters its STOP phase.
        // The STOP-SDA-rise step counts STRETCH_TO ticks before raising
        // bus_err and returning to IDLE.
        // ------------------------------------------------------------------
        $display("--- T21: STOP-time bus_err (SDA stuck after data ACK) ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_005A, 4'b0001);
        fork
            begin
                slave_response(1'b1, 1'b1, 4'd1, 4'd0, 64'h0);
                // slave_response just released SDA after its final ACK.
                // Pin it low so the master cannot release the line at STOP.
                slave_drive_sda = 1'b1;
            end
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                // STRETCH_TO defaults to 1024 AXI clocks; allow margin.
                repeat(3000) @(cb);
            end
        join
        axi_read(ADDR_STATUS);
        check_eq("T21_bus_err_set",  {31'b0, read_data[3]}, 32'h0000_0001);
        check_eq("T21_busy_cleared", {31'b0, read_data[0]}, 32'h0000_0000);
        check_eq("T21_arb_lost_clr", {31'b0, read_data[4]}, 32'h0000_0000);
        // Recover so subsequent tests see a clean bus.
        slave_drive_sda = 1'b0;
        axi_write(ADDR_CTRL, 32'h0000_0004, 4'b0001);
        wait_for_idle;

        // ------------------------------------------------------------------
        // T22: Multi-master arbitration loss - a contending master pulls
        // SDA low during the first '1' bit of the ADDR phase. We model that
        // contender by pulsing slave_drive_sda for a window right after
        // SCL has fallen out of the START phase. The master must release
        // both lines and set STATUS.arb_lost.
        // ------------------------------------------------------------------
        $display("--- T22: Multi-master arbitration loss (single-bit contention) ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_005A, 4'b0001);
        fork
            begin
                // Wait for our master to issue the START (SDA falling while SCL=1)
                @(negedge sda);
                // Then wait for SCL to drop into the ADDR phase
                @(negedge scl);
                // Pin SDA low while the master tries to drive the first '1' bit
                // (MSB of 0xA0). After the master detects arb-loss it will
                // release SDA/SCL; we hold long enough for the detection to fire.
                slave_drive_sda = 1'b1;
                repeat(80) @(cb);
                slave_drive_sda = 1'b0;
            end
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);  // start
                repeat(400) @(cb);
            end
        join
        axi_read(ADDR_STATUS);
        check_eq("T22_arb_lost_set", {31'b0, read_data[4]}, 32'h0000_0001);
        check_eq("T22_busy_cleared", {31'b0, read_data[0]}, 32'h0000_0000);
        check_eq("T22_bus_err_clr",  {31'b0, read_data[3]}, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T23: ADDR_CFG (0x1C) read/write round-trip. The addr10 mode bit
        // resets to 0 (7-bit mode) and persists across reads.
        // ------------------------------------------------------------------
        $display("--- T23: ADDR_CFG R/W round-trip ---");
        axi_read(32'h0000_001C);
        check_eq("T23_cfg_reset", read_data, 32'h0000_0000);
        axi_write(32'h0000_001C, 32'h0000_0001, 4'b0001);
        axi_read(32'h0000_001C);
        check_eq("T23_cfg_set",   read_data, 32'h0000_0001);
        axi_write(32'h0000_001C, 32'h0000_0000, 4'b0001);
        axi_read(32'h0000_001C);
        check_eq("T23_cfg_clear", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T24: 10-bit addressing - WRITE only. Use a 10-bit address
        // 0x2A5 (A9..A0 = 10_1010_0101) and write two data bytes. Verify
        // the bus monitor captures the expected four-byte sequence:
        //   byte0 = 11110_A9A8_W = 11110_10_0 = 0xF4
        //   byte1 = A7..A0       = 0xA5
        //   byte2 = data 0x11
        //   byte3 = data 0x22
        // Without a slave the master stops on the first address NACK, so a fake
        // 10-bit slave ACKs every byte.
        // ------------------------------------------------------------------
        $display("--- T24: 10-bit addressing - write ---");
        // 10-bit DEV_ADDR write needs wstrb[1] for bits [9:8].
        axi_write(32'h0000_001C, 32'h0000_0001, 4'b0001);                   // ADDR_CFG.addr10 = 1
        axi_write(ADDR_DEV_ADDR, 32'h0000_02A5, 4'b0011);                   // dev_addr = 0x2A5
        axi_read(ADDR_DEV_ADDR);
        check_eq("T24_dev_addr_rb", read_data, 32'h0000_02A5);
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);                   // clear FIFOs
        axi_write(ADDR_LEN,      32'h0000_0002, 4'b0011);                   // tx_len=2, rx_len=0
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0022, 4'b0001);
        mon_clear;
        fork
            slave_response_10bit(1'b1, 1'b1, 4'd2, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        check_eq("T24_mon_prefix_w",  {24'b0, mon_bytes[0]}, 32'h0000_00F4);
        check_eq("T24_mon_addr_low",  {24'b0, mon_bytes[1]}, 32'h0000_00A5);
        check_eq("T24_mon_data_0",    {24'b0, mon_bytes[2]}, 32'h0000_0011);
        check_eq("T24_mon_data_1",    {24'b0, mon_bytes[3]}, 32'h0000_0022);
        // ------------------------------------------------------------------
        // T25: 10-bit addressing - register-read with repeated-START. The
        // master sends the W-form prefix + A7..A0, the register-address
        // byte, then repeated-STARTs with the R-form prefix and reads
        // two bytes back. The fake 10-bit slave ACKs everything and
        // drives 0xDE, 0xAD for the RX bytes.
        // ------------------------------------------------------------------
        $display("--- T25: 10-bit register-read (repeated-START + R-prefix) ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);                   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_02A5, 4'b0011);                   // dev_addr = 0x2A5
        axi_write(ADDR_LEN,      32'h0000_0201, 4'b0011);                   // tx_len=1, rx_len=2
        axi_write(ADDR_WDATA,    32'h0000_0042, 4'b0001);                   // reg addr byte
        mon_clear;
        fork
            slave_response_10bit(1'b1, 1'b1, 4'd1, 4'd2, 64'h0000_0000_0000_ADDE);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);               // start
                wait_for_idle;
            end
        join
        // Expected wire sequence: 0xF4, 0xA5, 0x42, 0xF5, 0xDE, 0xAD
        check_eq("T25_mon_w_prefix", {24'b0, mon_bytes[0]}, 32'h0000_00F4);
        check_eq("T25_mon_addr_low", {24'b0, mon_bytes[1]}, 32'h0000_00A5);
        check_eq("T25_mon_reg_addr", {24'b0, mon_bytes[2]}, 32'h0000_0042);
        check_eq("T25_mon_r_prefix", {24'b0, mon_bytes[3]}, 32'h0000_00F5);
        check_eq("T25_starts",       mon_start_cnt, 32'h0000_0002);
        axi_read(ADDR_RDATA);
        check_eq("T25_rdata0",       read_data, 32'h0000_00DE);
        axi_read(ADDR_RDATA);
        check_eq("T25_rdata1",       read_data, 32'h0000_00AD);
        // Restore 7-bit mode + a benign 7-bit address.
        axi_write(32'h0000_001C, 32'h0000_0000, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0011);

        // ------------------------------------------------------------------
        // T26: AXI-Stream TX sideband push. Drive three bytes through
        // s_axis_tx, then kick the transaction and verify the bus monitor
        // captures all three on the wire (after the address byte). This
        // bypasses the AXI4-Lite WDATA path entirely.
        // ------------------------------------------------------------------
        $display("--- T26: AXI-Stream TX-FIFO push ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);                   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0011);                   // 7-bit 0x50
        axi_write(ADDR_LEN,      32'h0000_0003, 4'b0011);                   // tx_len=3
        axis_tx_push(8'hAA);
        axis_tx_push(8'hBB);
        axis_tx_push(8'hCC);
        axi_read(ADDR_STATUS);
        check_eq("T26_tx_count_3", {24'b0, read_data[15:8]}, 32'h0000_0003);
        mon_clear;
        fork
            slave_response(1'b1, 1'b1, 4'd3, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);               // start
                wait_for_idle;
            end
        join
        check_eq("T26_mon_addr",     {24'b0, mon_bytes[0]}, 32'h0000_00A0);
        check_eq("T26_mon_b1",       {24'b0, mon_bytes[1]}, 32'h0000_00AA);
        check_eq("T26_mon_b2",       {24'b0, mon_bytes[2]}, 32'h0000_00BB);
        check_eq("T26_mon_b3",       {24'b0, mon_bytes[3]}, 32'h0000_00CC);

        // ------------------------------------------------------------------
        // T27: AXI-Stream RX sideband drain. Set up a 3-byte read with a
        // fake slave driving 0xDE, 0xAD, 0xBE, then drain the RX FIFO via
        // m_axis_rx and verify the bytes match.
        // ------------------------------------------------------------------
        $display("--- T27: AXI-Stream RX-FIFO drain ---");
        begin
            reg [7:0] rx_b0, rx_b1, rx_b2;
            axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);               // clear FIFOs
            axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0011);
            axi_write(ADDR_LEN,      32'h0000_0300, 4'b0011);               // tx=0 rx=3
            fork
                slave_response(1'b1, 1'b1, 4'd0, 4'd3, 64'h0000_0000_00BE_ADDE);
                begin
                    axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                    wait_for_idle;
                end
            join
            axi_read(ADDR_STATUS);
            check_eq("T27_rx_count_3", {24'b0, read_data[23:16]}, 32'h0000_0003);
            axis_rx_pop(rx_b0);
            axis_rx_pop(rx_b1);
            axis_rx_pop(rx_b2);
            check_eq("T27_rx_b0", {24'b0, rx_b0}, 32'h0000_00DE);
            check_eq("T27_rx_b1", {24'b0, rx_b1}, 32'h0000_00AD);
            check_eq("T27_rx_b2", {24'b0, rx_b2}, 32'h0000_00BE);
        end

        // ------------------------------------------------------------------
        // T28: Slave-mode starter. Drive a 1-byte WRITE to 0x55 using the
        // FM master on its private bus; verify the companion i2c_slave
        // catches its own address (o_addr_match) and emits the byte via
        // o_rx_valid / o_rx_data. Demonstrates a master + slave coexisting
        // on a shared open-drain bus.
        // ------------------------------------------------------------------
        $display("--- T28: Slave-mode starter (master @0x50 -> slave @0x55) ---");
        slv_capture_cnt = 0;
        fm_addr10   = 1'b0;
        fm_dev_addr = 10'h055;        // 7-bit 0x55 (zero-extended to the 10-bit port)
        fm_tx_len   = 8'd1;
        fm_rx_len   = 8'd0;
        fm_tx_head  = 8'h99;
        @(cb);
        fm_start    = 1'b1;
        @(cb);
        fm_start    = 1'b0;
        // Allow the transaction to complete (one byte at SCL_DIV_LOW=8 / HIGH=4
        // ~= 12 cycles per bit, 9 bits/byte, two bytes, plus start/stop padding).
        // Wait one more cycle before sampling fm_done: the master's
        // fm_done<=0 NBA from the cycle we asserted fm_start hasn't fired
        // yet in the active region, so an immediate sample would still
        // see the stale fm_done=1 from the previous transaction and exit
        // the loop before this one even starts.
        @(cb);
        begin : T28_WAIT
            integer t28_to;
            t28_to = 8000;
            while (!cb.fm_done && t28_to > 0) begin
                @(cb);
                t28_to = t28_to - 1;
            end
        end : T28_WAIT
        repeat(20) @(cb);
        check_eq("T28_slv_captured_1", slv_capture_cnt, 32'h0000_0001);
        check_eq("T28_slv_data",       {24'b0, slv_capture[0]}, 32'h0000_0099);
        check_eq("T28_slv_addr_match", {31'b0, slv_addr_match_sticky}, 32'h0000_0001);

        // ------------------------------------------------------------------
        // T29: Slave read direction (single byte). FM master issues a pure
        // READ of one byte from slave 0x55. Slave's TX register file is
        // preloaded with 0x6E; verify the master reads it back via fm_rx_*
        // and that the slave's TX pop pulse advanced exactly once.
        // ------------------------------------------------------------------
        $display("--- T29: Slave read direction (1 byte) ---");
        fm_rx_capture_cnt = 0;
        slv_tx_buf[0] = 8'h6E;
        slv_tx_buf[1] = 8'hAA;       // would-be next byte; should NOT be sent
        slv_tx_buf[2] = 8'hBB;
        slv_tx_buf[3] = 8'hCC;
        fm_addr10   = 1'b0;
        fm_dev_addr = 10'h055;
        fm_tx_len   = 8'd0;
        fm_rx_len   = 8'd1;
        @(cb);
        fm_start    = 1'b1;
        @(cb);
        fm_start    = 1'b0;
        @(cb);  // settling cycle so fm_done's NBA fall is visible (see T28 comment)
        begin : T29_WAIT
            integer t29_to;
            t29_to = 8000;
            while (!cb.fm_done && t29_to > 0) begin
                @(cb);
                t29_to = t29_to - 1;
            end
        end : T29_WAIT
        repeat(20) @(cb);
        check_eq("T29_fm_rx_count",  fm_rx_capture_cnt,                32'h0000_0001);
        check_eq("T29_fm_rx_data",   {24'b0, fm_rx_capture[0]},        32'h0000_006E);
        check_eq("T29_slv_tx_idx",   slv_tx_rd_idx,                    32'h0000_0001);
        check_eq("T29_fm_addr_ack",  {31'b0, cb.fm_addr_ack},             32'h0000_0000);  // 0=ACK

        // ------------------------------------------------------------------
        // T30: Slave read direction (multi-byte). FM master reads 3 bytes
        // from slave 0x55 with M-ACK between bytes and M-NACK on the last.
        // Verify the master receives all three bytes in order and the slave
        // popped exactly three TX bytes.
        // ------------------------------------------------------------------
        $display("--- T30: Slave read direction (3 bytes, M-ACK / M-NACK) ---");
        fm_rx_capture_cnt = 0;
        slv_tx_buf[0] = 8'hF0;
        slv_tx_buf[1] = 8'h0D;
        slv_tx_buf[2] = 8'hC0;
        slv_tx_buf[3] = 8'hDE;       // would-be 4th byte; should NOT be sent
        // Reset the slave's TX index between tests so the head reflects [0].
        // (slv_tx_rd_idx clears only on rst_n, so force via a brief reset of
        // just the index path: easier just to drive a quick rst_n pulse.)
        rst_n = 1'b0;
        repeat(2) @(cb);
        rst_n = 1'b1;
        repeat(4) @(cb);
        fm_addr10   = 1'b0;
        fm_dev_addr = 10'h055;
        fm_tx_len   = 8'd0;
        fm_rx_len   = 8'd3;
        @(cb);
        fm_start    = 1'b1;
        @(cb);
        fm_start    = 1'b0;
        @(cb);  // settling cycle so fm_done's NBA fall is visible (see T28 comment)
        begin : T30_WAIT
            integer t30_to;
            t30_to = 20000;
            while (!cb.fm_done && t30_to > 0) begin
                @(cb);
                t30_to = t30_to - 1;
            end
        end : T30_WAIT
        repeat(20) @(cb);
        check_eq("T30_fm_rx_count",  fm_rx_capture_cnt,                32'h0000_0003);
        check_eq("T30_fm_rx_b0",     {24'b0, fm_rx_capture[0]},        32'h0000_00F0);
        check_eq("T30_fm_rx_b1",     {24'b0, fm_rx_capture[1]},        32'h0000_000D);
        check_eq("T30_fm_rx_b2",     {24'b0, fm_rx_capture[2]},        32'h0000_00C0);
        check_eq("T30_slv_tx_idx",   slv_tx_rd_idx,                    32'h0000_0003);

        // ------------------------------------------------------------------
        // T31: General-call detector. FM master writes to address 0x00 with
        // one data byte. u_slave_gc (DEV_ADDR=0x66, GEN_CALL_EN=1) should
        // ACK and capture; u_slave (DEV_ADDR=0x55, GEN_CALL_EN=0) should
        // stay silent. The two slaves share the open-drain bus.
        // ------------------------------------------------------------------
        $display("--- T31: General-call broadcast (master @0x00 -> u_slave_gc) ---");
        gc_capture_cnt     = 0;
        slv_capture_cnt    = 0;
        fm_addr10   = 1'b0;
        fm_dev_addr = 10'h000;        // general-call broadcast
        fm_tx_len   = 8'd1;
        fm_rx_len   = 8'd0;
        fm_tx_head  = 8'h77;
        @(cb);
        fm_start    = 1'b1;
        @(cb);
        fm_start    = 1'b0;
        @(cb);  // settling cycle so fm_done's NBA fall is visible (see T28 comment)
        begin : T31_WAIT
            integer t31_to;
            t31_to = 8000;
            while (!cb.fm_done && t31_to > 0) begin
                @(cb);
                t31_to = t31_to - 1;
            end
        end : T31_WAIT
        repeat(20) @(cb);
        check_eq("T31_gc_captured_1",  gc_capture_cnt,                   32'h0000_0001);
        check_eq("T31_gc_rx_data",     {24'b0, gc_capture[0]},           32'h0000_0077);
        check_eq("T31_gc_flag",        {31'b0, gc_gen_call_sticky},      32'h0000_0001);
        check_eq("T31_slv_silent",     slv_capture_cnt,                  32'h0000_0000);
        check_eq("T31_fm_addr_ack",    {31'b0, cb.fm_addr_ack},             32'h0000_0000);  // 0=ACK

        // ------------------------------------------------------------------
        // T32: Slave-side clock-stretching. Pre-assert slv_stall; the slave
        // ACKs the address byte then enters S_STALL on the 2nd SCL fall
        // (between the ADDR ACK and the first data byte) and pulls SCL low.
        // Sample fm_scl while stalled, drop slv_stall, verify the master
        // resumes and the byte arrives.
        // ------------------------------------------------------------------
        $display("--- T32: Slave clock-stretching ---");
        slv_capture_cnt = 0;
        slv_stall    = 1'b1;          // arm stretch BEFORE the transaction
        fm_addr10   = 1'b0;
        fm_dev_addr = 10'h055;
        fm_tx_len   = 8'd1;
        fm_rx_len   = 8'd0;
        fm_tx_head  = 8'h88;
        @(cb);
        fm_start    = 1'b1;
        @(cb);
        fm_start    = 1'b0;
        // Wait long enough for the address byte + ACK to complete and the
        // slave to enter S_STALL (~9 SCL cycles * 12 AXI clk = ~110 cycles).
        repeat(200) @(cb);
        // Slave should be stretching SCL low and the master should NOT have
        // finished yet (it's paused mid-transaction).
        check_eq("T32_scl_low_stalled", {31'b0, fm_scl},                  32'h0000_0000);
        check_eq("T32_not_done_yet",    {31'b0, cb.fm_done},                 32'h0000_0000);
        // Release the stall and let the transaction complete.
        slv_stall = 1'b0;
        @(cb);  // settling cycle so fm_done's NBA fall is visible (see T28 comment)
        begin : T32_WAIT
            integer t32_to;
            t32_to = 8000;
            while (!cb.fm_done && t32_to > 0) begin
                @(cb);
                t32_to = t32_to - 1;
            end
        end : T32_WAIT
        repeat(20) @(cb);
        check_eq("T32_slv_captured_1",  slv_capture_cnt,                  32'h0000_0001);
        check_eq("T32_slv_data",        {24'b0, slv_capture[0]},          32'h0000_0088);
        check_eq("T32_done_after",      {31'b0, cb.fm_done},                 32'h0000_0001);

        // ------------------------------------------------------------------
        // T33: SLV register R/W round-trip via the main AXI port.
        // ------------------------------------------------------------------
        $display("--- T33: SLV register R/W round-trip ---");
        // SLV_CFG: dev_addr only
        axi_write(ADDR_SLV_CFG, 32'h0000_0060, 4'b0001);
        axi_read (ADDR_SLV_CFG);
        check_eq("T33_slv_cfg_da",   read_data, 32'h0000_0060);
        // SLV_CFG: dev_addr + gen_call_en (bit 8 in upper byte lane)
        axi_write(ADDR_SLV_CFG, 32'h0000_0160, 4'b0011);
        axi_read (ADDR_SLV_CFG);
        check_eq("T33_slv_cfg_gc",   read_data, 32'h0000_0160);
        // SLV_TX
        axi_write(ADDR_SLV_TX,  32'h0000_00AB, 4'b0001);
        axi_read (ADDR_SLV_TX);
        check_eq("T33_slv_tx_rb",    read_data, 32'h0000_00AB);
        // SLV_CTRL
        axi_write(ADDR_SLV_CTRL, 32'h0000_0001, 4'b0001);
        axi_read (ADDR_SLV_CTRL);
        check_eq("T33_slv_ctrl_set", read_data, 32'h0000_0001);
        axi_write(ADDR_SLV_CTRL, 32'h0000_0000, 4'b0001);
        // SLV_STATUS: no transactions yet -> all zero
        axi_read (ADDR_SLV_STATUS);
        check_eq("T33_slv_status_0", read_data, 32'h0000_0000);

        // ------------------------------------------------------------------
        // T34: Loopback WRITE. Master inside u_dut writes one byte to the
        // internal slave at 0x60; verify r_slv_rx_data + auto-clearing of
        // rx_pending on SLV_RX read.
        // ------------------------------------------------------------------
        $display("--- T34: Loopback WRITE (master->slave inside u_dut) ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear master FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0060, 4'b0001);   // master targets 0x60
        axi_write(ADDR_SLV_CFG,  32'h0000_0060, 4'b0001);   // slave at 0x60
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0001);   // TX_LEN=1, RX_LEN=0
        axi_write(ADDR_WDATA,    32'h0000_00B5, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start
        // Wait for master to start, then for the slave to stall on rx_pending.
        // (rx_pending auto-stalls — master can't complete STOP until SLV_RX is
        // popped.) Read the byte to release.
        begin : T34_WAIT_PENDING
            integer t34_to;
            t34_to = 8000;
            axi_read(ADDR_SLV_STATUS);
            while ((read_data[2] === 1'b0) && t34_to > 0) begin
                repeat(8) @(cb);
                axi_read(ADDR_SLV_STATUS);
                t34_to = t34_to - 1;
            end
        end : T34_WAIT_PENDING
        check_eq("T34_slv_rx_pending_set",  (read_data >> 2) & 32'h1, 32'h0000_0001);
        axi_read (ADDR_SLV_RX);
        check_eq("T34_slv_rx_data",         read_data,                32'h0000_00B5);
        // Now that pending is cleared the master finishes its STOP.
        wait_for_idle;
        axi_read (ADDR_SLV_STATUS);
        check_eq("T34_slv_rx_pending_clr",  (read_data >> 2) & 32'h1, 32'h0000_0000);
        check_eq("T34_slv_addr_match_clr",  read_data & 32'h1,        32'h0000_0000);

        // ------------------------------------------------------------------
        // T35: Loopback READ. Slave drives a preloaded byte; master pulls
        // it across the wire into RDATA.
        // ------------------------------------------------------------------
        $display("--- T35: Loopback READ (master<-slave inside u_dut) ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear master FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0060, 4'b0001);
        axi_write(ADDR_SLV_CFG,  32'h0000_0060, 4'b0001);
        axi_write(ADDR_SLV_TX,   32'h0000_00CD, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0100, 4'b0011);   // TX_LEN=0, RX_LEN=1
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start
        wait_for_idle;
        axi_read (ADDR_RDATA);
        check_eq("T35_master_rdata",       read_data, 32'h0000_00CD);

        // ------------------------------------------------------------------
        // T36: General-call via SLV_CFG.gen_call_en. Master writes to 0x00.
        // ------------------------------------------------------------------
        $display("--- T36: General-call via SLV_CFG ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0000, 4'b0001);   // broadcast
        axi_write(ADDR_SLV_CFG,  32'h0000_0160, 4'b0011);   // dev_addr=0x60, gen_call_en=1
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0099, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);
        begin : T36_WAIT_PENDING
            integer t36_to;
            t36_to = 8000;
            axi_read(ADDR_SLV_STATUS);
            while ((read_data[2] === 1'b0) && t36_to > 0) begin
                repeat(8) @(cb);
                axi_read(ADDR_SLV_STATUS);
                t36_to = t36_to - 1;
            end
        end : T36_WAIT_PENDING
        check_eq("T36_slv_rx_pending",     (read_data >> 2) & 32'h1, 32'h0000_0001);
        axi_read (ADDR_SLV_RX);
        check_eq("T36_slv_rx_data",         read_data,                32'h0000_0099);
        wait_for_idle;

        // ------------------------------------------------------------------
        // T37: Software-driven stall via SLV_CTRL.stall holds the master
        // mid-transaction; drop stall and the transaction completes.
        // ------------------------------------------------------------------
        $display("--- T37: SLV_CTRL.stall holds master ---");
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_DEV_ADDR, 32'h0000_0060, 4'b0001);
        axi_write(ADDR_SLV_CFG,  32'h0000_0060, 4'b0001);   // dev_addr 0x60, no gen_call
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0077, 4'b0001);
        axi_write(ADDR_SLV_CTRL, 32'h0000_0001, 4'b0001);   // assert stall
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start master
        // Wait long enough for the address phase to complete and the slave
        // to enter S_STALL after the ADDR ACK; master should still be busy.
        repeat(300) @(cb);
        axi_read (ADDR_STATUS);
        check_eq("T37_master_still_busy",  read_data & 32'h1, 32'h0000_0001);
        // Drop stall and let the byte arrive (then the auto-stall on
        // rx_pending kicks in -- read SLV_RX to release).
        axi_write(ADDR_SLV_CTRL, 32'h0000_0000, 4'b0001);
        begin : T37_WAIT_PENDING
            integer t37_to;
            t37_to = 8000;
            axi_read(ADDR_SLV_STATUS);
            while ((read_data[2] === 1'b0) && t37_to > 0) begin
                repeat(8) @(cb);
                axi_read(ADDR_SLV_STATUS);
                t37_to = t37_to - 1;
            end
        end : T37_WAIT_PENDING
        axi_read (ADDR_SLV_RX);
        check_eq("T37_slv_rx_data",        read_data, 32'h0000_0077);
        wait_for_idle;

        // ------------------------------------------------------------------
        // T38: NACK on a 7-bit address (write, absent device). The master
        // stops after the address byte, with a STOP; no TX byte is popped.
        // ------------------------------------------------------------------
        $display("--- T38: NACK on a 7-bit address (write, absent device) ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // clear FIFOs
        axi_write(ADDR_DEV_ADDR, 32'h0000_0050, 4'b0001);   // nothing answers at 0x50
        axi_write(ADDR_LEN,      32'h0000_0003, 4'b0011);   // TX_LEN=3, RX_LEN=0
        axi_write(ADDR_WDATA,    32'h0000_00AA, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_00BB, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_00CC, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);   // start
        wait_for_idle;
        axi_read(ADDR_STATUS);
        check_eq("T38_addr_nack",    {31'b0, read_data[1]},    32'h0000_0001);
        check_eq("T38_data_ack_clr", {31'b0, read_data[2]},    32'h0000_0000);
        check_eq("T38_bus_err_clr",  {31'b0, read_data[3]},    32'h0000_0000);
        check_eq("T38_tx_count",     {24'b0, read_data[15:8]}, 32'h0000_0003);
        check_eq("T38_mon_bytes",    mon_byte_cnt,             32'h0000_0001);
        check_eq("T38_mon_addr",     {24'b0, mon_bytes[0]},    32'h0000_00A0);
        check_eq("T38_mon_stops",    mon_stop_cnt,             32'h0000_0001);

        // ------------------------------------------------------------------
        // T39: NACK on a 7-bit address (read, absent device). No 0xFF bytes
        // reach the RX FIFO.
        // ------------------------------------------------------------------
        $display("--- T39: NACK on a 7-bit address (read, absent device) ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0200, 4'b0011);   // TX_LEN=0, RX_LEN=2
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);
        wait_for_idle;
        axi_read(ADDR_STATUS);
        check_eq("T39_addr_nack",    {31'b0, read_data[1]},    32'h0000_0001);
        check_eq("T39_rx_count",     {24'b0, read_data[23:16]}, 32'h0000_0000);
        check_eq("T39_mon_bytes",    mon_byte_cnt,             32'h0000_0001);
        check_eq("T39_mon_addr",     {24'b0, mon_bytes[0]},    32'h0000_00A1);
        check_eq("T39_mon_stops",    mon_stop_cnt,             32'h0000_0001);

        // ------------------------------------------------------------------
        // T40: NACK on the 2nd of 3 written bytes. The master stops, the 3rd
        // byte stays in the TX FIFO and STATUS.data_ack keeps the NACK; the
        // next write starts clean.
        // ------------------------------------------------------------------
        $display("--- T40: NACK on the 2nd of 3 written bytes ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0003, 4'b0011);   // TX_LEN=3, RX_LEN=0
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0022, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0033, 4'b0001);
        slave_nack_at = 1;                                  // withhold the ACK of byte 1
        fork
            slave_response(1'b1, 1'b1, 4'd2, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        slave_nack_at = -1;
        axi_read(ADDR_STATUS);
        check_eq("T40_addr_ack",     {31'b0, read_data[1]},    32'h0000_0000);
        check_eq("T40_data_nack",    {31'b0, read_data[2]},    32'h0000_0001);
        check_eq("T40_bus_err_clr",  {31'b0, read_data[3]},    32'h0000_0000);
        check_eq("T40_tx_count",     {24'b0, read_data[15:8]}, 32'h0000_0001);  // 3rd byte unsent
        check_eq("T40_mon_bytes",    mon_byte_cnt,             32'h0000_0003);
        check_eq("T40_mon_b2",       {24'b0, mon_bytes[2]},    32'h0000_0022);
        check_eq("T40_mon_stops",    mon_stop_cnt,             32'h0000_0001);
        // The next transaction clears the NACK flags.
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);   // drop the unsent byte
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_0044, 4'b0001);
        fork
            slave_response(1'b1, 1'b1, 4'd1, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        axi_read(ADDR_STATUS);
        check_eq("T40_next_acks",    {30'b0, read_data[2:1]},  32'h0000_0000);
        check_eq("T40_next_byte",    {24'b0, mon_bytes[1]},    32'h0000_0044);

        // ------------------------------------------------------------------
        // T41: NACK on the 10-bit W-prefix (absent device). The master stops
        // after the first address byte.
        // ------------------------------------------------------------------
        $display("--- T41: NACK on the 10-bit W-prefix (absent device) ---");
        mon_clear;
        axi_write(32'h0000_001C, 32'h0000_0001, 4'b0001);   // ADDR_CFG.addr10 = 1
        axi_write(ADDR_DEV_ADDR, 32'h0000_02A5, 4'b0011);   // dev_addr = 0x2A5
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_LEN,      32'h0000_0001, 4'b0011);
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        axi_write(ADDR_CTRL,     32'h0000_0001, 4'b0001);
        wait_for_idle;
        axi_read(ADDR_STATUS);
        check_eq("T41_addr_nack",    {31'b0, read_data[1]},    32'h0000_0001);
        check_eq("T41_tx_count",     {24'b0, read_data[15:8]}, 32'h0000_0001);
        check_eq("T41_mon_bytes",    mon_byte_cnt,             32'h0000_0001);
        check_eq("T41_mon_prefix",   {24'b0, mon_bytes[0]},    32'h0000_00F4);
        check_eq("T41_mon_stops",    mon_stop_cnt,             32'h0000_0001);

        // ------------------------------------------------------------------
        // T42: NACK on the 10-bit second address byte (A7..A0). The slave ACKs
        // the W-prefix, then withholds the ACK of A7..A0; the master stops.
        // ------------------------------------------------------------------
        $display("--- T42: NACK on the 10-bit A7..A0 byte ---");
        mon_clear;
        axi_write(ADDR_CTRL,     32'h0000_0002, 4'b0001);
        axi_write(ADDR_WDATA,    32'h0000_0011, 4'b0001);
        slave_nack_addr2 = 1'b1;
        fork
            slave_response_10bit(1'b1, 1'b1, 4'd0, 4'd0, 64'h0);
            begin
                axi_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
                wait_for_idle;
            end
        join
        slave_nack_addr2 = 1'b0;
        axi_read(ADDR_STATUS);
        check_eq("T42_addr_nack",    {31'b0, read_data[1]},    32'h0000_0001);
        check_eq("T42_tx_count",     {24'b0, read_data[15:8]}, 32'h0000_0001);
        check_eq("T42_mon_bytes",    mon_byte_cnt,             32'h0000_0002);
        check_eq("T42_mon_prefix",   {24'b0, mon_bytes[0]},    32'h0000_00F4);
        check_eq("T42_mon_addr_low", {24'b0, mon_bytes[1]},    32'h0000_00A5);
        check_eq("T42_mon_stops",    mon_stop_cnt,             32'h0000_0001);
        axi_write(32'h0000_001C, 32'h0000_0000, 4'b0001);   // back to 7-bit addressing

        // ------------------------------------------------------------------
        // T43: Second write while the first B is pending (one write in flight)
        // ------------------------------------------------------------------
        $display("--- T43: Write with B pending ---");
        begin : T43
            integer b_count, k, aw_seen, w_seen;
            axi_write(ADDR_CTRL, 32'h0000_0002, 4'b0001);          // clear_fifos
            s_axi_bready <= 1'b0;
            axi_write(ADDR_WDATA, 32'h0000_005A, 4'b0001);         // returns at BVALID
            @(cb);
            s_axi_awaddr  <= ADDR_WDATA;
            s_axi_wdata   <= 32'h0000_00C3;
            s_axi_wstrb   <= 4'b0001;
            s_axi_awvalid <= 1'b1;
            s_axi_wvalid  <= 1'b1;
            aw_seen = 0; w_seen = 0;                               // every clock of the hold-off window
            repeat (6) begin
                @(cb);
                if (cb.s_axi_awready) aw_seen = aw_seen + 1;
                if (cb.s_axi_wready)  w_seen  = w_seen + 1;
            end
            check_eq("T43_aw_held_off", aw_seen, 32'h0);
            check_eq("T43_w_held_off",  w_seen,  32'h0);
            b_count = 0;
            s_axi_bready <= 1'b1;
            for (k = 0; k < 20; k = k + 1) begin
                @(cb);
                if (cb.s_axi_bvalid) b_count = b_count + 1;        // bready is high
                if (cb.s_axi_awready && s_axi_awvalid) s_axi_awvalid <= 1'b0;
                if (cb.s_axi_wready  && s_axi_wvalid)  s_axi_wvalid  <= 1'b0;
            end
            check_eq("T43_two_resp", b_count, 32'd2);
            axi_read(ADDR_STATUS);
            check_eq("T43_tx_count_2", {24'b0, read_data[15:8]}, 32'h0000_0002);
            axi_read(ADDR_WDATA);                                  // read-back: the last byte pushed
            check_eq("T43_last_byte", read_data & 32'hFF, 32'h0000_00C3);
            axi_write(ADDR_CTRL, 32'h0000_0002, 4'b0001);
        end

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : axim_i2c_tb
`default_nettype wire
