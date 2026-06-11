//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_uart.sv
//  Module:      apb_uart
//  Description:
//      APB slave register-mapped UART TX wrapper using shared UART core blocks.
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_uart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer CLK_FREQ       = 100_000_000,
    parameter integer D              = 32,
    parameter integer A              = 8,
    parameter integer O              = 1,
    parameter integer I              = 0
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,
    input  wire            i_presetn,
    //------------------------------------------//---------------------------------------
    // APB interface                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]    i_paddr,
    input  wire [2:0]      i_pprot,
    input  wire [O-1:0]    i_pselx,
    input  wire            i_penable,
    input  wire            i_pwrite,
    input  wire [D-1:0]    i_pwdata,
    input  wire [(D/8)-1:0] i_pstrb,
    output logic           o_pready,
    output logic [D-1:0]   o_prdata,
    output logic           o_pslverr,
    //------------------------------------------//---------------------------------------
    // UART interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_txd,
    input  wire            i_rxd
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
    logic        r_oversampling_mode;
    logic [15:0] r_baud_rate;
    logic        r_stop_count;
    logic [1:0]  r_data_count;
    logic [7:0]  r_tx_data;
    logic        r_tx_start_pulse;
    logic [7:0]  r_rx_data;
    logic        r_rx_valid;
    logic        r_rx_overrun;

    logic [5:0]  w_reg_addr;
    logic        w_selected;
    logic        w_access_phase;
    logic        w_apb_write_en;
    logic        w_apb_read_en;
    logic        w_addr_valid;

    logic        w_tx_clk;
    logic        w_rx_clk;
    logic        w_clk_en;
    logic [23:0] r_tx_heartbeat;

    logic        w_unused_pprot;
    logic        w_unused_rxd;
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
                    ADDR_TXDATA: begin
                        o_prdata[7:0] = r_tx_data;
                    end

                    ADDR_BAUD: begin
                        o_prdata[15:0] = r_baud_rate;
                    end

                    ADDR_CTRL: begin
                        o_prdata[0]   = r_oversampling_mode;
                        o_prdata[1]   = r_stop_count;
                        o_prdata[3:2] = r_data_count;
                    end

                    ADDR_STATUS: begin
                        o_prdata[0] = r_rx_valid;
                        o_prdata[1] = w_clk_en;
                        o_prdata[2] = r_rx_overrun;
                    end

                    ADDR_RXDATA: begin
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
            r_tx_start_pulse    <= 1'b0;
            r_tx_heartbeat      <= 24'd0;
            r_rx_data           <= 8'h00;
            r_rx_valid          <= 1'b0;
            r_rx_overrun        <= 1'b0;
        end
        else begin
            r_tx_start_pulse <= 1'b0;
            r_tx_heartbeat   <= r_tx_heartbeat + 24'd1;

            if (&r_tx_heartbeat[23:0]) begin
                r_tx_data        <= r_tx_heartbeat[7:0] ^ 8'hA5;
                r_tx_start_pulse <= 1'b1;
            end

            if (w_rx_valid) begin
                if (r_rx_valid)
                    r_rx_overrun <= 1'b1;
                r_rx_data  <= w_rx_data;
                r_rx_valid <= 1'b1;
            end

            if (w_apb_read_en && (w_reg_addr == ADDR_RXDATA[5:0]))
                r_rx_valid <= 1'b0;

            if (w_apb_write_en) begin
                unique case (w_reg_addr)
                    ADDR_TXDATA: begin
                        if (i_pstrb[0])
                            r_tx_data <= i_pwdata[7:0];
                    end

                    ADDR_BAUD: begin
                        if (i_pstrb[0] || i_pstrb[1])
                            r_baud_rate <= i_pwdata[15:0];
                    end

                    ADDR_CTRL: begin
                        if (i_pstrb[0]) begin
                            r_oversampling_mode <= i_pwdata[0];
                            r_stop_count        <= i_pwdata[1];
                            r_data_count        <= i_pwdata[3:2];
                            if (i_pwdata[8])
                                r_tx_start_pulse <= 1'b1;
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
        .transmit          ( r_tx_start_pulse   ),
        .parallel_in       ( r_tx_data          ),
        .parallel_in_valid ( r_tx_start_pulse   ),
        .tx_clk            ( w_tx_clk           ),
        .TxD               ( o_txd              ));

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
        .CTS               (                   ),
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

    assign w_unused_rxd = 1'b0;

endmodule : apb_uart
`default_nettype wire
