// Author: Kyle D. Gilsdorf

import cache_controller_pkg::*;

`default_nettype none
module cache_controller
(   //-------------------------------------------------------------------------
    // Global Signals
    //-------------------------------------------------------------------------
    input  wire                         clk,
    input  wire                         rst_n,
    //-------------------------------------------------------------------------
    // L1 Cache Interface
    //-------------------------------------------------------------------------
    input  wire [DATA_WIDTH_IN_BITS-1:0] l1_program_counter,
    output reg  [DATA_WIDTH_IN_BITS-1:0] l1_cache_line [CACHE_LINE_SIZE_IN_BYTES],
    output reg                           l1_cache_line_valid,
    //-------------------------------------------------------------------------
    // L2 Cache Interface
    //-------------------------------------------------------------------------
    output wire [DATA_WIDTH_IN_BITS-1:0] l2_cache_line_start,
    input  wire [DATA_WIDTH_IN_BITS-1:0] l2_cache_bus [CACHE_LINE_SIZE_IN_BYTES];
    input  wire                          l2_cache_line_valid,
    //-------------------------------------------------------------------------
    // Wishbone Interface
    //-------------------------------------------------------------------------


);


    generate
        if  (FLOP_OUTPUTS) begin
            always @(posedge clk, negedge rst_n) begin
                if (~rst_n) begin
                    for (i = 0; i < CACHE_LINE_SIZE_IN_BITS/CPU_WIDTH_IN_BITS; i = i + 1) begin
                        l1_cache_line[i] <= {CPU_WIDTH_IN_BITS{1'b0}};
                    end
                end
                else begin

        
                end
            end
        else begin
            always @* begin
                l1_cache_line = 
    endgenerate



    generate
        for (c = 0; c < NUMBER_OF_CACHE_LINES; c = c + 1) begin : GENERATE_CACHE_LINE_BUFFERS
            CacheBuffer
            #(
                .CACHE_LINE_SIZE_IN_BITS (CACHE_LINE_SIZE_IN_BITS)
            )
            u_CacheBuffer
            (   // Global Signals
                .clk        ( ), //
                .rst_n       ( ), //
                //
                .rddata
                .rden
                .wrdata
                .wren
            );
    endgenerate

endmodule : cache_controller
`default_nettype wire
