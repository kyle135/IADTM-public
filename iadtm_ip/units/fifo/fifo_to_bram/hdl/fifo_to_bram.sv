//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital To Me (IADTM)
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fifo_to_bram.sv
//  Module:      fifo_to_bram
//  Description: Bridge module that reads data from a FIFO and writes it to a
//               Block RAM (BRAM) interface at sequentially incrementing
//               addresses. Transfer begins when the 'arm' input is asserted
//               and completes after N elements have been written, at which
//               point the 'done' output is raised. Deasserting 'arm' resets
//               the address counter and done flag, preparing for a new
//               transfer.
//  Date:        2025-07-15
//---------------------------------------------------------------------------------------
`default_nettype none
module fifo_to_bram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int       A = 32,                 // Address bus width in bits
    parameter int       D = 32,                 // Data bus width in bits
    parameter int       N = 4096,               // How many elements to transfer
    parameter int       B = D / 8               // Byte enable width (derived from D)
)  (//------------------------------------------//---------------------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         clk,                    // Core clock
    input  wire         rst_n,                   // Core reset (Active-Low)
    //------------------------------------------//---------------------------------------
    // Configuration Interface                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         arm,                    // Enable transfers
    output reg          done,                   // Transfer complete (N elements written)
    //------------------------------------------//---------------------------------------
    // FIFO Interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire         fifo_rena,              // FIFO Read enable
    input  wire [D-1:0] fifo_rdata,             // FIFO Read data
    input  wire         fifo_empty,             // FIFO No more read data
    //------------------------------------------//---------------------------------------
    // BRAM Interface                           // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [A-1:0] bram_addr,              // Block RAM address
    output wire [D-1:0] bram_wdata,             // Block RAM write data
    input  wire [D-1:0] bram_rdata,             // Block RAM read data (unused, kept for interface)
    output wire         bram_ena,               // Block RAM read/write enable
    output wire [B-1:0] bram_wena               // Block RAM write byte enables
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int CNT_W = $clog2(N + 1);       // Transfer counter width

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    reg  [CNT_W-1:0] xfer_count;                // Number of elements transferred
    wire              active;                    // Transfer is actively moving data

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Active when armed, FIFO has data, and transfer not yet complete
    assign active    = arm & ~fifo_empty & ~done;
    assign fifo_rena = active;
    assign bram_ena  = active;
    assign bram_wena = {B{active}};
    assign bram_wdata = fifo_rdata;

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (~rst_n) begin
            bram_addr  <= {A{1'b0}};
            xfer_count <= {CNT_W{1'b0}};
            done       <= 1'b0;
        end else if (arm) begin
            if (active) begin
                bram_addr  <= bram_addr + 1;
                xfer_count <= xfer_count + 1;
                if (xfer_count == CNT_W'(N - 1))
                    done <= 1'b1;
            end
        end else begin
            // Deasserting arm resets the transfer state for reuse
            bram_addr  <= {A{1'b0}};
            xfer_count <= {CNT_W{1'b0}};
            done       <= 1'b0;
        end
    end

endmodule : fifo_to_bram
`default_nettype wire