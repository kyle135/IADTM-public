//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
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
(   //----------------------------------//-----------------------------------------------
    // Inputs for Handshake Interface   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire src_clk,                // Clock signal
    input  wire src_rstn,               // Reset signal (active-low)
    input  wire src_req,                // Request signal
    input  wire src_dat,                // Input data

    //----------------------------------//-----------------------------------------------
    // Outputs for Handshake Interface  // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire dst_clk,                // Clock signal for output
    input  wire dst_rstn,               // Reset signal (active-low)
    output reg  dst_ack,                // Acknowledge signal
    output reg  dst_dat                 // Output data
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
    reg         src_val_r;
    reg         src_dst_val_r1;
    reg         src_dst_val_r2;
    reg         src_dat_r;
    reg         dst_dat_r;
    reg         dst_dat_r1;
    reg         dst_dat_r2;
    reg         dst_val_r;
    reg         dst_val_r1;
    reg         dst_val_r2;

    //----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //----------------------------------------------------------------------------------
    assign src_rdy = ~src_val_r & ~src_dst_val_r2 & ~src_dst_val_r1;
    assign dst_val = dst_val_r;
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
    always_ff @(posedge src_clk) begin : DST_TO_SRC_VALID_SYNC
        src_dst_val_r1 <= dst_val_r2;
        src_dst_val_r2 <= src_dst_val_r1;    
    end : DST_TO_SRC_VALID_SYNC

    always_ff @(posedge dst_clk, posedge dst_rst) begin : SRC_TO_DST_VALID_SYNC
        if (dst_rst) begin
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

    always_ff @(posedge dst_clk, posedge dst_rst) begin : SRC_TO_SRC_SIGNAL_SYNC
        if (dst_rst) begin
            dst_dat_r1 <= {N{1'b0}};
            dst_dat_r2 <= {N{1'b0}};
            dst_dat_r  <= {N{1'b0}};
        end
        else begin
            dst_dat_r1 <= src_dat_r;
            dst_dat_r2 <= dst_dat_r1;
            dst_dat_r  <= dst_dat_r2;
        end
    end : SRC_TO_SRC_SIGNAL_SYNC
   
    always_ff @(posedge src_clk, posedge src_rst)
        if      (src_rst)        src_dat_r <= {N{1'b0}};
        else if (src_val)        src_dat_r <= src_dat;

    always_ff @(posedge src_clk, posedge src_rst) begin
        if      (src_rst)        src_val_r <= 1'b0;
        else if (src_val)        src_val_r <= src_val;
        else if (src_dst_val_r2) src_val_r <= 1'b0;
    end


    //------------------------------------------------------------------------------------
    // Module instantiation
    //------------------------------------------------------------------------------------

endmodule : hand_shake_synchronizer
`default_nettype wire
