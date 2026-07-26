//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_uart.sv
//  Module:      apb_uart
//  Description:
//      APB slave register-mapped UART. TX + RX for a CPU-driven console.
//
//  REWORK (2026-06-18) - TX made usable from the 6502:
//    1. A write to TXDATA ($00) now TRANSMITS the byte (pulses `transmit`),
//       instead of only loading a register. (Data is registered one cycle, then
//       the trigger fires, so the P2S latches the correct byte.)
//    2. STATUS bit 3 = TX-ready (= ~tx_busy), driven from the transmitter's new
//       o_busy plus a wrapper "in-flight" latch that asserts immediately on the
//       write (so software polling right after a write sees BUSY, not READY).
//    3. The free-running TX heartbeat is gated behind TX_HEARTBEAT (default 0).
//    4. Dropped the CTRL bit-8 self-trigger (TXDATA write is the trigger now).
//  RX is unchanged (uart_rx_simple @ fixed 9600; rx_valid clears on RXDATA read).
//
//  STATUS register ($0C) bit map (read):
//      [0] rx_valid   - a received byte is waiting   (UART_RXRDY = $01)
//      [1] clk_en     - UART timing enable state
//      [2] rx_overrun - RX overran (clear via CTRL[9])
//      [3] tx_ready   - OK to write TXDATA           (UART_TXRDY = $08)
//
//  Date:        2026-06-03 (reworked 2026-06-18)
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_uart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer CLK_FREQ     = 100_000_000, // [32] APB clock frequency (Hz)
    parameter integer D            = 32,          // [32] APB data bus width (bits)
    parameter integer A            = 8,           // [32] APB address bus width (bits)
    parameter integer O            = 1,           // [32] APB slave select width (number of slaves)
    parameter integer I            = 0,           // [32] APB slave index (0..O-1)
    parameter bit     TX_HEARTBEAT = 1'b0         // [ 1] legacy free-running TX ping (debug)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // [  1] APB clock
    input  wire            i_presetn,           // [  1] APB active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]    i_paddr,             // [  8] APB address bus
    input  wire [2:0]      i_pprot,             // [  3] APB protection type (ignored)
    input  wire [O-1:0]    i_pselx,             // [  1] APB slave select (one-hot)
    input  wire            i_penable,           // [  1] APB enable
    input  wire            i_pwrite,            // [  1] APB write enable
    input  wire [D-1:0]    i_pwdata,            // [ 32] APB write data bus
    input  wire [(D/8)-1:0] i_pstrb,            // [  4] APB write strobes (byte enables)
    output logic           o_pready,            // [  1] APB ready
    output logic [D-1:0]   o_prdata,            // [ 32] APB read data bus
    output logic           o_pslverr,           // [  1] APB slave error
    //------------------------------------------//---------------------------------------
    // UART interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_txd,               // [  1] UART transmit data
    input  wire            i_rxd                // [  1] UART receive data
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_TXDATA = 'h00;
    localparam logic [A-1:0] ADDR_BAUD   = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_STATUS = 'h0C;
    localparam logic [A-1:0] ADDR_RXDATA = 'h10;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic        r_oversampling_mode;   // 0=16x oversampling, 1=8x oversampling
    logic [15:0] r_baud_rate;           // baud rate divisor (UART clock = pclk/(baud+1))
    logic        r_stop_count;          // 0=1 stop bit, 1=2 stop bits
    logic [1:0]  r_data_count;          // 00=5 bits, 01=6 bits, 10=7 bits, 11=8 bits
    logic [7:0]  r_tx_data;             // stage: data registered, fire trigger next cycle
    logic        r_tx_go;               // single-cycle transmit trigger to the FSM
    logic        r_tx_pending;          // stage: data registered, fire trigger next cycle
    logic        r_tx_busy;             // wrapper in-flight latch (set on write, clear on done)
    logic        r_tx_seen_active;      // observed the transmitter actually start the frame
    logic [7:0]  r_rx_data;             // received byte (from the RX FSM)
    logic        r_rx_valid;            // RX data valid (set by RX FSM, cleared on RXDATA read)
    logic        r_rx_overrun;          // RX overrun (set by RX FSM, cleared via CTRL[9])
    logic [23:0] r_tx_heartbeat;        // legacy free-running TX ping (debug only, gated by TX_HEARTBEAT)
    logic [5:0]  w_reg_addr;            // APB register address (6 bits for 64-byte space)
    logic        w_selected;            // APB slave selected (i_pselx[I])
    logic        w_access_phase;        // APB access phase (selected + penable)
    logic        w_apb_write_en;        // APB write enable (access phase + pwrite)
    logic        w_apb_read_en;         // APB read enable (access phase + ~pwrite)
    logic        w_addr_valid;          // APB address is valid (matches one of the defined registers)
    logic        w_tx_clk;              // transmitter clock (from timing generator)
    logic        w_rx_clk;              // receiver clock (from timing generator)
    logic        w_clk_en;              // UART timing generator clock enable (from timing generator)
    logic        w_tx_busy;             // transmitter FSM busy (state != IDLE)
    // Sink unused APB input bits (upper address, upper write-data, upper byte strobes).
    logic        w_unused_pprot;
    logic        w_unused_inputs;
    logic        w_uart_capture;
    logic        w_uart_rts;
    logic [7:0]  w_rx_data;
    logic        w_rx_valid;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_selected      = i_pselx[I];
    assign w_access_phase  = w_selected & i_penable;
    assign w_apb_write_en  = w_access_phase & i_pwrite;
    assign w_apb_read_en   = w_access_phase & ~i_pwrite;
    assign w_reg_addr      = i_paddr[5:0];

    assign w_addr_valid = (w_reg_addr == ADDR_TXDATA[5:0]) ||
                          (w_reg_addr == ADDR_BAUD[5:0])   ||
                          (w_reg_addr == ADDR_CTRL[5:0])   ||
                          (w_reg_addr == ADDR_STATUS[5:0]) ||
                          (w_reg_addr == ADDR_RXDATA[5:0]);

    assign w_unused_pprot  = ^i_pprot;
    // Sink unused APB input bits (upper address, upper write-data, upper byte strobes).
    assign w_unused_inputs = &{1'b0, i_paddr[7:6], i_pwdata[31:16], i_pstrb[3:2]};

    assign w_uart_capture = 1'b0;
    assign w_uart_rts     = 1'b0;

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_selected && w_access_phase) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            if (w_apb_read_en) begin
                unique case (w_reg_addr)
                    ADDR_TXDATA[5:0]: begin
                        o_prdata[7:0] = r_tx_data;
                    end

                    ADDR_BAUD[5:0]: begin
                        o_prdata[15:0] = r_baud_rate;
                    end

                    ADDR_CTRL[5:0]: begin
                        o_prdata[0]   = r_oversampling_mode;
                        o_prdata[1]   = r_stop_count;
                        o_prdata[3:2] = r_data_count;
                    end

                    ADDR_STATUS[5:0]: begin
                        o_prdata[0] = r_rx_valid;
                        o_prdata[1] = w_clk_en;
                        o_prdata[2] = r_rx_overrun;
                        o_prdata[3] = ~r_tx_busy;   // TX-ready (UART_TXRDY = $08)
                    end

                    ADDR_RXDATA[5:0]: begin
                        o_prdata[7:0] = r_rx_data;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : APB_READ_MUX

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_oversampling_mode <= 1'b0;
            r_baud_rate         <= 16'd9600;
            r_stop_count        <= 1'b0;
            r_data_count        <= 2'b11;
            r_tx_data           <= 8'h00;
            r_tx_go             <= 1'b0;
            r_tx_pending        <= 1'b0;
            r_tx_busy           <= 1'b0;
            r_tx_seen_active    <= 1'b0;
            r_tx_heartbeat      <= 24'd0;
            r_rx_data           <= 8'h00;
            r_rx_valid          <= 1'b0;
            r_rx_overrun        <= 1'b0;
        end
        else begin
            r_tx_go <= 1'b0;

            // ---- Stage the trigger one cycle behind the data load ----
            if (r_tx_pending) begin
                r_tx_go      <= 1'b1;
                r_tx_pending <= 1'b0;
            end

            // ---- TX in-flight tracking: set on write, clear when FSM done ----
            if (r_tx_busy) begin
                if (w_tx_busy)
                    r_tx_seen_active <= 1'b1;
                if (r_tx_seen_active && !w_tx_busy)
                    r_tx_busy <= 1'b0;
            end

            // ---- Optional legacy heartbeat (debug only) ----
            if (TX_HEARTBEAT) begin
                r_tx_heartbeat <= r_tx_heartbeat + 24'd1;
                if (&r_tx_heartbeat[23:0] && !r_tx_busy) begin
                    r_tx_data        <= r_tx_heartbeat[7:0] ^ 8'hA5;
                    r_tx_busy        <= 1'b1;
                    r_tx_pending     <= 1'b1;
                    r_tx_seen_active <= 1'b0;
                end
            end

            // ---- RX capture ----
            if (w_rx_valid) begin
                if (r_rx_valid)
                    r_rx_overrun <= 1'b1;
                r_rx_data  <= w_rx_data;
                r_rx_valid <= 1'b1;
            end

            if (w_apb_read_en && (w_reg_addr == ADDR_RXDATA[5:0]))
                r_rx_valid <= 1'b0;

            // ---- APB writes ----
            if (w_apb_write_en) begin
                unique case (w_reg_addr)
                    ADDR_TXDATA[5:0]: begin
                        // Transmit-on-write: load data, arm the staged trigger.
                        if (i_pstrb[0] && !r_tx_busy) begin
                            r_tx_data        <= i_pwdata[7:0];
                            r_tx_busy        <= 1'b1;
                            r_tx_pending     <= 1'b1;
                            r_tx_seen_active <= 1'b0;
                        end
                    end

                    ADDR_BAUD[5:0]: begin
                        if (i_pstrb[0] || i_pstrb[1])
                            r_baud_rate <= i_pwdata[15:0];
                    end

                    ADDR_CTRL[5:0]: begin
                        if (i_pstrb[0]) begin
                            r_oversampling_mode <= i_pwdata[0];
                            r_stop_count        <= i_pwdata[1];
                            r_data_count        <= i_pwdata[3:2];
                            if (i_pwdata[9])
                                r_rx_overrun <= 1'b0;
                        end
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    uart_timing_generator
    #(  .CLK_FREQ ( CLK_FREQ ))
    u_uart_timing
    (   .clk               ( i_pclk               ),
        .rstn              ( i_presetn            ),
        .baud_rate         ( r_baud_rate          ),
        .oversampling_mode ( r_oversampling_mode  ),
        .tx_clk            ( w_tx_clk             ),
        .rx_clk            ( w_rx_clk             ),
        .clk_en            ( w_clk_en             ));

    uart_transmitter
    #(  .CLK_FREQ ( CLK_FREQ ),
        .D        ( 8        ))
    u_uart_transmitter
    (   .clk               ( i_pclk             ),
        .rstn              ( i_presetn          ),
        .oversampling_mode ( r_oversampling_mode),
        .baud_rate         ( r_baud_rate        ),
        .stop_count        ( r_stop_count       ),
        .data_count        ( r_data_count       ),
        .transmit          ( r_tx_go            ),
        .parallel_in       ( r_tx_data          ),
        .parallel_in_valid ( r_tx_go            ),
        .tx_clk            ( w_tx_clk           ),
        .TxD               ( o_txd              ),
        .o_busy            ( w_tx_busy          ));

    uart_receiver
    #(  .CLK_FREQ ( CLK_FREQ ),
        .D        ( 8        ))
    u_uart_receiver
    (   .clk               ( i_pclk             ),
        .rstn              ( i_presetn          ),
        .oversampling_mode ( r_oversampling_mode),
        .baud_rate         ( r_baud_rate        ),
        .stop_count        ( r_stop_count       ),
        .data_count        ( r_data_count       ),
        .capture           ( w_uart_capture     ),
        .rx_clk            ( w_rx_clk           ),
        .RTS               ( w_uart_rts         ),
        /* verilator lint_off PINCONNECTEMPTY */
        .CTS               (                   ),
        /* verilator lint_on PINCONNECTEMPTY */
        .RxD               ( i_rxd              ));

    uart_rx_simple #(
        .CLK_FREQ          ( CLK_FREQ           ),
        .BAUD              ( 9_600              )
    ) u_uart_rx_simple (
        .i_clk             ( i_pclk             ),
        .i_rstn            ( i_presetn          ),
        .i_rxd             ( i_rxd              ),
        .o_data            ( w_rx_data          ),
        .o_valid           ( w_rx_valid         )
    );

endmodule : apb_uart
`default_nettype wire
