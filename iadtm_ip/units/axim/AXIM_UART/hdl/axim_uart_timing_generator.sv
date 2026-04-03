


`default_nettype none
module axim_uart_timing_generator
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter int CLK_FREQ = 100_000_000    // Clock frequency in Hz
)  (//--------------------------------------//---------------------------------
    // Global Signals                       //
    //--------------------------------------//---------------------------------
    input wire        clk,                  // Clock signal
    input wire        rstn,                 // Active-low reset signal
    //--------------------------------------//---------------------------------
    // Configuration Signals                // Descriptions
    //--------------------------------------//---------------------------------
    input wire [15:0] baud_rate,            // Baud rate for uart communication
    input wire        oversampling_mode,    // Oversampling mode (0: 16x, 1: 13x)
    //--------------------------------------//---------------------------------
    // Timing Strobes and clocks            // Descriptions
    //--------------------------------------//---------------------------------
    output reg        tx_clk,               // Transmit clock signal
    output reg        rx_clk,               // Receive clock signal
    output reg        clk_en                // Clock enable signal
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------


    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    reg [15:0] baud_period;
    reg [15:0] baud_duty;
    reg [15:0] clk_div;

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinataional Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------
    always@(posedge clk) begin
        baud_period <= CLK_FREQ / (baud_rate * ((oversampling_mode == 1) ? 13 : 16));
        baud_duty    <= baud_period / 2;
    end

    always@(posedge clk, negedge rstn)
        if (~rstn) begin
            tx_clk <= 1'b0;
            rx_clk <= 1'b0;
        end
        else begin
            // Generate timing clocks and divided clock based on baud rate
            if (clk_div == baud_duty - 1) begin
                tx_clk  <= ~tx_clk;
                rx_clk  <= ~rx_clk;
                clk_div <= 0; // Reset clk_div after one full period
            end else begin
                clk_div <= clk_div + 1;
            end
            tx_clk <= 1'b0; // ~tx_clk  (clk_div == baud_duty - 1);
            rx_clk <= (baud_duty == 0) ? 1'b0 : (clk_div == baud_duty - 1);
            clk_div <= clk_div + 1;
            clk_en <= (clk_div == baud_duty - 1);
        end

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

    

endmodule : axim_uart_timing_generator
`default_nettype wire

