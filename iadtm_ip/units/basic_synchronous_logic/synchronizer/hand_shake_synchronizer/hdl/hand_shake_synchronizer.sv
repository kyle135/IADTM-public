//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        hand_shake_synchronizer.sv
// Module:      hand_shake_synchronizer
// Description: Multi-bit handshake synchronizer for safe data and request transfer
//              between asynchronous clock domains. Captures request and data on the
//              source clock, synchronizes to the destination clock, and provides
//              acknowledge and data output with metastability protection.
//---------------------------------------------------------------------------------------
`default_nettype none
module hand_shake_synchronizer
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter N = 1                     // Data bus width in bits
)  (//----------------------------------//-----------------------------------------------
    // Inputs for Handshake Interface   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire          src_clk,                // Clock signal
    input  wire          src_rst_n,               // Reset signal (active-low)
    input  wire          src_req,                // Request signal
    input  wire [N-1:0]  src_dat,                // Input data

    //----------------------------------//-----------------------------------------------
    // Outputs for Handshake Interface  // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire          dst_clk,                // Clock signal for output
    input  wire          dst_rst_n,               // Reset signal (active-low)
    output wire          dst_ack,                // Acknowledge signal
    output wire [N-1:0]  dst_dat                 // Output data
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //----------------------------------------------------------------------------------
    // Local Nets
    //----------------------------------------------------------------------------------
    // Synchronization registers
    reg          src_val_r;
    reg          src_dst_val_r1;
    reg          src_dst_val_r2;
    reg  [N-1:0] src_dat_r;
    reg  [N-1:0] dst_dat_r;
    reg  [N-1:0] dst_dat_r1;
    reg  [N-1:0] dst_dat_r2;
    reg          dst_val_r;
    reg          dst_val_r1;
    reg          dst_val_r2;
    wire         src_rdy;

    //----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //----------------------------------------------------------------------------------
    assign src_rdy = ~src_val_r & ~src_dst_val_r2 & ~src_dst_val_r1;
    assign dst_ack = dst_val_r;
    assign dst_dat = dst_dat_r;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    //      src_dst_val_r2 src_dst_val_r1  
    //        .------.       .------.      
    // <------: Q  D :<------| Q  D |<--------. dst_val_r2 
    //        |     <:<---.  |     <:<--.     |
    //        '------'    |  '------'   |     |
    // src_clk -----------'-------------'     |
    always_ff @(posedge src_clk, negedge src_rst_n) begin : DST_TO_SRC_VALID_SYNC
        if (!src_rst_n) begin
            // An acknowledge may still be in flight, so src_rdy stays low until the
            // destination's echo has been seen low through both stages.
            src_dst_val_r1 <= 1'b1;
            src_dst_val_r2 <= 1'b1;
        end
        else begin
            src_dst_val_r1 <= dst_val_r2;
            src_dst_val_r2 <= src_dst_val_r1;
        end
    end : DST_TO_SRC_VALID_SYNC

    always_ff @(posedge dst_clk, negedge dst_rst_n) begin : SRC_TO_DST_VALID_SYNC
        if (!dst_rst_n) begin
            dst_val_r1 <= 1'b0;
            dst_val_r2 <= 1'b0;
            dst_val_r  <= 1'b0;
        end
        else begin
            // Synchronizer
            dst_val_r1 <= src_val_r;
            dst_val_r2 <= dst_val_r1;
            // dff to downstream
            dst_val_r  <= dst_val_r2;
        end
    end : SRC_TO_DST_VALID_SYNC

    always_ff @(posedge dst_clk, negedge dst_rst_n) begin : SRC_TO_DST_DATA_SYNC
        if (!dst_rst_n) begin
            dst_dat_r1 <= {N{1'b0}};
            dst_dat_r2 <= {N{1'b0}};
            dst_dat_r  <= {N{1'b0}};
        end
        else begin
            dst_dat_r1 <= src_dat_r;
            dst_dat_r2 <= dst_dat_r1;
            dst_dat_r  <= dst_dat_r2;
        end
    end : SRC_TO_DST_DATA_SYNC

    always_ff @(posedge src_clk, negedge src_rst_n) begin
        if      (!src_rst_n)      src_dat_r <= {N{1'b0}};
        else if (src_req)        src_dat_r <= src_dat;
    end

    always_ff @(posedge src_clk, negedge src_rst_n) begin
        if      (!src_rst_n)      src_val_r <= 1'b0;
        else if (src_req)        src_val_r <= src_req;
        else if (src_dst_val_r2) src_val_r <= 1'b0;
    end


    //------------------------------------------------------------------------------------
    // Module instantiation
    //------------------------------------------------------------------------------------

endmodule : hand_shake_synchronizer
`default_nettype wire
