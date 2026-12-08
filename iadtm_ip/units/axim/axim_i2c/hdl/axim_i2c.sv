//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        axim_i2c.sv
//  Module:      axim_i2c
//  Description:
//      AXI4-Lite slave register-mapped I2C master with multi-byte
//      transactions, repeated-START, clock stretching, and bus-error
//      recovery.
//
//      Software programs DEV_ADDR + LEN (TX_LEN, RX_LEN), pushes TX
//      bytes by writing WDATA repeatedly, kicks the transaction with
//      CTRL[0]=1, polls STATUS.busy (or services o_irq), then pops RX
//      bytes by reading RDATA repeatedly.
//
//      A single launched transaction performs:
//          (W phase if TX_LEN>0): START, ADDR+W, ACK, TX bytes...
//          (Repeated-START if both TX_LEN>0 and RX_LEN>0)
//          (R phase if RX_LEN>0): START, ADDR+R, ACK, RX bytes (M-ACK
//          on all but last, M-NACK on last)
//          STOP
//
//      This covers all common I2C patterns:
//          - Pure write:           TX_LEN>0, RX_LEN=0
//          - Pure read:            TX_LEN=0, RX_LEN>0
//          - Register read:        TX_LEN=1, RX_LEN>0 (write reg-addr,
//                                   repeated-START, read N bytes)
//
//      Both SCL and SDA are open-drain at the boundary. SCL stretching
//      from the slave is detected via i_scl_in (the SCL divider pauses
//      while the line stays low after a master release). A stuck-low
//      SDA timeout aborts the transaction with STATUS.bus_err = 1;
//      CTRL.recover triggers a 9-pulse SCL + STOP recovery sequence.
//
//      DEV_ADDR writes with bit 7 set return SLVERR (out of range).
//
//  Date:        2026-05-15
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_i2c
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int A            = 32,            // AXI address width in bits
    parameter int D            = 32,            // AXI data    width in bits
    parameter int SCL_DIV      = 4,             // Default AXI clocks per SCL half-period.
                                                // Forwarded to SCL_DIV_LOW / SCL_DIV_HIGH
                                                // when those are left at their defaults.
    parameter int SCL_DIV_LOW  = SCL_DIV,       // AXI clocks while SCL is held low.
                                                // Set > SCL_DIV_HIGH for Fast-mode (400
                                                // kHz, tLOW > tHIGH) and Fast-mode-plus.
    parameter int SCL_DIV_HIGH = SCL_DIV,       // AXI clocks while SCL is released high.
    parameter int STRETCH_TO   = 1024,          // Stretch / bus-error timeout (SCL ticks)
    parameter int FIFO_DEPTH   = 16             // TX/RX buffer depth (must be power of 2)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,               // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // AXI4-Lite Write Address Channel          //
    //------------------------------------------//
    input  wire           i_s_axi_awvalid,
    output reg            o_s_axi_awready,
    input  wire [  A-1:0] i_s_axi_awaddr,
    //------------------------------------------//
    // AXI4-Lite Write Data Channel             //
    //------------------------------------------//
    input  wire           i_s_axi_wvalid,
    output reg            o_s_axi_wready,
    input  wire [  D-1:0] i_s_axi_wdata,
    input  wire [D/8-1:0] i_s_axi_wstrb,
    //------------------------------------------//
    // AXI4-Lite Write Response Channel         //
    //------------------------------------------//
    output reg            o_s_axi_bvalid,
    input  wire           i_s_axi_bready,
    output reg  [    1:0] o_s_axi_bresp,
    //------------------------------------------//
    // AXI4-Lite Read Address Channel           //
    //------------------------------------------//
    input  wire           i_s_axi_arvalid,
    output reg            o_s_axi_arready,
    input  wire [  A-1:0] i_s_axi_araddr,
    //------------------------------------------//
    // AXI4-Lite Read Data Channel              //
    //------------------------------------------//
    output reg            o_s_axi_rvalid,
    input  wire           i_s_axi_rready,
    output reg  [  D-1:0] o_s_axi_rdata,
    output reg  [    1:0] o_s_axi_rresp,
    //------------------------------------------//---------------------------------------
    // I2C Bus (open-drain)                     // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire           io_scl,               // I2C clock (open-drain; needs pull-up)
    inout  wire           io_sda,               // I2C data  (open-drain; needs pull-up)
    //------------------------------------------//---------------------------------------
    // AXI-Stream TX sideband (DMA push into TX FIFO)
    //------------------------------------------//---------------------------------------
    input  wire           i_s_axis_tx_tvalid,   // 1 = TDATA byte valid
    output wire           o_s_axis_tx_tready,   // 1 = will accept the byte this cycle
    input  wire [    7:0] i_s_axis_tx_tdata,    // Byte to push into TX FIFO
    //------------------------------------------//---------------------------------------
    // AXI-Stream RX sideband (DMA pull from RX FIFO)
    //------------------------------------------//---------------------------------------
    output wire           o_m_axis_rx_tvalid,   // 1 = RX FIFO has a byte to emit
    input  wire           i_m_axis_rx_tready,   // 1 = downstream will accept the byte
    output wire [    7:0] o_m_axis_rx_tdata,    // Head of RX FIFO
    //------------------------------------------//---------------------------------------
    // Interrupt                                //
    //------------------------------------------//
    output wire           o_irq                 // Level-sensitive IRQ
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int FIFO_W = $clog2(FIFO_DEPTH);     // 4 for depth 16
    localparam int FIFO_C = FIFO_W + 1;             // 5-bit count (0..FIFO_DEPTH)

    // Register-map addresses (full A-bit compare - no aliasing)
    localparam logic [A-1:0] ADDR_DEV_ADDR = 'h00;  // 7-bit device address (R/W, [6:0])
    localparam logic [A-1:0] ADDR_WDATA    = 'h04;  // Push to TX FIFO (W) / last-byte (R)
    localparam logic [A-1:0] ADDR_RDATA    = 'h08;  // Pop from RX FIFO (R) / dropped (W)
    localparam logic [A-1:0] ADDR_CTRL     = 'h0C;  // [0]=start [1]=clear [2]=recover
    localparam logic [A-1:0] ADDR_STATUS   = 'h10;  // busy + ACKs + bus_err + FIFO counts
    localparam logic [A-1:0] ADDR_IRQ      = 'h14;  // [0]=pending (W1C), [1]=enable
    localparam logic [A-1:0] ADDR_LEN      = 'h18;  // TX_LEN[7:0], RX_LEN[15:8]
    localparam logic [A-1:0] ADDR_ADDR_CFG = 'h1C;  // [0]=addr10 mode (0=7-bit, 1=10-bit)

    // Slave-side (i2c_slave) register file. The slave shares the io_scl /
    // io_sda boundary with the master via wired-AND of their open-drain oens,
    // so a host can either drive the master and watch its own slave (loopback)
    // or speak to a remote master / slave on the same bus.
    localparam logic [A-1:0] ADDR_SLV_CFG    = 'h20;  // [6:0]=dev_addr, [8]=gen_call_en
    localparam logic [A-1:0] ADDR_SLV_TX     = 'h24;  // [7:0]=byte to drive on master-issued reads
    localparam logic [A-1:0] ADDR_SLV_RX     = 'h28;  // [7:0]=last received byte (RO; read clears pending)
    localparam logic [A-1:0] ADDR_SLV_STATUS = 'h2C;  // [0]=addr_match, [1]=gen_call, [2]=rx_pending
    localparam logic [A-1:0] ADDR_SLV_CTRL   = 'h30;  // [0]=stall (drive i_stall on the slave)

    localparam logic [1:0]   AXI_RESP_OKAY   = 2'b00;
    localparam logic [1:0]   AXI_RESP_SLVERR = 2'b10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Register file
    reg  [9:0]        r_dev_addr;
    reg               r_addr10;          // 0 = 7-bit, 1 = 10-bit addressing mode
    reg  [7:0]        r_tx_len;
    reg  [7:0]        r_rx_len;
    reg               r_start_request;
    reg               r_recover_request;
    reg               r_irq_enable;
    reg               r_irq_pending;
    reg               r_busy_prev;

    // TX / RX buffers + pointers
    reg  [7:0]        r_tx_buf [0:FIFO_DEPTH-1];
    reg  [FIFO_C-1:0] r_tx_wcnt;          // Push count from software
    reg  [FIFO_C-1:0] r_tx_rcnt;          // Pop  count from master
    reg  [7:0]        r_tx_last;          // Last byte pushed (for WDATA read-back)
    reg  [7:0]        r_rx_buf [0:FIFO_DEPTH-1];
    reg  [FIFO_C-1:0] r_rx_wcnt;          // Push count from master
    reg  [FIFO_C-1:0] r_rx_rcnt;          // Pop  count from software

    // AXI write capture
    reg               r_aw_done;
    reg               r_w_done;
    reg  [A-1:0]      r_waddr;
    reg  [D-1:0]      r_wdata_axi;
    reg  [D/8-1:0]    r_wstrb;

    // Master interconnect
    wire              w_i2c_start;
    wire              w_i2c_recover;
    wire              w_i2c_done;
    wire              w_i2c_bus_err;
    wire              w_i2c_arb_lost;
    wire              w_i2c_addr_ack;
    wire              w_i2c_data_ack;
    wire              w_tx_pop;
    wire              w_rx_push;
    wire [7:0]        w_rx_data;
    wire              w_scl_oen;
    wire              w_sda_oen;
    wire              w_scl_in;
    wire              w_sda_in;

    // Slave register file
    reg  [6:0]        r_slv_dev_addr;
    reg               r_slv_gen_call_en;
    reg  [7:0]        r_slv_tx_data;
    reg  [7:0]        r_slv_rx_data;
    reg               r_slv_rx_pending;
    reg               r_slv_stall;

    // Slave interconnect
    wire              w_slv_scl_oen;
    wire              w_slv_sda_oen;
    wire              w_slv_rx_valid;
    wire [7:0]        w_slv_rx_data;
    wire              w_slv_tx_pop;
    wire              w_slv_addr_match;
    wire              w_slv_gen_call;

    // TX FIFO head (combinational from buffer)
    wire [7:0]        w_tx_head = r_tx_buf[r_tx_rcnt[FIFO_W-1:0]];

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Start / recover pulses gated by master idle.
    assign w_i2c_start   = r_start_request   & w_i2c_done;
    assign w_i2c_recover = r_recover_request & w_i2c_done;

    // IRQ output
    assign o_irq = r_irq_pending & r_irq_enable;

    // I2C bus open-drain glue. The master and slave each drive their own
    // open-drain oen; the bus is released to the pull-up only when both
    // release. Either driver pulling low wins.
    assign io_scl   = (w_scl_oen && w_slv_scl_oen) ? 1'bz : 1'b0;
    assign io_sda   = (w_sda_oen && w_slv_sda_oen) ? 1'bz : 1'b0;
    assign w_scl_in = io_scl;
    assign w_sda_in = io_sda;

    // AXI-Stream FIFO sideband glue. AXI-Lite WDATA writes / RDATA reads
    // take priority over the stream interfaces in the same AXI cycle - the
    // stream sees TREADY=0 / TVALID=0 on that cycle and retries next cycle.
    wire w_tx_full       = (r_tx_wcnt == FIFO_C'(FIFO_DEPTH));
    wire w_rx_empty      = (r_rx_wcnt == r_rx_rcnt);
    wire w_tx_axi_push   = r_aw_done && r_w_done
                           && (r_waddr == ADDR_WDATA) && r_wstrb[0] && !w_tx_full;
    wire w_rx_axi_pop    = i_s_axi_arvalid && o_s_axi_arready
                           && (i_s_axi_araddr == ADDR_RDATA) && !w_rx_empty;
    assign o_s_axis_tx_tready = !w_tx_full  && !w_tx_axi_push;
    assign o_m_axis_rx_tvalid = !w_rx_empty && !w_rx_axi_pop;
    assign o_m_axis_rx_tdata  = r_rx_buf[r_rx_rcnt[FIFO_W-1:0]];
    wire w_tx_axis_push  = i_s_axis_tx_tvalid && o_s_axis_tx_tready;
    wire w_rx_axis_pop   = o_m_axis_rx_tvalid && i_m_axis_rx_tready;

    // AXI read of SLV_RX clears the slave's rx-pending flag in the same cycle
    // the read address handshake fires. Detected combinationally so the clear
    // sequences correctly against the slave's o_rx_valid set in WRITE_PATH.
    wire w_slv_rx_axi_read = i_s_axi_arvalid && o_s_axi_arready
                              && (i_s_axi_araddr == ADDR_SLV_RX);

    // Slave back-pressure: auto-stall whenever a byte is sitting in r_slv_rx_data
    // un-popped (prevents byte loss) plus the explicit software stall request.
    wire w_slv_i_stall   = r_slv_stall | r_slv_rx_pending;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path: captures AW/W, commits register writes, handles FIFO push, drives
    // the start/recover request latches, and edge-detects busy -> idle for the IRQ.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : WRITE_PATH
        if (!i_rst_n) begin
            o_s_axi_awready    <= 1'b1;
            o_s_axi_wready     <= 1'b1;
            o_s_axi_bvalid     <= 1'b0;
            o_s_axi_bresp      <= AXI_RESP_OKAY;
            r_aw_done          <= 1'b0;
            r_w_done           <= 1'b0;
            r_waddr            <= '0;
            r_wdata_axi        <= '0;
            r_wstrb            <= '0;
            r_dev_addr         <= 10'd0;
            r_addr10           <= 1'b0;
            r_tx_len           <= 8'd0;
            r_rx_len           <= 8'd0;
            r_start_request    <= 1'b0;
            r_recover_request  <= 1'b0;
            r_irq_enable       <= 1'b0;
            r_irq_pending      <= 1'b0;
            r_busy_prev        <= 1'b0;
            r_tx_wcnt          <= '0;
            r_tx_rcnt          <= '0;
            r_rx_wcnt          <= '0;
            r_rx_rcnt          <= '0;
            r_tx_last          <= 8'd0;
            // Slave registers: dev_addr defaults to 7'h7F (reserved per I2C spec,
            // so the internal slave stays silent until software programs it).
            r_slv_dev_addr     <= 7'h7F;
            r_slv_gen_call_en  <= 1'b0;
            r_slv_tx_data      <= 8'd0;
            r_slv_rx_data      <= 8'd0;
            r_slv_rx_pending   <= 1'b0;
            r_slv_stall        <= 1'b0;
            for (int i = 0; i < FIFO_DEPTH; i++) begin
                r_tx_buf[i] <= 8'd0;
                r_rx_buf[i] <= 8'd0;
            end
        end
        else begin
            // Slave RX event: latch byte and set pending. AXI read of SLV_RX
            // (combinational w_slv_rx_axi_read pulse) clears pending. If both
            // fire the same cycle the later assignment (set) wins, so no byte
            // is lost.
            if (w_slv_rx_axi_read) r_slv_rx_pending <= 1'b0;
            if (w_slv_rx_valid) begin
                r_slv_rx_data    <= w_slv_rx_data;
                r_slv_rx_pending <= 1'b1;
            end
            // Consume start/recover requests when the master picks them up.
            if (r_start_request && !w_i2c_done)
                r_start_request <= 1'b0;
            if (r_recover_request && !w_i2c_done)
                r_recover_request <= 1'b0;

            // Master pops next TX byte (1-cycle pulse from master)
            if (w_tx_pop) r_tx_rcnt <= r_tx_rcnt + 1'b1;

            // Master pushes a received byte (1-cycle pulse from master)
            if (w_rx_push) begin
                r_rx_buf[r_rx_wcnt[FIFO_W-1:0]] <= w_rx_data;
                r_rx_wcnt <= r_rx_wcnt + 1'b1;
            end

            // RX FIFO pop on either an AXI-Lite read of RDATA or an AXI-Stream
            // m_axis handshake. The arbitration in the combinational glue
            // guarantees only one path fires per cycle.
            if (w_rx_axi_pop || w_rx_axis_pop) begin
                r_rx_rcnt <= r_rx_rcnt + 1'b1;
            end

            // AXI-Stream TX push (DMA -> TX FIFO). Mutually exclusive with the
            // AXI-Lite WDATA push via TREADY gating.
            if (w_tx_axis_push) begin
                r_tx_buf[r_tx_wcnt[FIFO_W-1:0]] <= i_s_axis_tx_tdata;
                r_tx_wcnt <= r_tx_wcnt + 1'b1;
                r_tx_last <= i_s_axis_tx_tdata;
            end

            // AXI handshakes / commit
            if (i_s_axi_awvalid && o_s_axi_awready) begin
                r_waddr         <= i_s_axi_awaddr;
                o_s_axi_awready <= 1'b0;
                r_aw_done       <= 1'b1;
            end
            if (i_s_axi_wvalid && o_s_axi_wready) begin
                r_wdata_axi    <= i_s_axi_wdata;
                r_wstrb        <= i_s_axi_wstrb;
                o_s_axi_wready <= 1'b0;
                r_w_done       <= 1'b1;
            end
            if (r_aw_done && r_w_done) begin
                o_s_axi_bresp <= AXI_RESP_OKAY;
                case (r_waddr)
                    ADDR_DEV_ADDR: begin
                        if (r_wstrb[0]) begin
                            // 7-bit mode: bit 7 set => SLVERR (preserves the original
                            //   range-check for the legacy 7-bit address space).
                            // 10-bit mode: all eight low bits are valid (A7..A0).
                            if (!r_addr10 && r_wdata_axi[7]) begin
                                o_s_axi_bresp <= AXI_RESP_SLVERR;
                            end
                            else begin
                                r_dev_addr[7:0] <= r_wdata_axi[7:0];
                            end
                        end
                        if (r_wstrb[1]) begin
                            // Upper two bits of the 10-bit address (A9..A8).
                            // Stored unconditionally; only used by the master FSM
                            // when r_addr10 = 1.
                            r_dev_addr[9:8] <= r_wdata_axi[9:8];
                        end
                    end
                    ADDR_ADDR_CFG: begin
                        if (r_wstrb[0]) r_addr10 <= r_wdata_axi[0];
                    end
                    ADDR_WDATA: begin
                        if (r_wstrb[0]) begin
                            // Push to TX FIFO if not full
                            if (r_tx_wcnt != FIFO_C'(FIFO_DEPTH)) begin
                                r_tx_buf[r_tx_wcnt[FIFO_W-1:0]] <= r_wdata_axi[7:0];
                                r_tx_wcnt <= r_tx_wcnt + 1'b1;
                            end
                            r_tx_last <= r_wdata_axi[7:0];
                        end
                    end
                    ADDR_CTRL: begin
                        if (r_wstrb[0]) begin
                            if (r_wdata_axi[0]) r_start_request   <= 1'b1;
                            if (r_wdata_axi[2]) r_recover_request <= 1'b1;
                            // bit 1 = clear_fifos (W1P)
                            if (r_wdata_axi[1]) begin
                                r_tx_wcnt <= '0;
                                r_tx_rcnt <= '0;
                                r_rx_wcnt <= '0;
                                r_rx_rcnt <= '0;
                            end
                        end
                    end
                    ADDR_IRQ: begin
                        if (r_wstrb[0]) begin
                            if (r_wdata_axi[0]) r_irq_pending <= 1'b0;
                            r_irq_enable <= r_wdata_axi[1];
                        end
                    end
                    ADDR_LEN: begin
                        if (r_wstrb[0]) r_tx_len <= r_wdata_axi[7:0];
                        if (r_wstrb[1]) r_rx_len <= r_wdata_axi[15:8];
                    end
                    ADDR_SLV_CFG: begin
                        if (r_wstrb[0]) r_slv_dev_addr    <= r_wdata_axi[6:0];
                        if (r_wstrb[1]) r_slv_gen_call_en <= r_wdata_axi[8];
                    end
                    ADDR_SLV_TX: begin
                        if (r_wstrb[0]) r_slv_tx_data <= r_wdata_axi[7:0];
                    end
                    ADDR_SLV_CTRL: begin
                        if (r_wstrb[0]) r_slv_stall <= r_wdata_axi[0];
                    end
                    ADDR_RDATA,
                    ADDR_STATUS,
                    ADDR_SLV_RX,
                    ADDR_SLV_STATUS:
                        ; // RO: dropped with OKAY
                    default:
                        o_s_axi_bresp <= AXI_RESP_SLVERR;
                endcase
                o_s_axi_bvalid  <= 1'b1;
                r_aw_done       <= 1'b0;
                r_w_done        <= 1'b0;
            end
            // Clear bvalid when the master accepts the response, and only then take the
            // next AW and W (BUG-076: until 2026-12-07 AWREADY/WREADY rose at the commit,
            // so a second write could commit while the first B was pending and lose a
            // response).
            if (o_s_axi_bvalid && i_s_axi_bready) begin
                o_s_axi_bvalid  <= 1'b0;
                o_s_axi_awready <= 1'b1;
                o_s_axi_wready  <= 1'b1;
            end

            // IRQ rising-edge set on busy -> idle
            r_busy_prev <= ~w_i2c_done;
            if (r_busy_prev && w_i2c_done)
                r_irq_pending <= 1'b1;
        end
    end : WRITE_PATH

    // Read path: single-cycle response, RDATA reads pop from RX FIFO.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : READ_PATH
        if (!i_rst_n) begin
            o_s_axi_arready <= 1'b1;
            o_s_axi_rvalid  <= 1'b0;
            o_s_axi_rdata   <= '0;
            o_s_axi_rresp   <= AXI_RESP_OKAY;
        end
        else begin
            if (i_s_axi_arvalid && o_s_axi_arready) begin
                o_s_axi_arready <= 1'b0;
                o_s_axi_rvalid  <= 1'b1;
                case (i_s_axi_araddr)
                    ADDR_DEV_ADDR: begin
                        o_s_axi_rdata <= {{(D-10){1'b0}}, r_dev_addr};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_ADDR_CFG: begin
                        o_s_axi_rdata <= {{(D-1){1'b0}}, r_addr10};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_WDATA: begin
                        o_s_axi_rdata <= {{(D-8){1'b0}}, r_tx_last};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_RDATA: begin
                        // Pop next RX byte if any. If empty, return 0.
                        if (r_rx_wcnt != r_rx_rcnt) begin
                            o_s_axi_rdata <= {{(D-8){1'b0}},
                                              r_rx_buf[r_rx_rcnt[FIFO_W-1:0]]};
                        end
                        else begin
                            o_s_axi_rdata <= '0;
                        end
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_CTRL: begin
                        o_s_axi_rdata <= '0;
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_STATUS: begin
                        // [0]=busy, [1]=addr_ack, [2]=data_ack, [3]=bus_err,
                        // [4]=arb_lost, [7:5]=reserved,
                        // [15:8]=tx_count, [23:16]=rx_count, [31:24]=reserved
                        o_s_axi_rdata <= {
                            {(D-24){1'b0}},                                  // [31:24]
                            {(8-FIFO_C){1'b0}}, (r_rx_wcnt - r_rx_rcnt),     // [23:16]
                            {(8-FIFO_C){1'b0}}, (r_tx_wcnt - r_tx_rcnt),     // [15:8]
                            3'b0,                                            // [7:5]
                            w_i2c_arb_lost,                                  // [4]
                            w_i2c_bus_err,                                   // [3]
                            w_i2c_data_ack,                                  // [2]
                            w_i2c_addr_ack,                                  // [1]
                            ~w_i2c_done                                      // [0]
                        };
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_IRQ: begin
                        o_s_axi_rdata <= {{(D-2){1'b0}}, r_irq_enable, r_irq_pending};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_LEN: begin
                        o_s_axi_rdata <= {{(D-16){1'b0}}, r_rx_len, r_tx_len};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_SLV_CFG: begin
                        // [6:0]=dev_addr, [8]=gen_call_en
                        o_s_axi_rdata <= {{(D-9){1'b0}}, r_slv_gen_call_en, 1'b0, r_slv_dev_addr};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_SLV_TX: begin
                        o_s_axi_rdata <= {{(D-8){1'b0}}, r_slv_tx_data};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_SLV_RX: begin
                        // Reading SLV_RX returns the latched byte; clearing of
                        // r_slv_rx_pending is handled in WRITE_PATH via the
                        // combinational w_slv_rx_axi_read pulse.
                        o_s_axi_rdata <= {{(D-8){1'b0}}, r_slv_rx_data};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_SLV_STATUS: begin
                        // [0]=addr_match (live), [1]=gen_call (live), [2]=rx_pending
                        o_s_axi_rdata <= {{(D-3){1'b0}},
                                          r_slv_rx_pending,
                                          w_slv_gen_call,
                                          w_slv_addr_match};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    ADDR_SLV_CTRL: begin
                        o_s_axi_rdata <= {{(D-1){1'b0}}, r_slv_stall};
                        o_s_axi_rresp <= AXI_RESP_OKAY;
                    end
                    default: begin
                        o_s_axi_rdata <= '0;
                        o_s_axi_rresp <= AXI_RESP_SLVERR;
                    end
                endcase
            end
            if (o_s_axi_rvalid && i_s_axi_rready) begin
                o_s_axi_rvalid  <= 1'b0;
                o_s_axi_arready <= 1'b1;
            end
        end
    end : READ_PATH

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    i2c_master
    #(  .SCL_DIV      ( SCL_DIV      ),
        .SCL_DIV_LOW  ( SCL_DIV_LOW  ),
        .SCL_DIV_HIGH ( SCL_DIV_HIGH ),
        .STRETCH_TO   ( STRETCH_TO   ))
    u_master
    (   .i_clk           ( i_clk          ),
        .i_rst_n          ( i_rst_n         ),
        .i_i2c_start     ( w_i2c_start    ),
        .i_i2c_recover   ( w_i2c_recover  ),
        .o_i2c_done      ( w_i2c_done     ),
        .o_i2c_bus_err   ( w_i2c_bus_err  ),
        .o_i2c_arb_lost  ( w_i2c_arb_lost ),
        .o_i2c_addr_ack  ( w_i2c_addr_ack ),
        .o_i2c_data_ack  ( w_i2c_data_ack ),
        .i_i2c_addr10    ( r_addr10       ),
        .i_i2c_dev_addr  ( r_dev_addr     ),
        .i_i2c_tx_len    ( r_tx_len       ),
        .i_i2c_rx_len    ( r_rx_len       ),
        .o_tx_pop        ( w_tx_pop       ),
        .i_tx_data       ( w_tx_head      ),
        .o_rx_push       ( w_rx_push      ),
        .o_rx_data       ( w_rx_data      ),
        .o_scl_oen       ( w_scl_oen      ),
        .i_scl_in        ( w_scl_in       ),
        .o_sda_oen       ( w_sda_oen      ),
        .i_sda_in        ( w_sda_in       ));

    i2c_slave
    u_slave
    (   .i_clk         ( i_clk             ),
        .i_rst_n        ( i_rst_n            ),
        .i_dev_addr    ( r_slv_dev_addr    ),
        .i_gen_call_en ( r_slv_gen_call_en ),
        .i_scl         ( w_scl_in          ),
        .i_sda         ( w_sda_in          ),
        .o_scl_oen     ( w_slv_scl_oen     ),
        .o_sda_oen     ( w_slv_sda_oen     ),
        .o_rx_valid    ( w_slv_rx_valid    ),
        .o_rx_data     ( w_slv_rx_data     ),
        .o_tx_pop      ( w_slv_tx_pop      ),
        .i_tx_data     ( r_slv_tx_data     ),
        .i_stall       ( w_slv_i_stall     ),
        .o_addr_match  ( w_slv_addr_match  ),
        .o_gen_call    ( w_slv_gen_call    ));

endmodule : axim_i2c
`default_nettype wire
