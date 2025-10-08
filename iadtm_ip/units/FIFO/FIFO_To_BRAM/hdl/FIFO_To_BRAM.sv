//---------------------------------------------------------------------------------------
// Copyright
// Company:     It's All Digital To Me Corp
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: 
//---------------------------------------------------------------------------------------
module FIFO_To_BRAM
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int       A = 32,                 // Address bus width in bits.    
    parameter int       D = 32,                 // Data bus width in bits
    parameter int       N = 4096                // How many elements to transfer
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk,                    // Core clock
    input  wire         rstn,                   // Core reset (Active-Low)
    //------------------------------------------//---------------------------------------
    // Configuration Interface                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         arm,                    // Enable transfers
    //------------------------------------------//---------------------------------------
    // FIFO Interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         fifo_rena,              // FIFO Read enable
    input  wire [D-1:0] fifo_rdata,             // FIFO Read data
    input  wire         fifo_empty,             // FIFO No more read data...
    //------------------------------------------//---------------------------------------
    // BRAM Interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [A-1:0] bram_addr,              // ADC Block RAM address
    output wire [D-1:0] bram_wdata,             // ADC Block RAM write data
    input  wire [D-1:0] bram_rdata,             // ADC Block RAM read data
    output wire         bram_ena,               // ADC Block RAM read/write enable
    output wire [  3:0] bram_wena               // ADC Block RAM write enable Flags 
);
    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign fifo_rena = fifo_empty;
    assign bram_ena  = ~fifo_empty;
    assign bram_wena = ~fifo_empty;
    assign bram_wdata = fifo_rdata;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rstn)
        if (~rstn) begin
            bram_addr <= 'd0;
        end
        else begin
            bram_addr <= A'(bram_addr + fifo_rena);
        end
    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

endmodule : FIFO_ToBRAM